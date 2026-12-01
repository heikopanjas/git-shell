# gsc-lib.sh — shared helpers for git-shell-commands
# Install as /home/git/.gsc-lib.sh (sourced, not executed).
# POSIX sh; intended for FreeBSD /bin/sh.

# cron and git-shell both start with a minimal PATH; git lives in /usr/local/bin
PATH=/usr/local/bin:/usr/bin:/bin
export PATH

# Placeholder: set this to the server's repository directory before deploying.
REPO_ROOT=/home/git/repos
TRASH=/home/git/.trash
PROTOCOL_VERSION=1

# die <exit-status> <error-code> <message...>
# Writes one machine-readable line to stderr: error<TAB>code<TAB>message
die() {
    _status=$1
    _code=$2
    shift 2
    printf 'error\t%s\t%s\n' "$_code" "$*" >&2
    exit "$_status"
}

usage() {
    die 2 usage "usage: $*"
}

# Collapse arbitrary text (e.g. git stderr) into one bounded line.
flatten() {
    printf '%s' "$1" | tr '\t\r\n' '   ' | cut -c 1-500
}

# Repository names: letters, digits, dot, underscore, hyphen.
# No leading dot or hyphen, no ".git" suffix (it is added on disk).
check_name() {
    case $1 in
        '' | .* | -* | *.git | *[!A-Za-z0-9._-]*)
            die 3 invalid-name "invalid repository name: $1"
            ;;
    esac
}

repo_path() {
    printf '%s/%s.git' "$REPO_ROOT" "$1"
}

require_repo() {
    [ -d "$1" ] && [ -f "$1/HEAD" ] || die 4 not-found "no such repository: ${1##*/}"
}

# First line of the description file, tabs/CR flattened,
# git's default placeholder text treated as empty.
read_description() {
    _f=$1/description
    [ -f "$_f" ] || return 0
    _d=$(head -n 1 "$_f" | tr '\t\r' '  ')
    case $_d in
        "Unnamed repository;"*) _d= ;;
    esac
    printf '%s' "$_d"
}

g() {
    _repo=$1
    shift
    git --git-dir="$_repo" "$@"
}

# ---------------------------------------------------------------- mirrors

# Accepts only https://github.com/<owner>/<repo>[.git] and sets UPSTREAM
# to the normalized form https://github.com/<owner>/<repo>.git
check_upstream() {
    case $1 in
        https://github.com/*/*) ;;
        *) die 3 invalid-url "only https://github.com/<owner>/<repo> is accepted: $1" ;;
    esac
    _path=${1#https://github.com/}
    _path=${_path%.git}
    _owner=${_path%%/*}
    _repo=${_path#*/}
    for _part in "$_owner" "$_repo"; do
        case $_part in
            '' | .* | -* | *[!A-Za-z0-9._-]*)
                die 3 invalid-url "only https://github.com/<owner>/<repo> is accepted: $1"
                ;;
        esac
    done
    UPSTREAM="https://github.com/$_owner/$_repo.git"
}

is_mirror() {
    [ "$(g "$1" config --get remote.origin.mirror 2>/dev/null)" = true ]
}

require_mirror() {
    is_mirror "$1" || die 6 not-mirror "not a mirror: ${1##*/}"
}

require_not_mirror() {
    is_mirror "$1" && die 6 is-mirror "read-only mirror: ${1##*/}"
    return 0
}

# Status file inside the bare repo: synced<TAB>state<TAB>message
# synced = time of the last successful sync, state/message = last attempt.
STATUS_FILE=gsc-mirror-status

# write_status <path> <synced> <state> <message>
write_status() {
    printf '%s\t%s\t%s\n' "$2" "$3" "$4" > "$1/$STATUS_FILE.tmp"
    mv "$1/$STATUS_FILE.tmp" "$1/$STATUS_FILE"
}

read_status() {
    if [ -f "$1/$STATUS_FILE" ]; then
        head -n 1 "$1/$STATUS_FILE"
    else
        printf '\t\t\n'
    fi
}

install_push_block() {
    cat > "$1/hooks/pre-receive" <<EOF
#!/bin/sh
echo "read-only mirror of $2" >&2
exit 1
EOF
    chmod 755 "$1/hooks/pre-receive"
}

# Make HEAD follow the upstream default branch.
follow_upstream_head() {
    _ref=$(g "$1" ls-remote --symref origin HEAD 2>/dev/null \
        | sed -n 's|^ref: \(refs/heads/[^	]*\)	HEAD$|\1|p')
    if [ -n "$_ref" ] && g "$1" show-ref --verify --quiet "$_ref"; then
        g "$1" symbolic-ref HEAD "$_ref"
    fi
}

# sync_repo <path> — fetch, record status; returns non-zero on failure.
# lockf serializes the cron job and manual syncs on the same repo.
# The low-speed limit aborts fetches that stall instead of hanging cron.
sync_repo() {
    if _out=$(lockf -k -t 600 "$1/gsc-mirror.lock" \
        git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 \
        --git-dir="$1" fetch --prune --quiet origin 2>&1); then
        follow_upstream_head "$1"
        write_status "$1" "$(date +%s)" ok ''
        return 0
    fi
    write_status "$1" "$(read_status "$1" | cut -f1)" error "$(flatten "$_out")"
    return 1
}
