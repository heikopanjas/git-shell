# git-shell protocol — version 1

Transport: `/usr/bin/ssh git@<host> <command> [args...]`, one process per call.
Repositories live in `/home/git/repos/<name>.git` (`REPO_ROOT` in `gsc-lib.sh`); commands take `<name>` without `.git`.
Clone URL: `git@<host>:<repository path>/<name>.git`.

## Conventions

- **stdout**: UTF-8, one record per line, fields separated by TAB, lines end with LF.
- **Free-text last field**: the last field of every record is free text and may itself
  contain TABs. Split each line into exactly N fields (`maxSplits: N-1`).
- **Empty field**: an empty string between TABs (e.g. no HEAD branch, empty repo,
  sync fields of a normal repository).
- **Dates**: Unix seconds, UTC.
- **Success**: exit status 0. Mutating commands print nothing on success.
- **Failure**: non-zero exit status and one line on stderr:
  `error<TAB><code><TAB><message>`

| Exit | Code                                                                       | Meaning                              |
|------|----------------------------------------------------------------------------|--------------------------------------|
| 1    | (none, raw stderr)                                                         | unexpected failure inside git        |
| 2    | `usage`                                                                    | wrong number of arguments            |
| 3    | `invalid-name`, `invalid-ref`, `invalid-rev`, `invalid-count`, `invalid-url` | rejected input                     |
| 4    | `not-found`                                                                | repository, branch or revision       |
| 5    | `exists`                                                                   | target name already taken            |
| 6    | `not-mirror`, `is-mirror`                                                  | wrong kind of repository for command |
| 7    | `sync-failed`                                                              | fetch from GitHub failed             |
| 255  | (ssh)                                                                      | connection or authentication         |

Valid repository names: `[A-Za-z0-9._-]+`, no leading `.` or `-`, no `.git` suffix.

Valid upstream URLs: `https://github.com/<owner>/<repo>` with optional `.git`, owner and
repo from the same character set. Stored normalized as `https://github.com/<owner>/<repo>.git`.
Public repositories only; the server holds no GitHub credentials.

## Session start

### `protocol`
Prints the protocol version (`1`). The client refuses to continue on a mismatch.

## Repositories

### `list`
One line per repository, sorted by name.

    name  head  last-change  size-kib  upstream  synced  sync-state  description

| Field         | Content                                                              |
|---------------|----------------------------------------------------------------------|
| `head`        | default branch                                                       |
| `last-change` | newest branch/tag date, empty for an empty repository                |
| `size-kib`    | disk usage                                                           |
| `upstream`    | GitHub URL for mirrors, empty for normal repositories                |
| `synced`      | time of the last **successful** sync, mirrors only                   |
| `sync-state`  | result of the last sync **attempt**: `ok` or `error`, mirrors only   |
| `description` | may be empty                                                         |

A mirror is a repository with a non-empty `upstream`.

### `create <name>`
New empty bare repository, default branch `main`, empty description.

### `delete <name>`
Moves the repository to `/home/git/.trash/<name>.git.<YYYYMMDDTHHMMSSZ>`.
Nothing is removed from disk; empty the trash on the server by hand. Works for mirrors.

### `rename <old> <new>`
Clones pointing at the old URL need `git remote set-url` afterwards. Works for mirrors.

### `describe <name>`
Reads the description from **stdin** (first line only; TABs become spaces).
Write the text, then close stdin. Works for mirrors.

### `set-head <name> <branch>`
Branch must exist. Fails with `is-mirror` for mirrors: their default branch follows GitHub.

### `refs <name>`
Branches and tags, sorted by refname.

    refname  commit  date  subject

`refname` is the full ref (`refs/heads/…`, `refs/tags/…`). For annotated tags `commit`
is the tagged commit, `date` the tag date, `subject` the tag message subject.

### `log <name> [<rev>] [<count>]`
Newest first. Defaults: `HEAD`, 50. Count range 1–1000.
An empty repository returns `not-found` for `HEAD`.

    commit  parents  date  author  subject

`parents` is a space-separated list of commit hashes, empty for a root commit.

## Mirrors

Mirrors are read-only: pushes are rejected by a `pre-receive` hook. Every sync copies all
branches and tags from GitHub, removes the ones deleted there, and makes `head` follow
GitHub's default branch. A cron job syncs all mirrors every 30 minutes.

### `mirror <name> <url>`
Clones the GitHub repository and records a successful first sync. Blocks until the clone
is done (minutes for large repositories). Fails with `sync-failed` if GitHub cannot be
reached or the repository does not exist; nothing is left behind in that case.

### `sync <name>`
Fetches now. Waits up to 10 minutes if a cron sync of the same mirror is running.
Fails with `sync-failed` and the git error as message. The result is recorded either way.

### `mirror-status <name>`
One line:

    upstream  synced  sync-state  message

`message` is the git error of the last failed attempt, empty after a successful one.

### `detach <name>`
Turns the mirror into a normal repository: removes the upstream and the push block.
All branches and tags stay. Cannot be undone except by deleting and mirroring again.

## Other

### `help`
Human-readable command overview. Not meant for parsing.
