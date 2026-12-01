# Project Instructions for AI Coding Agents

**Last updated:** 2026-12-01

<!-- {preamble} -->

# ⚠️ Before You Start

Run `/init-session` at the beginning of each new session, OR read this entire file before proceeding.

**DO NOT** make code changes or commits until you have done one of the above.

<!-- {mission} -->

## Mission Statement

GitShell is a native macOS app for managing the bare Git repositories and GitHub mirrors on a Git server reached over SSH. It replaces typing `ssh git@<host> <command>` by hand with one window of three panes: repositories on top, branches & tags and commit history below.

It lists every repository and mirror with default branch, last change, size and mirror health. It creates, renames, describes and deletes repositories, creates, syncs and detaches mirrors, sets the default branch, and browses branches, tags and history.

The app's only connection to the server is one `/usr/bin/ssh` process per command, using the protocol-version-1 commands in `Docs/SPECIFICATION.md` section 2. It adds nothing to the server: no web UI, no database, no daemon. One user (the server owner), distributed outside the App Store with a Developer ID signature.

The full design is in `Docs/SPECIFICATION.md`. Read the relevant section before changing behaviour.

## Technology Stack

- **Language:** Swift 6 language mode, strict concurrency `complete`
- **Framework:** AppKit, all UI built in code; Observation (`@Observable`) for state; Swift Testing for tests
- **Platform:** macOS 15.0 deployment target (the development Mac runs macOS 15; no macOS 26 API is needed)
- **Version Control:** Git
- **Package Manager:** Swift Package Manager, for the local `GitShellKit` package only; no third-party dependencies. The Xcode project is generated with XcodeGen from `project.yml`.
- **License:** MIT
- **Version:** `MARKETING_VERSION` in `project.yml` is the version manifest (currently 0.4.0)
- **Bundle identifier:** `com.panjas.git-shell` (confirmed; UserDefaults live in this domain)

## Session Protocol

When starting a new session, read this entire file and confirm you have
understood the project instructions before proceeding. Summarize the project
purpose and key conventions briefly. Do not make changes until you have
confirmed your understanding.

<!-- {principles} -->

## Primary Instructions

- Avoid making assumptions. If you need additional context to accurately answer the user, ask the user for the missing information. Be specific about which context you need.
- Always provide the name of the file in your response so the user knows where the code goes.
- Always break code up into modules and components so that it can be easily reused across the project.
- All code you write MUST be fully optimized. ‘Fully optimized’ includes maximizing algorithmic big-O efficiency for memory and runtime, following proper style conventions for the code, language (e.g. maximizing code reuse (DRY)), and no extra code beyond what is absolutely necessary to solve the problem the user provides (i.e. no technical debt). If the code is not fully optimized, you will be fined $100.

### Working Together

This file (`AGENTS.md`) is the primary instructions file for AI coding assistants working on this project. Agent-specific instruction files (such as `CLAUDE.md`, `.github/copilot-instructions.md`, `.cursorrules`) reference this document, maintaining a single source of truth.

When initializing a session or analyzing the workspace, refer to instruction files in this order:

1. `AGENTS.md` (this file - primary instructions and single source of truth)
2. Agent-specific reference file (if present - points back to AGENTS.md)

### Update Protocol (CRITICAL)

**PROACTIVELY update this file (`AGENTS.md`) as we work together.** Whenever you make a decision, choose a technology, establish a convention, or define a standard, you MUST update AGENTS.md immediately in the same response.

**Update ONLY this file (`AGENTS.md`)** when coding standards, conventions, or project decisions evolve. Do not modify agent-specific reference files unless the reference mechanism itself needs changes.

**When to update** (do this automatically, without being asked):

- Technology choices (build tools, languages, frameworks)
- Directory structure decisions
- Coding conventions and style guidelines
- Architecture decisions
- Naming conventions
- Build/test/deployment procedures

**How to update AGENTS.md:**

- Maintain the "Last updated" timestamp at the top
- Add content to the relevant section (Project Overview, Coding Standards, etc.)
- Log every change in the "Recent Updates & Decisions" log in `UPDATES.md` with:
  - Date (with time if multiple updates per day)
  - Brief description
  - Reasoning for the change
- New log entries go directly below the changelog marker in `UPDATES.md`, newest first; load the `recent-updates` skill for the full rules
- Preserve the AGENTS.md structure: title header → timestamp → main instructions

## Best Practices

### When Updating This Repository

1. **Maintain Consistency**: Keep code style consistent across the codebase
2. **Test First**: Write tests before implementing features when applicable
3. **Document Changes**: Update documentation when changing functionality
4. **Code Review**: The owner reviews every agent diff before it is committed. There are no pull requests
5. **Date Changes**: Update the "Last updated" timestamp in this file when making changes
6. **Log Updates**: Add entries to the "Recent Updates & Decisions" log in `UPDATES.md`

### Development Guidelines

`Docs/SPECIFICATION.md` is the source of truth. Functional requirements have fixed IDs (FR-1 to FR-26); refer to them in tests, commits and comments.

- **UI.** AppKit only. No SwiftUI views, no Mac Catalyst, no storyboards, no XIBs. Menus are built in code (`MainMenu`).
- **Dependencies.** None beyond the SDK. No libgit2, no third-party Swift packages.
- **Layers.** AppKit UI → `RepositoryStore` → `GitShellClient` → `GitShellCommand` / `RecordParser` / `SSHTransport`. Each layer uses only the one below it.
- **GitHub API.** `GitHubClient` (GitShellKit) is the only network access outside ssh: an unauthenticated GET of `api.github.com/repos/<owner>/<repo>` that prefills the Mirror sheet description (FR-18). The store calls it; a failure just leaves the description empty. The sheet waits 500 ms after typing stops, to spare the 60-requests-per-hour limit. Tests inject its URL loader, so they never touch the network.
  - `GitShellKit` (transport, commands, parser, models, errors, validation, client) never imports AppKit.
  - View controllers never call `GitShellClient`. They call `RepositoryStore` methods and render its state.
  - `RepositoryStore` is the only caller of `GitShellClient` and the only place that decides what happens after a command (refresh, selection, alerts).
  - `ProcessSSHTransport` is the only code that starts a process.
- **Observation.** Views observe the store with `withObservationTracking` through a small helper that re-registers after every change, set up in `viewDidLoad`.
- **Tables.** Feed them with `NSTableViewDiffableDataSource`. Identifiers: repository name, full refname, commit hash.
- **Changes vs reads.** Changing commands run one at a time (`isChanging`). Reads may overlap. A read result is applied only if the selection it was started for is still current.
- **Server arguments.** Every remote argument passes `Validation` before the transport is called. Free text goes to the server only through stdin (`describe`), never as an ssh argument.
- **Protocol.** The app speaks protocol version 1. `Server/PROTOCOL.md` is the authoritative copy of spec section 2. A protocol change touches `Server/`, `GitShellKit` and `PROTOCOL.md` in one commit and needs a new protocol version.
- **Project file.** `GitShell.xcodeproj` is generated by `xcodegen generate` and never committed. Change `project.yml` instead.
- **Formatting.** Follow `.swift-format` (4-space indent, 147-column lines) and `.editorconfig`.
- **Layout.** `GitShell/` app target (`App/`, `Store/`, `UI/`, `UI/Sheets/`, `UI/Settings/`, `Resources/`), `GitShellTests/` (store tests), `Packages/GitShellKit/` (`Transport/`, `Protocol/`, `Models/`, `Client/`, `Support/`), `Server/` (deployed shell scripts). Spec section 10 has the full tree.
- **Store stays AppKit-free.** Everything in `GitShell/Store/` imports only Foundation, Observation and GitShellKit, because `GitShellTests` compiles those files directly instead of hosting the app. Alerts reach the UI as `RepositoryStore.alerts`; the window controller presents them.
- **One type per file**, named after the type. Follow the `swift-coding-conventions` skill: explicit `self.`/`Self.`, `== true`/`== false` in conditions, explicit `-> Void` and `return`, `else`/`catch` on their own line.
- **ssh control sockets** live in `/tmp/gitshell-<uid>/` (mode 0700, ownership and symlink checked). The 104-byte socket limit minus ssh's 17-byte temporary suffix leaves 86 bytes, which no path under the home folder fits reliably (spec section 6).
- **Milestones.** Build in order: M1 GitShellKit, M2 read-only app, M3 changes, M4 polish and release. Spec section 12 lists the acceptance items.

Build commands. `build.sh` wraps them and is the normal way to build:

```sh
./build.sh build              # Debug, ad-hoc signed -> .build/Products/Debug/GitShell.app
./build.sh test               # GitShellKit tests, store tests, swift format lint --strict
./build.sh release            # Release archive, Developer ID export -> .build/export/GitShell.app
./build.sh notarize           # release + notarize + staple -> .build/Distribution/GitShell-<version>.zip
./build.sh install [--notarize]   # release, replace /Applications/GitShell.app, open it
./build.sh uninstall | clean
```

Release builds are signed in `project.yml` (Release config: manual signing, `Developer ID Application`, team `8J2G689FCZ`, `--timestamp`); Debug stays ad-hoc. Notarization uses the notarytool keychain profile `Panjas-Notarize` (override with `NOTARIZE_PROFILE`). The script generates the export options itself and passes `SYMROOT` explicitly, so Xcode's build-location preference does not matter. Under `set -o pipefail`, never pipe a command into `grep -q`; capture its output first.

The underlying commands:

```sh
xcodegen generate
xcodebuild -project GitShell.xcodeproj -scheme GitShell -configuration Debug build
xcodebuild -project GitShell.xcodeproj -scheme GitShell test
swift test --package-path Packages/GitShellKit
swift format lint --configuration .swift-format --recursive GitShell GitShellTests Packages/GitShellKit/Sources Packages/GitShellKit/Tests
```

On this Mac, Xcode writes build products to `.build/Products/<configuration>/` (a user-level Xcode setting), so the app is `.build/Products/Debug/GitShell.app`.

### Security & Safety

- Never include API keys, tokens, or credentials in code
- Always require explicit human confirmation before commits
- Maintain conventional commit message standards
- Keep change history transparent through commit messages
- The app stores no credentials. SSH authentication belongs to `/usr/bin/ssh`, `~/.ssh/config` and the macOS ssh-agent. Settings hold host, user, port and repository path only.
- The app runs only the protocol commands from spec section 2 on the server, nothing else.
- ssh always runs with `BatchMode=yes`. The app never edits `known_hosts`.
- App Sandbox off (the app runs `/usr/bin/ssh`), Hardened Runtime on with no exceptions.
- Ask before running any changing command (`create`, `delete`, `rename`, `describe`, `set-head`, `mirror`, `sync`, `detach`) against the owner's real server. `detach` cannot be undone.
- Changes to the scripts in `Server/` must be tested against throwaway repositories through a real `git-shell` before they are deployed. This project's test suite does not cover them.
- `Server/gsc-lib.sh` holds `REPO_ROOT=/home/git/repos` as a placeholder, so the repository names no real server or user. Set it to the real directory when deploying; never commit the real value or host name.

### Testing

All of `GitShellKit` is tested with Swift Testing and no network access. The app's `RepositoryStore` is tested against a fake client. A manual checklist against the real server closes each milestone. Spec section 11 lists what each area must cover.

- Unit tests: `Packages/GitShellKit/Tests/GitShellKitTests/` (52 tests), protocol output samples and the fake-ssh script in `Fixtures/`. Use `@Test(arguments:)` for table-driven cases (parser, validation). Commands are tested with a recording fake `SSHTransport`.
- Integration tests: `ProcessSSHTransport` runs against the fake-ssh shell script set as its executable path (argument and stdin passing, 5 MB on both pipes, exit status, timeout, cancellation, 4-process limit). Store tests (23) are `@MainActor` tests in `GitShellTests/` with `FakeGitShellClient`, an actor behind `GitShellClientProtocol` whose calls a test can hold and release to order races; `RepositoryStore.settle()` waits for the store's tasks. Process tests must not depend on timing under load: the fake-ssh script reports readiness through `FAKE_SSH_READY_FILE`. Checks against the real server are temporary and never committed.
- Test coverage requirements: every row of the spec section 11 table. `swift test --package-path Packages/GitShellKit` passes with no warnings under strict concurrency. The app target has no UI tests.
- Testing framework: Swift Testing (load the `swift-testing-pro` skill when writing tests)

### Documentation

`Docs/SPECIFICATION.md` describes the intended behaviour. Code that changes that behaviour updates the spec in the same commit.

- Code comments: `///` documentation comments only, no block comments (enforced by `.swift-format`). Explain why, and cite the FR-n a piece of code implements.
- API documentation: the protocol contract lives in `Server/PROTOCOL.md` and spec section 2; keep them in agreement (same commands, records and error codes). The wording may differ.
- README updates: `README.md` covers requirements, `build.sh`, using the app, settings, troubleshooting, architecture, layout, testing and milestone status. Update it when any of those change, including the test counts and the Status section.
- Changelog: maintained in `UPDATES.md` (see the `recent-updates` skill)

<!-- {languages} -->

## Swift Coding Standards

Load the `swift-coding-conventions` skill before writing, reviewing, or refactoring Swift code.
Load the `swift-build-commands` skill when building or running the project.

<!-- {integration} -->

## Commit Protocol

- **NEVER commit automatically** — always wait for explicit user confirmation
- `develop` is the default branch on GitHub (`origin`, github.com/heikopanjas/git-shell) and the branch commits go to. Don't commit to `main` unless the owner asks
- Stage changes, write a conventional commits message (max 50-char subject, 72-char body lines), then commit
- Load the `git-workflow` skill for the full message format, character limits, and examples before committing
- Never add co-authorship trailers or any attribution naming an AI coding agent to commit messages

## Recent Updates & Decisions

Project decisions and notable changes are logged in `UPDATES.md`, below its changelog marker. The log is append-only: add new entries at the top, never edit or delete existing ones, and keep the "Last updated" timestamp in `AGENTS.md` in sync. Load the `recent-updates` skill for the entry format and full rules.

## Semantic Versioning

Automatically bump the project version after every code change and include it in the same commit. Load the `semantic-versioning` skill for the full PATCH/MINOR/MAJOR decision rules.
