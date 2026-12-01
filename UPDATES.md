# Recent Updates & Decisions

This file is the append-only log of project decisions and notable changes, maintained by coding agents following the `recent-updates` skill. Everything below the marker line is user-owned history: slopctl never overwrites it during init or merge.

<!-- {changelog} -->

### 2026-12-01 08:55 (v0.4.0, swift-format line length 187)

- .swift-format line length raised from 147 to 187 columns, taken from the refreshed slopctl template; agents.md formatting rule updated to match
- rationale: the owner accepted the template value so the formatter config and agents.md agree
- no version bump: tooling configuration only, no code change

### 2026-12-01 09:00 (v0.4.0, adjustable list fonts)

- the repositories table and the history table each have their own font (fr-26): format > show fonts (cmd-t) opens the font panel for the focused table; view > bigger, smaller, actual size (cmd-plus, cmd-minus, cmd-0) change the size by 1 pt between 9 and 36 pt
- new FontAdjustableTableView (app, UI) handles the font panel, the size actions, row height (line height plus 8 pt, which keeps 24 pt rows at 13 pt) and saving; RepositoriesTableView now subclasses it
- fonts are saved as archived NSFont under ui.repositoriesFont and ui.historyFont; the system font is saved as no value, so a later system font change still applies
- the commit hash column stays monospaced at the chosen size; DisplayFormat.monospacedFont and the font parameter of TextCellView were removed as unused
- rationale: the owner asked for adjustable fonts per list that survive restarts; the standard font panel gives family, typeface and size without a custom settings ui
- spec gained fr-26, menu rows, a persisted-state row and an m4 acceptance item; readme shortcuts updated
- version bump: 0.3.0 to 0.4.0 (MINOR - new feature)

### 2026-12-01 08:20 (v0.3.0, server scripts added)

- added the deployed server bundle as Server/ (capitalised like Docs/): gsc-lib.sh, git-shell-commands/ (13 protocol commands plus help), bin/sync-mirrors and PROTOCOL.md; docs now say Server/ instead of server/
- the repository copy uses placeholders: REPO_ROOT=/home/git/repos in gsc-lib.sh, git@<host> in PROTOCOL.md; the real directory is set when deploying and never committed
- PROTOCOL.md keeps its own wording; AGENTS.md now asks for agreement in content with spec section 2 instead of identical text; spec section 2 mentions help as a human-only command
- readme lists Server/ in the layout and explains deployment
- rationale: the spec's rule that a protocol change touches the server scripts, GitShellKit and PROTOCOL.md together needs the scripts in the repository; the repository is public, so it names no real server or user
- version bump: none (server scripts and documentation, no app change)

### 2026-12-01 07:55 (v0.3.0, mirror description from github)

- the mirror sheet fills in the description from the github rest api (GET api.github.com/repos/<owner>/<repo>) half a second after the url last changed, unless the user typed one; clearing the field hands it back to github (fr-18)
- new GitHubClient in GitShellKit with an injectable url loader; Validation gained gitHubRepositoryPath; RepositoryStore.gitHubDescription returns an empty string on any failure, with no alert
- this is the app's first network access outside ssh: unauthenticated, read-only, no credentials; spec section 1, fr-18, the component table and the test table say so
- rationale: the server scripts are not in this repository, so fetching on the server would need protocol version 2; the app-side request keeps protocol 1 and lets the user see and edit the description before mirroring
- 4 new gitshellkit tests (52) and 1 new store test (23)
- version bump: 0.2.2 to 0.3.0 (MINOR - new feature)

### 2026-12-01 (v0.2.2, server name removed from the repository)

- removed the server's real host name from the code, tests, spec, README and AGENTS.md; prose now says a git server reached over ssh and uses git@<host>
- default settings are now placeholders: host git.example.com, repository path repos (was the real host and a personal path); the settings field placeholder follows
- readme says to set host and repository path before the first connection
- the 2026-11-30 13:45 entry keeps its old wording, since the log is append-only
- rationale: the repository is public on GitHub and should not name or default to one private server
- version bump: 0.2.1 to 0.2.2 (PATCH - changed default settings, no new feature)

### 2026-11-30 14:10 (v0.2.1, develop is the default branch)

- the owner created develop and made it the default branch on GitHub; main and develop both point at 6bb9bfe
- AGENTS.md commit protocol: commits go to develop, not main, unless the owner asks
- rationale: agents need to know which branch to commit to without asking each session
- version bump: none (workflow only)

### 2026-11-30 13:57 (v0.2.1, readme added)

- added LICENSE with the standard MIT text, copyright 2026 Heiko Panjas
- added README.md: what the app does, requirements, build.sh commands and outputs, notarization setup, shortcuts, settings, troubleshooting, architecture, layout, tests and milestone status
- AGENTS.md now says to keep the README in step with build, settings, test and status changes
- rationale: the repository is going to GitHub and had no entry point for readers who aren't coding agents
- version bump: none (documentation only)

### 2026-11-30 13:45 (v0.2.1, build.sh with signing, notarization and install)

- added build.sh with build, test, release, notarize, install [--notarize], uninstall and clean, following the command style of the other panjas.com app scripts
- bundle identifier set to com.panjas.git-shell (confirmed by the owner, as spec section 10 required before the first signed build); tests use com.panjas.git-shell.tests
- release config in project.yml signs with Developer ID Application, team 8J2G689FCZ, secure timestamp; debug stays ad-hoc
- notarization uses the existing Panjas-Notarize keychain profile and checks the submission status, printing Apple's log when it is not Accepted
- rationale: one command produces a signed, notarized, stapled app for other Macs (milestone M4) or installs it locally
- version bump: 0.2.0 to 0.2.1 (PATCH - build tooling and signing configuration, no behaviour change)

### 2026-11-30 13:00 (v0.2.0, appkit app and gitshellkit built)

- built GitShellKit (transport, commands, parser, models, errors, validation, client) and the AppKit app (window, three panes, mirror header, sheets, settings, menus, toolbar, app icon)
- deployment target lowered from macOS 26.0 to 15.0 in the spec and AGENTS.md
- rationale: the development Mac runs macOS 15.8 and the app needs no macOS 26 API; with 26.0 neither the app nor its tests could run here
- ssh control sockets moved from ~/Library/Caches/com.panjas.GitShell/ to /tmp/gitshell-<uid>/, and the path limit corrected from 100 to 86 bytes
- rationale: ssh binds to the control path plus a 17-byte temporary suffix first, so the spec's 100-byte check let a 91-byte path through and every connection failed with "too long for Unix domain socket"; no home-folder path fits 86 bytes reliably
- the /tmp directory is used only if it is a real directory owned by the user with mode 0700; otherwise connection sharing is off
- host and user settings may not start with "-", so ssh can't read them as options
- store tests live in a GitShellTests target that compiles GitShell/Store directly instead of hosting the app, so the store stays AppKit-free
- sources formatted with swift format using the project's .swift-format
- version bump: 0.1.0 to 0.2.0 (MINOR - first working app and library)

### 2026-11-30 (v0.1.0, agents.md filled from specification)

- filled the AGENTS.md placeholders (mission, technology stack, development guidelines, security, testing, documentation) from Docs/SPECIFICATION.md
- license set to MIT; code review is the owner reviewing every diff before commit, no pull requests
- added a rule to ask before running changing commands against the real server
- rationale: agents need the spec's constraints (AppKit only, no dependencies, layer rules, protocol v1) in the instructions file they read first
- version bump: none (documentation only, no code yet)

### 2025-10-05 (v0.1.0, initial setup)

- initial AGENTS.md setup
- established core coding standards and conventions
- defined repository structure and governance principles
