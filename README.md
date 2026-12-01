# GitShell

GitShell is a native macOS app for the bare Git repositories and GitHub mirrors on a Git server reached over SSH. Instead of typing `ssh git@<host> list` and friends by hand, you get one window with three panes: repositories across the top, branches and tags on the lower left, commit history on the lower right.

The app talks to the server only through `/usr/bin/ssh`, one process per command, using the commands the server's `git-shell` login already offers. Nothing new runs on the server. There is no web UI, no database and no daemon, and the app stores no credentials.

It is a personal tool for one user, the server owner, distributed outside the App Store with a Developer ID signature.

## What it does

- Lists every repository and mirror with its description, default branch, last change and size. Mirrors get a mirror icon, and a warning badge when their last sync failed.
- Creates, renames, describes and deletes repositories. Delete moves the repository to the server trash in `/home/git/.trash`, where it can be restored by hand.
- Mirrors public GitHub repositories, syncs them on demand and detaches them into normal repositories. The Mirror sheet fills in the description from GitHub; this one unauthenticated request to `api.github.com` is the only network access outside ssh. The server syncs mirrors every 30 minutes on its own. Detach can't be undone.
- Sets the default branch of a normal repository. Mirrors follow GitHub's default branch.
- Shows branches and tags with the default branch selected, and the commit history of the selected ref. History loads 50 commits at a time as you scroll, up to 1000.
- Copies clone URLs (`git@<host>:<repository path>/<name>.git`) and commit hashes.
- Filters the repository list by name or description.

Browsing works while a change is running. Changes run one at a time, so a second change waits until the first one has finished.

## Requirements

To run the app:

- macOS 15.0 or later
- An SSH key that can log in as `git@<host>`, loaded into the macOS ssh-agent or configured in `~/.ssh/config`
- The server's host key in `~/.ssh/known_hosts`. Run `ssh git@<host> protocol` once in Terminal; it should print `1`.

ssh runs with `BatchMode=yes`, because a GUI app has no terminal to answer prompts. A missing key, a key with a passphrase that isn't in the agent, or an unknown host key makes the connection fail instead of asking. The app never edits `known_hosts`.

To build it:

- Xcode 16 or later (Swift 6). Development happens with Xcode 26.3.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- For release builds, a "Developer ID Application" certificate for team `8J2G689FCZ` in the keychain
- For notarization, a notarytool keychain profile (see [Releases](#releases-and-notarization))

## Building and installing

`build.sh` is the normal way to build. It runs `xcodegen generate` first, because the Xcode project is generated from `project.yml` and never committed.

```sh
./build.sh build                  # Debug build, ad-hoc signed
./build.sh test                   # GitShellKit tests, store tests, swift format lint
./build.sh release                # Release archive with Developer ID signing
./build.sh notarize               # release, notarize, staple, zip for other Macs
./build.sh install                # release, then replace /Applications/GitShell.app and open it
./build.sh install --notarize     # same, notarized and stapled first
./build.sh uninstall              # quit the app and remove it from /Applications
./build.sh clean                  # remove .build and the generated Xcode project
```

| Command | Output |
| --- | --- |
| `build` | `.build/Products/Debug/GitShell.app` |
| `release` | `.build/export/GitShell.app` |
| `notarize` | `.build/Distribution/GitShell-<version>.zip` |
| `install` | `/Applications/GitShell.app` |

`install` asks a running copy of GitShell to quit and waits up to 10 seconds before it replaces the app. `uninstall` leaves the settings in place (defaults domain `com.panjas.git-shell`).

To work in Xcode, run `xcodegen generate` and open `GitShell.xcodeproj`. Edit `project.yml` for any project change; the next `xcodegen generate` overwrites the `.xcodeproj`.

### Releases and notarization

Release builds are signed with Developer ID Application, team `8J2G689FCZ`, with the hardened runtime and a secure timestamp. Debug builds stay ad-hoc signed. `build.sh release` checks both the signature and the hardened-runtime flag after export.

`build.sh notarize` uploads the app to Apple's notary service, waits for the result, staples the ticket and checks the app with Gatekeeper. If Apple rejects the app, the script prints the notary log. It uses the keychain profile `Panjas-Notarize` by default. Set `NOTARIZE_PROFILE` to use another one, and create a profile once with:

```sh
xcrun notarytool store-credentials <name> --key AuthKey_<id>.p8 --key-id <id> --issuer <uuid>
```

The version comes from `MARKETING_VERSION` in `project.yml`.

## Using the app

On launch, GitShell checks the server's protocol version, then loads the repository list. The last selected repository is selected again. The list refreshes after every change, on ⌘R, and when you switch back to the app and the list is more than a minute old. There is no timer.

| Action | Shortcut |
| --- | --- |
| New Repository | ⌘N |
| Mirror from GitHub | ⇧⌘N |
| Refresh | ⌘R |
| Sync Now (mirrors) | ⌥⌘R |
| Copy Clone URL | ⇧⌘C |
| Copy Commit Hash | ⌥⌘C |
| Filter | ⌘F |
| Font of the focused list | ⌘T (font panel), ⌘+, ⌘−, ⌘0 |
| Rename | Return on the selected repository |
| Move to Trash | ⌘⌫ |
| Settings | ⌘, |

Edit Description, Set as Default Branch, Open on GitHub and Detach from Upstream are in the Repository menu and in the context menus. Move to Trash and Detach ask for confirmation first.

Mirroring a large repository can take minutes. The sheet stays open with a progress bar until the clone is done. Cancel ends the ssh process, and the server removes its half-finished clone.

### Settings

| Setting | Default | Used for |
| --- | --- | --- |
| Host | `git.example.com` | the ssh connection |
| User | `git` | the ssh connection |
| Port | `22` | the ssh connection |
| Repository path | `repos` | clone URLs only; the server's repository directory is fixed on the server |

The defaults are placeholders: set Host and Repository path to your server before the first connection. Apply saves the settings and reconnects. Everything else (window frame, split positions, column widths, the fonts of the repository and history lists and sort order, last selection) is saved automatically. Repository data is never cached; the server is the only source of truth.

### Troubleshooting

**"Can't reach <host>".** The window shows ssh's own message. Run `ssh git@<host> protocol` in Terminal. If that asks for a password, a passphrase or a host-key confirmation, fix it there (`ssh-add --apple-use-keychain <key>` for the passphrase), then click Retry.

**"The server scripts speak protocol n".** The server and the app disagree on the protocol version. Every action is disabled until they match. Update whichever side is older.

**Each command is slow.** GitShell shares one ssh connection between commands through a control socket in `/tmp/gitshell-<uid>/`. It uses that directory only if it is a real directory owned by you with mode 0700. If something else created the path first, the app still works, but every command opens a new connection. Delete the directory and restart the app.

## How it works

```text
AppKit UI              window, three panes, sheets, settings, menus
   │
RepositoryStore        @MainActor @Observable: connection, selection, refresh, one change at a time
   │
GitShellClient         one async method per server command, no state            ┐
   │                                                                             │ GitShellKit
GitShellCommand  ·  RecordParser  ·  SSHTransport                                │ (no AppKit)
validates args      TSV to models     runs /usr/bin/ssh, 4 at once, timeouts     ┘
   │
/usr/bin/ssh git@<host> <command> [args]
```

Each layer uses only the one below it. View controllers call the store and render its state. The store is the only caller of the client, and `ProcessSSHTransport` is the only code that starts a process.

A few details that matter:

- The server answers in tab-separated records, one per line. The last field is free text and may contain tabs, so the parser splits each line into exactly N fields.
- Every argument passes the same validation rules the server applies before it reaches ssh. ssh joins arguments with spaces and `git-shell` splits them again, so a name with a space must never get that far. Free text, which means descriptions, goes through stdin.
- ssh connection sharing (`ControlMaster`) makes clicking through repositories cost milliseconds instead of a handshake each. The socket lives in `/tmp` because macOS limits socket paths to 104 bytes, and ssh adds a 17-byte suffix while it sets the socket up. That leaves 86 bytes, which a path under the home folder doesn't reliably fit.
- Commands time out after 30 seconds. `sync` gets 11 minutes, because the server may wait up to 10 for a cron sync of the same mirror. `mirror` has no timeout; you cancel it. A timed-out or cancelled command gets SIGTERM, then SIGKILL 2 seconds later.
- Results that arrive after the selection has moved on are dropped, so a slow `refs` for one repository can't overwrite the next one.

[Docs/SPECIFICATION.md](Docs/SPECIFICATION.md) is the full design: the server protocol (section 2), functional requirements FR-1 to FR-26 (section 3), the UI, architecture, transport, parsing and concurrency rules.

## Project layout

```text
project.yml                  XcodeGen project definition
build.sh                     build, test, release, notarize, install, uninstall, clean
GitShell/                    app target
  App/                       AppDelegate, MainMenu
  Store/                     RepositoryStore and its state types, no AppKit
  UI/                        window and view controllers, cells, mirror header
  UI/Sheets/                 New Repository and Mirror from GitHub sheets
  UI/Settings/               settings window
  Resources/                 app icon
GitShellTests/               store tests against a fake client
Packages/GitShellKit/        Swift package: Transport, Protocol, Models, Client, Support
  Tests/GitShellKitTests/    parser, errors, commands, validation, transport tests
    Fixtures/                protocol output samples and the fake-ssh script
Server/                      the server scripts, copied to the server by hand
  gsc-lib.sh                 shared helpers, installed as /home/git/.gsc-lib.sh
  git-shell-commands/        one script per protocol command, plus help
  bin/sync-mirrors           cron job that syncs every mirror
  PROTOCOL.md                the protocol contract, same as spec section 2
Docs/SPECIFICATION.md        the design
AGENTS.md                    instructions for coding agents
UPDATES.md                   log of decisions and notable changes
```

`Server/` isn't part of the build. To deploy it, set `REPO_ROOT` in `gsc-lib.sh` to the server's repository directory, copy the files to the paths in the server layout table of spec section 2, and run `/home/git/bin/sync-mirrors` from the `git` user's crontab every 30 minutes.

## Testing

```sh
./build.sh test
```

This runs three things:

1. `swift test --package-path Packages/GitShellKit`: 52 tests for the parser, error mapping, commands, validation, the GitHub description request and the process transport. The transport tests run a fake-ssh shell script instead of `/usr/bin/ssh`, and the GitHub tests use a stub loader, so no test touches the network. They cover 5 MB on stdout and stderr at once, timeouts, cancellation and the four-process limit.
2. `xcodebuild test`: 23 tests for `RepositoryStore` against a fake client whose calls a test can hold and release, to check races such as stale results and changes running one at a time.
3. `swift format lint --strict` with the project's `.swift-format`.

There are no UI tests. The store holds the logic, and the views only render it.

The server scripts aren't covered by this test suite. Test changes to them against throwaway repositories through a real `git-shell` before deploying them.

## Status

Version 0.4.0. The spec has four milestones:

- **M1, GitShellKit.** Done. All tests pass, and the client reads the real server.
- **M2, read-only app.** Done. Checked against the real server with read-only commands: list, refs, history, mirror status.
- **M3, changes.** Built and covered by the store tests, but not yet checked against the real server.
- **M4, polish and release.** Settings, menus, keyboard use and the app icon are in. Release builds are signed and pass Gatekeeper's Developer ID check. Notarization hasn't been run yet, and the build hasn't been tried on a second Mac.

Left out of v1 on purpose: a trash browser with restore, file browsing and diffs, private GitHub mirrors, Git LFS, forges other than GitHub, and several servers in one window. Spec section 13 lists what each would need on the server.

## License

MIT. See [LICENSE](LICENSE).
