# GitShell — Software Specification

2026-11-30 · Heiko Panjas

## 1. Overview

GitShell is a native macOS app, built with AppKit, for managing the bare Git repositories and GitHub mirrors on a Git server reached over SSH. Its only connection to the server is `ssh git@<host> <command>`, using the commands defined in section 2. It replaces typing those ssh commands by hand with a window of three panes. Its only other network access is one read of GitHub's public REST API to prefill a new mirror's description (FR-18).

**Goals**

- See every repository and mirror at a glance: default branch, last change, size, mirror health.
- Create, rename, describe and delete repositories. Create, sync and detach mirrors. Set the default branch.
- Browse branches, tags and commit history for each repository.
- Add nothing to the server beyond the existing shell scripts: no web UI, no database, no daemon.

**Users and distribution:** one user (the server owner). A personal tool, distributed outside the App Store, signed with Developer ID.

**Constraints**

- AppKit for all UI. No SwiftUI views, no Mac Catalyst.
- No libgit2 and no third-party Swift packages.
- The app runs only the commands in section 2 on the server, never anything else.
- The app stores no credentials. SSH authentication is left to `/usr/bin/ssh`, `~/.ssh/config` and the macOS ssh-agent.
- Outside ssh, the app only sends unauthenticated GET requests to `https://api.github.com/repos/<owner>/<repo>` (FR-18), never with credentials.

What is deliberately left out of v1 is listed in section 13.

## 2. System context and server protocol

The server side already exists and is tested. GitShell consumes protocol version 1, exactly as specified here. The server scripts live in this project's `Server/` directory (section 10), and that directory's `PROTOCOL.md` is the authoritative copy of this section: the same commands, records and error codes in its own words.

**Server layout**

| Item | Value |
| --- | --- |
| SSH login | `git@<host>`, login shell `git-shell` |
| Commands | `/home/git/git-shell-commands/<command>`, shared helpers in `/home/git/.gsc-lib.sh` |
| Repositories | `/home/git/repos/<name>.git` (bare) |
| Clone URL | `git@<host>:<repository path>/<name>.git` |
| Trash | `/home/git/.trash/<name>.git.<YYYYMMDDTHHMMSSZ>` |
| Mirror sync | cron job `/home/git/bin/sync-mirrors`, every 30 minutes |

**Conventions**

- One ssh process per command: `/usr/bin/ssh <options> git@<host> <command> [args…]`.
- stdout is UTF-8, one record per line, fields separated by TAB, lines ending in LF.
- The **last field** of every record is free text and may contain TABs. Split each line into exactly N fields.
- An empty field is an empty string between TABs.
- Dates are Unix seconds (UTC).
- Success means exit status 0. Commands that change something print nothing on success.
- Failure means a non-zero exit status plus one stderr line: `error<TAB><code><TAB><message>`.

**Exit statuses**

| Exit | stderr code | Meaning |
| --- | --- | --- |
| 1 | none (raw git stderr) | unexpected failure inside git |
| 2 | `usage` | wrong number of arguments |
| 3 | `invalid-name`, `invalid-ref`, `invalid-rev`, `invalid-count`, `invalid-url` | input rejected |
| 4 | `not-found` | repository, branch or revision does not exist |
| 5 | `exists` | target name already taken |
| 6 | `not-mirror`, `is-mirror` | wrong kind of repository for this command |
| 7 | `sync-failed` | fetch from GitHub failed |
| 255 | none (ssh's own message) | connection or authentication failed |

`git-shell` itself rejects unknown commands with its own message and a non-zero status. GitShell treats that as an unexpected failure.

**Commands**

| Command | Arguments | stdin | stdout | Error codes |
| --- | --- | --- | --- | --- |
| `protocol` | none | none | `1` | none |
| `list` | none | none | Repository records | none |
| `create` | name | none | none | invalid-name, exists |
| `delete` | name | none | none | invalid-name, not-found |
| `rename` | old, new | none | none | invalid-name, not-found, exists |
| `describe` | name | description, first line only | none | invalid-name, not-found |
| `set-head` | name, branch | none | none | invalid-name, not-found, invalid-ref, is-mirror |
| `refs` | name | none | Ref records | invalid-name, not-found |
| `log` | name, \[rev\], \[count\] | none | Commit records | invalid-name, not-found, invalid-rev, invalid-count |
| `mirror` | name, url | none | none | invalid-name, invalid-url, exists, sync-failed |
| `sync` | name | none | none | invalid-name, not-found, not-mirror, sync-failed |
| `mirror-status` | name | none | MirrorStatus record | invalid-name, not-found, not-mirror |
| `detach` | name | none | none | invalid-name, not-found, not-mirror |

Any command can also fail with `usage` (2), exit 1 or exit 255.

The server also has `help`, a human-readable command overview for interactive logins. It is not part of the protocol, and GitShell never runs it.

**Records**

| Record | Fields in order | N |
| --- | --- | --- |
| Repository | name, head, last-change, size-kib, upstream, synced, sync-state, description | 8 |
| Ref | refname, commit, date, subject | 4 |
| Commit | commit, parents, date, author, subject | 5 |
| MirrorStatus | upstream, synced, sync-state, message | 4 |

- **Repository:** `head` is the default branch. `last-change` is the newest branch or tag date, empty for an empty repository. `upstream`, `synced` and `sync-state` are empty for normal repositories. `synced` is the time of the last *successful* sync. `sync-state` is the result of the last *attempt*, `ok` or `error`. `list` returns records sorted by name.
- **Ref:** `refname` is the full ref (`refs/heads/…`, `refs/tags/…`). For an annotated tag, `commit` is the tagged commit, `date` the tag date and `subject` the tag message subject. Sorted by refname.
- **Commit:** `parents` is a space-separated list of hashes, empty for a root commit. Newest first. `rev` defaults to `HEAD` and must not start with `-`. `count` defaults to 50 and must be between 1 and 1000. `log` has no offset parameter.
- **MirrorStatus:** `message` is the git error of the last failed attempt, empty after a success.

**Command behaviour that matters to the client**

- `describe` reads the description from stdin, so free text never passes through ssh argument splitting. Only the first line is kept, and TABs become spaces.
- `delete` moves the repository to the trash on the server. Nothing is erased.
- `set-head` requires the branch to exist and is refused for mirrors, whose default branch follows GitHub.
- `mirror` blocks until the first clone is done, which can take minutes. It clones into a temporary directory, so a failed or interrupted clone (including ssh disconnecting) leaves nothing behind.
- `sync` waits up to 10 minutes if the cron job is syncing the same mirror at that moment. The result is recorded in both cases.
- `detach` turns a mirror into a normal repository and keeps all branches and tags. It cannot be undone.
- Mirrors reject pushes. The server accepts public GitHub repositories only and holds no credentials.

**Validation rules** (the client applies the same rules before sending; section 7)

- Repository name: characters `A–Z a–z 0–9 . _ -`. Must not start with `.` or `-`. Must not end in `.git`.
- Upstream URL: `https://github.com/<owner>/<repo>` with an optional `.git`. Owner and repo follow the name character rules. The server stores it as `https://github.com/<owner>/<repo>.git`.

## 3. Functional requirements

Each requirement has a fixed ID (FR-n) so tests, commits and comments can refer to it. "Refresh" always means: run `list`, then restore the selection (FR-21).

**Connection**

- **FR-1** On launch, when settings change and on Retry, run `protocol`. If its output is not `1`, show the protocol-mismatch state (section 4) and disable every action except Settings and Retry.
- **FR-2** After a successful protocol check, run `list` and show the result.
- **FR-3** If a command fails with a connection error (exit 255), show the connection-failed state with ssh's message, a Retry button and a Settings button.

**Repository list**

- **FR-4** Show every Repository record in the repositories table (columns in section 4), sorted by name with Finder-style comparison (`localizedStandardCompare`). Clicking a column header sorts by that column.
- **FR-5** A repository with a non-empty `upstream` is a mirror. Mirrors show a mirror icon. A mirror whose `sync-state` is `error` also shows a warning badge.
- **FR-6** The toolbar search field (⌘F) filters the table by a case-insensitive substring of name or description.
- **FR-7** When a mirror is selected, run `mirror-status` and show the mirror header above the lower panes: upstream, time since last successful sync, and the error message when the last attempt failed.

**Browsing**

- **FR-8** Selecting a repository runs `refs`. Branches are listed first, then tags. The default branch is marked and selected automatically.
- **FR-9** Selecting a branch or tag runs `log <name> <full refname> 50`. When the user scrolls within 10 rows of the end, run `log` again with the count raised by 50 and replace the list. The order is stable, so the rows already shown stay put. The count stops at 1000, and the list ends with a footer: "Showing the latest 1000 commits".
- **FR-10** For an empty repository (`refs` returns nothing), the history pane shows: "Empty repository. Push to git@\<host>:\<repository path>/\<name>.git" with a Copy Clone URL button.

**Repository actions**

- **FR-11** New Repository (⌘N) opens a sheet with name and description. On confirm: `create`, then `describe` if the description is not empty, then refresh and select the new repository.
- **FR-12** Rename: Return on a selected row, or the menu item, starts inline editing of the name cell. Return commits with `rename`, Escape cancels. On failure the cell reverts and an error alert is shown.
- **FR-13** Edit Description starts inline editing of the description cell. Commit runs `describe` with the text on stdin.
- **FR-14** Move to Trash (⌘⌫) asks for confirmation (section 4), then runs `delete`.
- **FR-15** Set as Default Branch, in the branch context menu, runs `set-head`. It is disabled for mirrors, for tags, and for the branch that is already the default.
- **FR-16** Copy Clone URL (⇧⌘C) copies `<user>@<host>:<repository path>/<name>.git`, using the values from settings (section 9).
- **FR-17** Copy Commit Hash (⌥⌘C) copies the full 40-character hash of the selected commit or ref.

**Mirror actions**

- **FR-18** Mirror from GitHub (⇧⌘N) opens a sheet with URL, name and description. The name is filled in from the URL's repo segment as soon as the URL is valid; the user can change it. Half a second after the URL last changed to a valid one, the description is filled in from GitHub's REST API (`GET https://api.github.com/repos/<owner>/<repo>`, field `description`, trimmed), unless the user has typed a description; clearing the field hands it back to GitHub. A repository without a description, a failed request or GitHub's rate limit leaves the field empty, with no alert. On confirm: `mirror` (no timeout, cancellable), then `describe` if the description is not empty, then refresh and select the new mirror.
- **FR-19** Sync Now (⌥⌘R) runs `sync` on the selected mirror, then refreshes and reloads the mirror header. A failure shows an error alert with the server message.
- **FR-20** Detach from Upstream asks for confirmation (section 4), then runs `detach` and refreshes. Open on GitHub opens the upstream URL without `.git` in the default browser.

**Refresh and selection**

- **FR-21** Refresh (⌘R) runs `list`, keeps the selected repository by name, and reloads its refs, history and mirror header. After a rename, the selection follows the new name. After a delete, the row that took the deleted row's place is selected, or the last row if the deleted row was at the end.
- **FR-22** Every successful action that changes something triggers a refresh.
- **FR-23** When the app becomes active and the last `list` is more than 60 seconds old, refresh. There is no timer-based refresh.
- **FR-24** The selected repository's name is saved and selected again at the next launch, if it still exists.

**Errors**

- **FR-25** A failed action shows a sheet-style alert attached to the main window. The title is action-specific (for example "Couldn't rename “slopctl”") and the informative text is the server's message. Validation errors in sheets are shown inline and never reach the server.

**Appearance**

- **FR-26** The repositories table and the history table each have their own font. With one of them focused, Format > Show Fonts (⌘T) opens the font panel (family, typeface, size), and View > Bigger (⌘+), Smaller (⌘−) and Actual Size (⌘0) change the size by 1 pt between 9 and 36 pt or go back to the system font. Rows grow with the font. The commit hash column keeps a monospaced font at the chosen size. Each table's font is saved and restored at the next launch; the default system font is saved as no value.

## 4. User interface

One main window: the repositories table across the full width on top, and below it branches & tags on the left and history on the right. The repository table has eight fields, so it gets the whole width rather than a narrow column.

```text
┌────────────────────────────────────────────────────────────────────────────┐
│ [New] [Mirror] [Sync] [Refresh]                         [ Filter       ]   │
├────────────────────────────────────────────────────────────────────────────┤
│ Kind  Name          Description           Default Branch  Last Change  Size│
│       ────────      ──────────────        ───────         ─────────    ────│
│ ⟳     ────────      ──────────────        ───────         ─────────    ────│
│       ────────      ──────────────        ───────         ─────────    ────│
│ ⟳ ⚠   ────────      ──────────────        ───────         ─────────    ────│
├────────────────────────────────────────────────────────────────────────────┤
│ Mirror header, mirrors only: upstream · last successful sync · last error  │
├────────────────────────┬───────────────────────────────────────────────────┤
│ BRANCHES               │ Subject                  Author    Date    Commit │
│   ───────────    ───   │ ─────────────────────    ──────    ────    ───────│
│   ───────────    ───   │ ─────────────────────    ──────    ────    ───────│
│ TAGS                   │ ─────────────────────    ──────    ────    ───────│
│   ─────────      ───   │ ─────────────────────    ──────    ────    ───────│
└────────────────────────┴───────────────────────────────────────────────────┘
```

⟳ marks a mirror and ⚠ a failed last sync. The mirror header strip appears only when a mirror is selected.

**Window**

- `NSWindowController` with a unified toolbar. Default size 1200 × 760 pt, minimum 900 × 520 pt, frame autosave name `MainWindow`.
- A vertical `NSSplitViewController`: top item = repositories, bottom item = a horizontal `NSSplitViewController` (branches & tags | history). Split positions are autosaved. Default heights 45 % / 55 %; default widths 30 % / 70 %.
- The mirror header is a 44 pt strip at the top of the bottom item. It is visible only when a mirror is selected.
- Toolbar, left to right: New Repository, Mirror from GitHub, Sync Now, Refresh, flexible space, activity spinner (visible while any command runs), search field.

**Repositories table** (`NSTableView`, view-based, multiple selection off)

| Column | Content | Width |
| --- | --- | --- |
| Kind | SF Symbol `arrow.triangle.2.circlepath` for mirrors, plus `exclamationmark.triangle.fill` tinted `systemOrange` when the last sync failed | 44 pt, fixed |
| Name | repository name, editable inline | 180 pt |
| Description | description, editable inline, secondary label colour when empty | flexible |
| Default Branch | `head` | 120 pt |
| Last Change | relative time ("3 days ago", `RelativeDateTimeFormatter`), tooltip with the full date | 120 pt |
| Size | `ByteCountFormatter` with `countStyle = .file`, from KiB × 1024 | 80 pt, right-aligned |

**Mirror header:** "Mirror of github.com/\<owner>/\<repo>" as a link (opens GitHub) · "Last synced 12 minutes ago" · on failure, a warning icon and the server message on a second line in `systemOrange`, truncated in the middle, full text in its tooltip.

**Branches & Tags** (`NSOutlineView`, source-list style): two group rows, "Branches" and "Tags", both expanded. Each row shows the short name, the 7-character hash in a monospaced font, and the relative date. The default branch is shown in bold with a "default" badge.

**History table** (`NSTableView`)

| Column | Content | Width |
| --- | --- | --- |
| Subject | commit subject; merge commits (more than one parent) get an SF Symbol `arrow.triangle.merge` before it | flexible |
| Author | author name | 160 pt |
| Date | relative time, tooltip with the full date | 120 pt |
| Commit | first 7 characters of the hash, monospaced at the list font size (FR-26) | 80 pt |

**Menus** (built in code, no nib)

| Menu | Item | Shortcut | Enabled when |
| --- | --- | --- | --- |
| GitShell | About GitShell | — | always |
| GitShell | Settings… | ⌘, | always |
| File | New Repository… | ⌘N | connected |
| File | Mirror from GitHub… | ⇧⌘N | connected |
| Edit | Copy Clone URL | ⇧⌘C | a repository is selected |
| Edit | Copy Commit Hash | ⌥⌘C | a commit or ref is selected |
| Edit | Find | ⌘F | always (focuses the search field) |
| Format | Show Fonts | ⌘T | always (changes apply to the focused repositories or history table) |
| View | Refresh | ⌘R | connected |
| View | Bigger, Smaller, Actual Size | ⌘+, ⌘−, ⌘0 | the repositories or history table has focus |
| Repository | Rename | Return in table | a repository is selected |
| Repository | Edit Description | — | a repository is selected |
| Repository | Set as Default Branch | — | a non-default branch of a normal repository is selected |
| Repository | Sync Now | ⌥⌘R | a mirror is selected |
| Repository | Open on GitHub | — | a mirror is selected |
| Repository | Detach from Upstream… | — | a mirror is selected |
| Repository | Move to Trash… | ⌘⌫ | a repository is selected |

Every item that changes something is also disabled while another change is running (section 8). The standard Edit, Window and Help menus stay as AppKit provides them.

**Context menus:** the repositories table has the Repository menu's items plus Copy Clone URL. The branches & tags outline has Set as Default Branch and Copy Commit Hash. The history table has Copy Commit Hash and Copy Subject.

**Sheets**

- **New Repository:** Name field, Description field, Cancel and Create (default button, disabled until the name is valid). An invalid name shows the reason in a red label under the field as the user types.
- **Mirror from GitHub:** URL field, Name field, Description field, Cancel and Mirror. While `mirror` runs: fields disabled, an indeterminate progress bar and "Cloning from GitHub…", Mirror button disabled, Cancel still active. Cancel ends the ssh process; the server then cleans up its temporary clone.

**Alerts** (`NSAlert`, shown as sheets)

| Action | Title | Informative text | Buttons |
| --- | --- | --- | --- |
| Move to Trash | Move “\<name>” to the server trash? | It is moved to /home/git/.trash on \<host> and can be restored there by hand. | Move to Trash (destructive), Cancel |
| Detach from Upstream | Stop mirroring “\<name>”? | It becomes a normal repository you can push to. All branches and tags stay. This cannot be undone. | Detach (destructive), Cancel |
| Any failure | Couldn't \<action> “\<name>” | the server message, or the ssh message for connection errors | OK |

**Empty and error states** (centred text in the affected area)

| State | Where | Content |
| --- | --- | --- |
| Connecting | whole window | spinner and "Connecting to \<host>…", shown only after 300 ms |
| Connection failed | whole window | "Can't reach \<host>", ssh's message, Retry and Settings buttons, and the hint "If this is the first connection, run ssh \<user>@\<host> once in Terminal to accept the host key." |
| Protocol mismatch | whole window | "The server scripts speak protocol \<n>; this GitShell needs 1." Retry and Settings buttons |
| No repositories | repositories table | "No repositories yet" and a New Repository button |
| Nothing selected | lower panes | "Select a repository" |
| Empty repository | history pane | FR-10 |
| Loading | any pane | spinner, shown only after 300 ms |

## 5. Architecture

Four layers, each using only the one below it. The lower two live in the Swift package `GitShellKit`, which has no AppKit import and can be tested without the UI. The upper two live in the app target.

```text
┌─ GitShell app target ───────────────────────────────────────────────┐
│  AppKit UI                                                          │
│  MainWindowController, three view controllers, two sheets,          │
│  settings, menu bar                                                 │
│        │ calls methods, observes state                              │
│        ▼                                                            │
│  RepositoryStore  (@MainActor @Observable)                          │
│  connection, selection, refresh, one change at a time               │
└────────┼────────────────────────────────────────────────────────────┘
         │ async calls
┌─ GitShellKit package, no AppKit ────────────────────────────────────┐
│        ▼                                                            │
│  GitShellClient  (one async method per protocol command, no state)  │
│        │                     │                     │                │
│        ▼                     ▼                     ▼                │
│  GitShellCommand       RecordParser          SSHTransport           │
│  validates arguments,  TSV lines to models,  runs /usr/bin/ssh,     │
│  builds argv + stdin   exit status to errors 4 at once, timeouts    │
└────────────────────────────────────────────────────┼────────────────┘
                                                     │ Process, one per command
                                                     ▼
                                              /usr/bin/ssh
                                              BatchMode, ControlMaster
                                                     │ one shared connection
                                                     ▼
          GitHub  ◀──────── fetch ────────────  git server
          public repositories,                  git-shell-commands,
          mirrored every 30 minutes             /home/git/repos/*.git
```

The store is the only caller of `GitShellClient`, and the transport is the only code that starts a process. Mirror syncing runs on the server and never goes through the app.

| Type | Where | Responsibility |
| --- | --- | --- |
| `SSHTransport` (protocol) | GitShellKit | `func run(_ invocation: SSHInvocation) async throws -> CommandResult`. Lets tests swap in a fake. |
| `ProcessSSHTransport` | GitShellKit | The real implementation: runs `/usr/bin/ssh` with `Process` (section 6). |
| `SSHInvocation` | GitShellKit | Server settings, the remote argument list, optional stdin `Data`, timeout. |
| `CommandResult` | GitShellKit | stdout `Data`, stderr `Data`, exit status `Int32`. |
| `GitShellCommand` | GitShellKit | Enum with one case per protocol command and its typed arguments. Builds the argument list and stdin. Validates its arguments and throws before anything is sent. |
| `RecordParser` | GitShellKit | Turns stdout into model values and a failed `CommandResult` into `GitShellError` (section 7). |
| `GitShellClient` | GitShellKit | `Sendable` struct with one async method per command (`list()`, `refs(of:)`, `log(of:rev:count:)`, `create(_:)`, …). Combines command, transport and parser. Holds no state. |
| Models | GitShellKit | `Repository`, `MirrorInfo`, `Ref`, `Commit`, `MirrorStatus`: immutable `Sendable` value types (section 7). |
| `Validation` | GitShellKit | Repository-name and GitHub-URL rules matching the server, plus URL normalisation and name suggestion. |
| `ServerSettings` | GitShellKit | host, user, port, repository path; clone URL builder. |
| `GitHubClient` | GitShellKit | `Sendable` struct that reads a repository's description from GitHub's REST API (FR-18). Its URL loader is injectable, so tests use no network. |
| `RepositoryStore` | app | `@MainActor @Observable` state and all orchestration: connection state, list, selection, refs, history, mirror status, running operations (section 8). |
| `MainWindowController` | app | Window, toolbar, split views, the whole-window states. |
| `RepositoriesViewController` | app | Repositories table, inline editing, its context menu. |
| `FontAdjustableTableView` | app | `NSTableView` subclass for the repositories and history tables: font panel, Bigger/Smaller/Actual Size, saved font (FR-26). |
| `RefsViewController` | app | Branches & tags outline. |
| `HistoryViewController` | app | History table and paging (FR-9). |
| `MirrorHeaderView` | app | The strip described in section 4. |
| `NewRepositorySheet`, `MirrorSheet` | app | The two sheets. |
| `SettingsWindowController` | app | Settings window (section 9). |
| `MainMenu` | app | Builds the menu bar in code. Menu validation reads `RepositoryStore`. |

**Rules**

- View controllers never call `GitShellClient` or `GitHubClient` directly. They call methods on `RepositoryStore` and render its state.
- `RepositoryStore` is the only place that decides what happens after a command: refresh, selection, alerts.
- Views observe the store with `withObservationTracking`, wrapped in a small helper that registers again after every change. Each view controller sets this up in `viewDidLoad`.
- Tables are fed by `NSTableViewDiffableDataSource` with stable identifiers: repository name; full refname; commit hash.

## 6. SSH transport

`ProcessSSHTransport` runs the system `/usr/bin/ssh` once per command and keeps a shared connection open between commands, so clicking through repositories costs milliseconds instead of a full SSH handshake each time.

**Invocation**

```
/usr/bin/ssh -T
  -o BatchMode=yes
  -o ConnectTimeout=10
  -o ServerAliveInterval=15
  -o ServerAliveCountMax=2
  -o ControlMaster=auto
  -o ControlPath=<control directory>/cm-%C
  -o ControlPersist=60
  -p <port>
  <user>@<host> <command> [args…]
```

- `BatchMode=yes` because a GUI app has no terminal: ssh must fail instead of waiting at a password, passphrase or host-key prompt.
- The control directory is `/tmp/gitshell-<uid>/`, created with mode 0700. It is used only if it is a real directory (not a symlink), owned by the user, with mode exactly 0700; `/tmp` is shared by all users, so someone else could have created the path first. Otherwise GitShell runs without connection sharing.
- macOS limits socket paths to 104 bytes including the terminating NUL. While setting up the master, ssh first binds to `<ControlPath>.<16 random characters>`, so the expanded path (with `%C` as 40 characters) may use at most 86 bytes. If it is longer, use `-o ControlMaster=no` and leave out `ControlPath` and `ControlPersist`. A directory under the home folder, such as `~/Library/Caches/<bundle id>/`, is too long for this on a typical Mac.
- The executable path is a property, `/usr/bin/ssh` by default, so tests can point it at a script (section 11).
- Remote arguments are passed as separate `Process` arguments. ssh joins them with spaces, and `git-shell` splits them again. This is safe only because every argument has passed `Validation` (no spaces, no quotes). Free text goes only through stdin (`describe`).
- The environment is inherited unchanged. GUI apps receive `SSH_AUTH_SOCK` from launchd, so the macOS ssh-agent and Keychain-stored keys work without extra code.

**Pipes**

- stdin: the command's `Data` for `describe` (UTF-8 text plus `\n`), written and then closed. For every other command, `FileHandle.nullDevice`, so ssh never reads from the app's stdin.
- stdout and stderr: separate `Pipe`s, both read concurrently until EOF while the process runs. Reading one only after the other has finished deadlocks once a pipe buffer (64 KiB) fills, which a long `log` does.
- The result is returned after both pipes reach EOF *and* `terminationHandler` has fired.

**Timeouts**

| Command | Timeout |
| --- | --- |
| `protocol`, `list`, `refs`, `log`, `mirror-status`, `create`, `delete`, `rename`, `describe`, `set-head`, `detach` | 30 s |
| `sync` | 11 min (the server may wait up to 10 min for a running cron sync) |
| `mirror` | none; the user cancels |

On timeout: send SIGTERM; if the process is still running after 2 s, SIGKILL. Then throw `GitShellError.timeout`.

**Cancellation:** the transport runs inside `withTaskCancellationHandler`. Cancelling the Swift task terminates the process the same way and throws `CancellationError`. When ssh ends, the server sends SIGHUP to the remote command; `mirror` cleans up its temporary clone on SIGHUP.

**Concurrency limit:** at most 4 ssh processes at a time, enforced by an async semaphore inside the transport. The rest wait in FIFO order.

**Host keys:** with `BatchMode=yes`, an unknown or changed host key makes ssh exit 255. The connection-failed state shows ssh's message and the hint to connect once in Terminal (section 4). The app never edits `known_hosts`.

## 7. Data model and parsing

Every record type maps to one immutable `Sendable` struct. Empty protocol fields become `nil`, never empty strings, except for free text, where empty is a valid value.

```swift
public struct Repository: Sendable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let defaultBranch: String?        // head; nil for an empty repository
    public let lastChange: Date?             // nil for an empty repository
    public let sizeKiB: Int
    public let mirror: MirrorInfo?           // nil for a normal repository
    public let description: String           // may be empty
}

public struct MirrorInfo: Sendable, Hashable {
    public let upstream: URL                 // https://github.com/<owner>/<repo>.git
    public let lastSuccessfulSync: Date?
    public let lastAttemptFailed: Bool
    public var webURL: URL { /* upstream without ".git" */ }
}

public struct Ref: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable { case branch, tag }
    public var id: String { fullName }
    public let kind: Kind
    public let fullName: String              // refs/heads/main
    public let name: String                  // main
    public let commit: String                // 40 hex characters
    public let date: Date?
    public let subject: String
}

public struct Commit: Sendable, Hashable, Identifiable {
    public var id: String { hash }
    public let hash: String
    public let parents: [String]             // empty for a root commit
    public let date: Date
    public let author: String
    public let subject: String
    public var isMerge: Bool { parents.count > 1 }
}

public struct MirrorStatus: Sendable, Hashable {
    public let upstream: URL
    public let lastSuccessfulSync: Date?
    public let lastAttemptFailed: Bool
    public let message: String               // empty after a successful attempt
}
```

**Parsing rules**

1. Decode stdout as UTF-8, replacing invalid bytes with U+FFFD (`String(decoding:as:)`); old commits may not be valid UTF-8.
2. Split on `\n`. Ignore empty lines, including the one after the final newline.
3. Split each line on `\t` with `maxSplits: N - 1` and `omittingEmptySubsequences: false`. A line with fewer than N fields throws `malformedOutput`.
4. Dates: parse as `Int`, convert with `Date(timeIntervalSince1970:)`. Empty means `nil` where the field is optional. Anything else throws `malformedOutput`.
5. `size-kib` must parse as `Int`.
6. A Repository is a mirror when `upstream` is not empty. `sync-state` must then be `ok` or `error`. For a normal repository it must be empty.
7. Ref kind comes from the prefix of `refname`: `refs/heads/` means branch, `refs/tags/` means tag. Skip any other prefix. `name` is `refname` without that prefix.
8. `parents` is split on single spaces. Empty means `[]`.
9. `protocol` output is trimmed of whitespace before it is compared.

**Errors**

```swift
public enum GitShellError: Error, Sendable, Equatable {
    case server(code: ServerErrorCode, message: String)
    case connection(message: String)
    case unexpected(exitStatus: Int32, stderr: String)
    case protocolMismatch(serverVersion: String)
    case malformedOutput(command: String, line: String)
    case timeout(command: String)
    case invalidArgument(String)              // client-side validation, nothing was sent
}

public enum ServerErrorCode: String, Sendable {
    case usage
    case invalidName = "invalid-name", invalidRef = "invalid-ref", invalidRev = "invalid-rev"
    case invalidCount = "invalid-count", invalidURL = "invalid-url"
    case notFound = "not-found", exists
    case notMirror = "not-mirror", isMirror = "is-mirror"
    case syncFailed = "sync-failed"
    case unknown
}
```

Mapping a `CommandResult` to an error:

1. Exit 0: success; parse stdout.
2. Exit 255: `.connection` with stderr trimmed.
3. Otherwise, take the first stderr line that starts with `error\t`, split it into 3 fields, and return `.server` with the code (an unknown code becomes `.unknown`) and the message.
4. No such line: `.unexpected` with the exit status and stderr trimmed.

`GitShellError` conforms to `LocalizedError`. Its description is the server or ssh message, without the code, ready for an alert.

**Client-side validation** (`Validation`; same rules as the server)

- Repository name: matches `^[A-Za-z0-9_][A-Za-z0-9._-]*$` and does not end in `.git`. Error texts for the sheet: "Use letters, digits, dot, underscore and hyphen only", "Can't start with a dot or hyphen", "Leave out .git; it is added on the server".
- GitHub URL, after normalising: trim whitespace, add `https://` when the input starts with `github.com/`, drop one trailing `/`. It must then match `^https://github\.com/([A-Za-z0-9_][A-Za-z0-9._-]*)/([A-Za-z0-9_][A-Za-z0-9._-]*?)(\.git)?$`.
- Suggested mirror name: the second capture group, the repo segment without `.git`.
- Branch for `set-head`: comes only from the refs list, so no free-text input is needed.
- `GitShellCommand` runs these checks and throws `.invalidArgument` before the transport is called.

## 8. State, concurrency and refresh

`RepositoryStore` owns all app state on the main actor. Reads may overlap; changes run strictly one at a time; a result that arrives after its selection has changed is thrown away.

**State**

```swift
@MainActor @Observable
final class RepositoryStore {
    enum ConnectionState { case connecting, connected, failed(GitShellError), protocolMismatch(String) }

    private(set) var connection: ConnectionState
    private(set) var repositories: [Repository]        // sorted, unfiltered
    var filterText: String                             // drives `visibleRepositories`
    var selectedRepositoryName: String?
    private(set) var refs: [Ref]
    var selectedRefName: String?                       // full refname
    private(set) var commits: [Commit]
    private(set) var commitLimit: Int                  // 50, 100, … 1000
    private(set) var mirrorStatus: MirrorStatus?
    private(set) var runningCommands: Int              // drives the toolbar spinner
    private(set) var isChanging: Bool                  // a change is running
    private(set) var lastListDate: Date?
}
```

The exact property set may grow, but views read state only from the store, and only the store writes it.

**Reads** (`list`, `refs`, `log`, `mirror-status`)

- Each dependent load runs in its own `Task`, stored on the store. Changing the repository selection cancels the running `refs`, `log` and `mirror-status` tasks and starts new ones. Changing the ref selection cancels and restarts `log`.
- Every load captures the selection it was started for. When the result arrives, it is applied only if that selection is still current.
- The lower panes are cleared immediately when the repository selection changes, so stale refs or history never show under a new name.

**Changes** (`create`, `delete`, `rename`, `describe`, `set-head`, `mirror`, `sync`, `detach`)

- Run one at a time. While `isChanging` is true, every menu item and toolbar button that changes something is disabled. Reads continue.
- On success, run the refresh from FR-21 with the selection rule for that action, then set `isChanging = false`.
- On failure, present the error alert (FR-25), refresh anyway (the server state may have changed partly, for example a `sync` that recorded a failure), then set `isChanging = false`.
- `mirror` is the one cancellable change. The sheet's Cancel cancels its task, the transport ends ssh, and the store refreshes.

**Refresh triggers**

| Trigger | Action |
| --- | --- |
| Launch, Retry, settings changed | `protocol`, then `list` |
| ⌘R | `list`, then reload the selection's refs, history and mirror status |
| A change completed (success or failure) | as ⌘R, with that action's selection rule |
| App becomes active, last `list` older than 60 s | as ⌘R |

**Connection loss while connected:** a read or change that fails with `.connection` switches the store to `.failed`. The window then shows the connection-failed state. Retry starts again from `protocol`.

## 9. Settings and persistence

One small settings window (⌘,) with four fields. Everything is stored in `UserDefaults`. The app stores no secrets: keys and passphrases stay with ssh-agent and the Keychain.

| Setting | Key | Default | Rule |
| --- | --- | --- | --- |
| Host | `server.host` | `git.example.com` | not empty, no whitespace, no leading `-` (ssh would read it as an option) |
| User | `server.user` | `git` | not empty, no whitespace, no leading `-` |
| Port | `server.port` | `22` | 1–65535 |
| Repository path (clone URLs only) | `server.repositoryPath` | `repos` | not empty, no whitespace, no leading or trailing `/` |

- The settings window is a plain `NSWindowController` with a grid of labels and text fields and an Apply button. Apply is enabled only when every field is valid and something changed. Apply saves the values and reconnects (FR-1).
- Repository path only affects clone URLs. The server's own repository directory is fixed in `gsc-lib.sh`.

**Other persisted state**

| What | Where |
| --- | --- |
| Last selected repository | `UserDefaults` key `ui.lastSelectedRepository` |
| Window frame | `NSWindow` frame autosave name `MainWindow` |
| Split positions | `NSSplitView` autosave names `MainSplit`, `DetailSplit` |
| Table column widths, order, sort | `NSTableView` autosave names `RepositoriesTable`, `HistoryTable` |
| List fonts (FR-26) | `UserDefaults` keys `ui.repositoriesFont`, `ui.historyFont` (archived `NSFont`; absent for the system font) |
| ssh control sockets | `/tmp/gitshell-<uid>/`, disposable |

Nothing about the repositories is cached across launches. The server is the only source of truth.

## 10. Project setup, build and signing

One Git repository holds the app, the `GitShellKit` package and the server scripts. A protocol change then touches all three in one commit.

**Repository layout**

```
GitShell/
├── project.yml                      # XcodeGen; the .xcodeproj is generated, not committed
├── build.sh                         # build, test, release, notarize, install, uninstall, clean
├── GitShell/                        # app target
│   ├── main.swift                   # NSApplication setup, no storyboard
│   ├── App/                         # AppDelegate, MainMenu
│   ├── Store/                       # RepositoryStore, observation helper
│   ├── UI/                          # window and view controllers, MirrorHeaderView
│   │   ├── Sheets/                  # NewRepositorySheet, MirrorSheet
│   │   └── Settings/                # SettingsWindowController
│   └── Resources/                   # Assets.xcassets (app icon), Info.plist
├── Packages/GitShellKit/
│   ├── Package.swift
│   ├── Sources/GitShellKit/
│   │   ├── Transport/               # SSHTransport, ProcessSSHTransport, AsyncSemaphore
│   │   ├── Protocol/                # GitShellCommand, RecordParser, GitShellError
│   │   ├── Models/
│   │   ├── Client/                  # GitShellClient, GitHubClient
│   │   └── Support/                 # Validation, ServerSettings
│   └── Tests/GitShellKitTests/
│       └── Fixtures/                # protocol output samples, fake-ssh script
├── GitShellTests/                   # store tests; the target also compiles GitShell/Store
└── Server/                          # copy of the deployed bundle; REPO_ROOT is a placeholder
    ├── gsc-lib.sh
    ├── git-shell-commands/
    ├── bin/sync-mirrors
    └── PROTOCOL.md
```

**Build settings**

| Setting | Value |
| --- | --- |
| Language | Swift 6 language mode, strict concurrency `complete` |
| Deployment target | macOS 15.0 |
| UI | AppKit, all UI in code; no storyboards, no XIBs |
| Bundle identifier | `com.panjas.git-shell` (confirmed 2026-11-30) |
| App Sandbox | off (the app runs `/usr/bin/ssh` and reads `~/.ssh` through it) |
| Hardened Runtime | on, no exceptions needed |
| Signing | Debug ad-hoc; Release Developer ID Application (team `8J2G689FCZ`) with secure timestamp, notarized by `build.sh notarize` |
| Dependencies | none beyond the SDK |
| `LSApplicationCategoryType` | `public.app-category.developer-tools` |

**Commands** (`./build.sh build | test | release | notarize | install [--notarize] | uninstall | clean` wraps these)

```
xcodegen generate
xcodebuild -project GitShell.xcodeproj -scheme GitShell -configuration Debug build
xcodebuild -project GitShell.xcodeproj -scheme GitShell test
swift test --package-path Packages/GitShellKit
```

The app target depends on `GitShellKit` as a local package declared in `project.yml`. The `Server/` directory is not part of the build; it is copied to the server by hand, and the protocol contract stays in its `PROTOCOL.md`.

## 11. Testing

All of `GitShellKit` is covered by Swift Testing with no network access. The app's store is tested against a fake client in the `GitShellTests` target, which compiles `GitShell/Store` directly instead of hosting the app. A short manual checklist against the real server closes each milestone.

| Area | What to test | How |
| --- | --- | --- |
| Parser | every record type; TAB inside the last field; empty optional fields; empty output; missing trailing newline; invalid UTF-8; too few fields; non-numeric date or size; `sync-state` inconsistent with `upstream`; ref prefixes other than heads and tags are skipped | fixture strings in `Fixtures/`, `@Test(arguments:)` |
| Error mapping | every exit status and error code from section 2; unknown code; exit 255; exit 1 with raw stderr; the error line preceded by other stderr lines; empty stderr | constructed `CommandResult` values |
| Commands | argument list for every command; stdin only for `describe`; validation runs before the transport is called | a recording fake `SSHTransport` |
| Validation | names: `slopctl`, `a`, `_x`, `v1.2` valid; `bad/name`, `../x`, `foo.git`, `-x`, `.hidden`, `a b`, empty invalid. URLs: `github.com/o/r`, `https://github.com/o/r.git`, trailing `/` valid; other hosts, `https://github.com/a`, `https://github.com/a/b/c`, `https://github.com/--upload-pack=x/b`, `https://github.com/../etc`, `http://` invalid; name suggestion; `<owner>/<repo>` path | `@Test(arguments:)` |
| GitHub description | request URL drops `.git`; description trimmed; `null` or missing description is empty; a non-200 response throws; an invalid URL throws without a request | `GitHubClient` with a stub loader |
| Process transport | argument and stdin passing; 5 MB on stdout and stderr at once completes without deadlock; exit status passed through; timeout sends SIGTERM then SIGKILL; task cancellation ends the process; at most 4 processes at once | a fake-ssh shell script in `Fixtures/` set as the executable path; it echoes its arguments, stdin and environment variables that steer its output and exit status |
| Store | selection kept across refresh, follows a rename, moves to the next row after delete; stale `refs`/`log` results dropped after a selection change; changes serialised and `isChanging` toggled; `.connection` moves to the failed state; protocol mismatch blocks; a failed GitHub request gives an empty description | `@MainActor` tests with a fake `GitShellClient` behind a protocol |

The app target has no UI tests. The store holds all the logic and is tested directly; the views only render it.

**Server scripts:** not tested by this project's test suite. The bundle in `Server/` was tested against throwaway repositories through a real `git-shell` before deployment and works on the production server. Changes to it need the same kind of test.

## 12. Milestones and acceptance criteria

Four milestones, built in order. A milestone is done when its automated tests pass and every acceptance item below is ticked against the real server.

**M1 — GitShellKit**

Transport, commands, parser, models, errors, validation, client, all tests from section 11.

- [ ] `swift test --package-path Packages/GitShellKit` passes with no warnings under strict concurrency.
- [ ] A temporary test against the real server (not committed) gets `1` from `protocol` and the same repositories from `list()` as `ssh git@<host> list`.

**M2 — Read-only app**

Window, three panes, mirror header, filter, refresh, Copy Clone URL, Copy Commit Hash, every empty and error state. FR-1 to FR-10, FR-16, FR-17, FR-21, FR-23, FR-24.

- [ ] With ssh-agent loaded, the app shows the same repositories as `ssh git@<host> list`, with mirrors and failed syncs marked.
- [ ] Selecting a repository shows its branches and tags, with the default branch selected and its history loaded.
- [ ] Scrolling the history of a repository with more than 50 commits loads more without the list jumping.
- [ ] With the network off, the connection-failed state appears; with it back on, Retry recovers.
- [ ] Changing the port in settings to a closed port shows the connection-failed state; changing it back recovers.

**M3 — Changes**

Every action in FR-11 to FR-15 and FR-18 to FR-20, the alerts, change serialisation, FR-22, FR-25.

- [ ] Create, rename, edit description, set default branch and move to trash each work, and `ssh git@<host> list` confirms the result.
- [ ] Creating a repository with an existing name shows the server's `exists` message in an alert.
- [ ] Mirroring a public GitHub repository succeeds; cancelling a mirror halfway leaves no repository behind.
- [ ] Sync Now updates the mirror header; Detach turns the mirror into a normal repository.
- [ ] While a change runs, every other change is disabled and browsing still works.

**M4 — Polish and release**

Settings window, menu validation, list fonts (FR-26), keyboard navigation (Tab between panes, arrow keys in every list, Return to rename), app icon, signed and notarized build.

- [ ] Every menu item's enabled state matches the table in section 4.
- [ ] The app can be used without a mouse for browsing, renaming and refreshing.
- [ ] A font and size chosen for the repositories table and another for the history table are both back after quitting and relaunching; Actual Size returns to the system font.
- [ ] A Developer ID build, notarized and stapled, launches on a second Mac and connects.

## 13. Out of scope and future work

None of these is part of v1. Items that need new server commands also need protocol version 2, changed together in `Server/` and `GitShellKit`.

| Item | Needs on the server |
| --- | --- |
| Trash: list, restore, empty | `trash-list`, `restore`, `purge` |
| File browsing and diffs | `tree`, `blob`, `diff` |
| Private GitHub mirrors | a read-only GitHub token for the `git` user, renewed when it expires |
| Git LFS objects in mirrors | LFS fetch in `sync_repo`, storage for LFS objects |
| Mirrors from forges other than GitHub | wider URL validation |
| Several servers in one window | nothing; client work only |
| Access control and collaborators | a different server model; out of scope for this design |
| iPad or iPhone app | nothing; a separate project |
