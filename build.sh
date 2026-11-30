#!/usr/bin/env bash
#
# build.sh: build, test, sign, notarize and install GitShell.
#
# Generates the Xcode project with XcodeGen first, so project.yml is the only
# project file. Compatible with the Bash 3.2 that ships with macOS.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
readonly ROOT
readonly APP_NAME="GitShell"
readonly BUNDLE_ID="com.panjas.git-shell"
readonly TEAM_ID="8J2G689FCZ"
readonly PROJECT="${ROOT}/${APP_NAME}.xcodeproj"
readonly SCHEME="${APP_NAME}"
readonly BUILD_DIR="${ROOT}/.build"
# SYMROOT is passed explicitly: Xcode's user-level build-location preference would otherwise decide where products go.
readonly SYMROOT_DIR="${BUILD_DIR}/Products"
readonly DEBUG_APP="${SYMROOT_DIR}/Debug/${APP_NAME}.app"
readonly ARCHIVE_PATH="${BUILD_DIR}/${APP_NAME}.xcarchive"
readonly EXPORT_PATH="${BUILD_DIR}/export"
readonly EXPORTED_APP="${EXPORT_PATH}/${APP_NAME}.app"
readonly DIST_DIR="${BUILD_DIR}/Distribution"
readonly INSTALLED_APP="/Applications/${APP_NAME}.app"
readonly NOTARIZE_PROFILE="${NOTARIZE_PROFILE:-Panjas-Notarize}"
# Debug builds and tests run on this Mac; naming the architecture avoids xcodebuild's "multiple destinations" warning.
DEBUG_DESTINATION="platform=macOS,arch=$(uname -m)"
readonly DEBUG_DESTINATION
readonly LINT_PATHS=(GitShell GitShellTests Packages/GitShellKit/Sources Packages/GitShellKit/Tests)

usage() {
    cat <<EOF
Usage: ./build.sh <command> [options]

Commands:
  build              Debug build, ad-hoc signed
                     -> .build/Products/Debug/${APP_NAME}.app
  test               GitShellKit tests, store tests and swift format lint
  release            Release archive, exported with Developer ID signing
                     -> .build/export/${APP_NAME}.app
  notarize           release, then notarize, staple and zip it for other Macs
                     -> .build/Distribution/${APP_NAME}-<version>.zip
  install [--notarize]
                     release, then replace ${INSTALLED_APP} and open it;
                     --notarize notarizes and staples before installing
  uninstall          Quit ${APP_NAME} and remove ${INSTALLED_APP}
  clean              Remove .build and the generated Xcode project
  help               Show this text

Environment:
  NOTARIZE_PROFILE   notarytool keychain profile (default: Panjas-Notarize).
                     Create it once with:
                     xcrun notarytool store-credentials <name> --key AuthKey_<id>.p8 --key-id <id> --issuer <uuid>
EOF
}

die() {
    echo "build.sh: $*" >&2
    exit 1
}

step() {
    echo "==> $*"
}

version() {
    awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' "${ROOT}/project.yml"
}

# MARK: - Checks

require_tools() {
    xcodebuild -version >/dev/null 2>&1 || die "xcodebuild needs a full Xcode installation; select it with xcode-select -s"
    command -v xcodegen >/dev/null 2>&1 || die "XcodeGen is missing; install it with: brew install xcodegen"
}

require_signing_identity() {
    local identities
    identities="$(security find-identity -v -p codesigning)"
    grep -q "Developer ID Application: .*(${TEAM_ID})" <<<"$identities" ||
        die "no \"Developer ID Application\" certificate for team ${TEAM_ID} in the keychain"
}

require_notary_profile() {
    xcrun notarytool history --keychain-profile "$NOTARIZE_PROFILE" >/dev/null 2>&1 ||
        die "notarytool keychain profile not found: ${NOTARIZE_PROFILE} (see ./build.sh help)"
}

# MARK: - Steps

generate_project() {
    step "Generating project..."
    (cd "$ROOT" && xcodegen generate --quiet)
}

xcodebuild_common() {
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -derivedDataPath "$BUILD_DIR" "$@"
}

cmd_build() {
    step "Building ${APP_NAME} $(version) (Debug)..."
    xcodebuild_common -configuration Debug -destination "$DEBUG_DESTINATION" SYMROOT="$SYMROOT_DIR" build -quiet
    [ -d "$DEBUG_APP" ] || die "the build reported success, but no app exists at ${DEBUG_APP}"
    step "Build complete: ${DEBUG_APP}"
}

cmd_test() {
    step "Testing GitShellKit..."
    swift test --package-path "${ROOT}/Packages/GitShellKit"
    step "Testing the store..."
    xcodebuild_common -configuration Debug -destination "$DEBUG_DESTINATION" SYMROOT="$SYMROOT_DIR" test -quiet
    step "Linting..."
    (cd "$ROOT" && swift format lint --strict --configuration .swift-format --recursive "${LINT_PATHS[@]}")
    step "Tests and lint passed."
}

cmd_release() {
    require_signing_identity
    step "Archiving ${APP_NAME} $(version) (Release)..."
    rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH"
    mkdir -p "$BUILD_DIR"
    xcodebuild_common -configuration Release -destination "generic/platform=macOS" -archivePath "$ARCHIVE_PATH" archive -quiet

    step "Exporting with Developer ID signing..."
    local options="${BUILD_DIR}/exportOptions.plist"
    cat >"$options" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>teamID</key>
    <string>${TEAM_ID}</string>
    <key>signingStyle</key>
    <string>manual</string>
    <key>signingCertificate</key>
    <string>Developer ID Application</string>
</dict>
</plist>
EOF
    xcodebuild -exportArchive -archivePath "$ARCHIVE_PATH" -exportPath "$EXPORT_PATH" -exportOptionsPlist "$options" -quiet
    [ -d "$EXPORTED_APP" ] || die "the export reported success, but no app exists at ${EXPORTED_APP}"

    codesign --verify --deep --strict "$EXPORTED_APP" || die "the exported app's signature does not verify"
    # Captured first: with pipefail, grep -q closing the pipe early would make codesign's SIGPIPE fail the check.
    local signature
    signature="$(codesign -dv "$EXPORTED_APP" 2>&1)"
    grep -q "flags=.*runtime" <<<"$signature" || die "the exported app is not signed with the hardened runtime"
    step "Release complete: ${EXPORTED_APP}"
}

# Submits the exported app, waits for Apple's verdict, staples the ticket and checks Gatekeeper accepts it.
notarize_exported_app() {
    require_notary_profile
    local upload="${BUILD_DIR}/${APP_NAME}-notarize.zip"
    step "Notarizing (this usually takes a few minutes)..."
    ditto -c -k --keepParent "$EXPORTED_APP" "$upload"
    local result status submission
    result="$(xcrun notarytool submit "$upload" --keychain-profile "$NOTARIZE_PROFILE" --wait --output-format json)"
    rm -f "$upload"
    status="$(plutil -extract status raw - <<<"$result" 2>/dev/null || echo unknown)"
    if [ "$status" != "Accepted" ]; then
        submission="$(plutil -extract id raw - <<<"$result" 2>/dev/null || echo "")"
        if [ -n "$submission" ]; then
            xcrun notarytool log "$submission" --keychain-profile "$NOTARIZE_PROFILE" >&2 || true
        fi
        die "notarization finished with status: ${status}"
    fi

    step "Stapling..."
    xcrun stapler staple "$EXPORTED_APP"
    xcrun stapler validate "$EXPORTED_APP"
    spctl --assess --type execute -vv "$EXPORTED_APP"
}

cmd_notarize() {
    cmd_release
    notarize_exported_app
    local zip
    zip="${DIST_DIR}/${APP_NAME}-$(version).zip"
    mkdir -p "$DIST_DIR"
    rm -f "$zip"
    ditto -c -k --keepParent "$EXPORTED_APP" "$zip"
    step "Notarized: ${zip}"
}

# Asks a running copy to quit and waits up to 10 seconds, so the bundle isn't replaced under it.
quit_installed_app() {
    pgrep -f "^${INSTALLED_APP}/Contents/MacOS/${APP_NAME}" >/dev/null || return 0
    step "Quitting ${APP_NAME}..."
    osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
    local waited=0
    while pgrep -f "^${INSTALLED_APP}/Contents/MacOS/${APP_NAME}" >/dev/null; do
        [ "$waited" -lt 10 ] || die "${APP_NAME} did not quit within 10 s; quit it and run the command again"
        sleep 1
        waited=$((waited + 1))
    done
}

cmd_install() {
    local notarize=false
    case "${1:-}" in
        "") ;;
        --notarize) notarize=true ;;
        *) die "install: unknown option '$1'" ;;
    esac

    cmd_release
    if [ "$notarize" = true ]; then
        notarize_exported_app
    fi
    quit_installed_app
    step "Installing to ${INSTALLED_APP}..."
    rm -rf "$INSTALLED_APP"
    ditto "$EXPORTED_APP" "$INSTALLED_APP"
    open "$INSTALLED_APP"
    step "Installed ${APP_NAME} $(version)."
}

cmd_uninstall() {
    quit_installed_app
    rm -rf "$INSTALLED_APP"
    step "Removed ${INSTALLED_APP}. Settings (defaults domain ${BUNDLE_ID}) were left in place."
}

cmd_clean() {
    step "Removing .build and ${APP_NAME}.xcodeproj..."
    rm -rf "$BUILD_DIR" "$PROJECT"
}

main() {
    if [ $# -eq 0 ]; then
        usage >&2
        exit 64
    fi
    local command="$1"
    shift
    if [ "$command" != "install" ] && [ $# -ne 0 ]; then
        die "'${command}' takes no arguments"
    fi

    case "$command" in
        help | -h | --help)
            usage
            return 0
            ;;
        clean)
            cmd_clean
            return 0
            ;;
        uninstall)
            cmd_uninstall
            return 0
            ;;
        build | test | release | notarize | install) ;;
        *)
            echo "build.sh: unknown command '${command}'" >&2
            usage >&2
            exit 64
            ;;
    esac

    require_tools
    generate_project
    case "$command" in
        build) cmd_build ;;
        test) cmd_test ;;
        release) cmd_release ;;
        notarize) cmd_notarize ;;
        install) cmd_install "$@" ;;
    esac
}

main "$@"
