import AppKit

/// Builds the menu bar in code (spec section 4). Items target the responder chain;
/// `MainWindowController` validates them against the store.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let mainMenu = NSMenu()
        mainMenu.addItem(Self.submenuItem(Self.applicationMenu()))
        mainMenu.addItem(Self.submenuItem(Self.fileMenu()))
        mainMenu.addItem(Self.submenuItem(Self.editMenu()))
        mainMenu.addItem(Self.submenuItem(Self.formatMenu()))
        mainMenu.addItem(Self.submenuItem(Self.viewMenu()))
        mainMenu.addItem(Self.submenuItem(Self.repositoryMenu()))
        let windowMenu = Self.windowMenu()
        mainMenu.addItem(Self.submenuItem(windowMenu))
        NSApp.windowsMenu = windowMenu
        let helpMenu = NSMenu(title: "Help")
        mainMenu.addItem(Self.submenuItem(helpMenu))
        NSApp.helpMenu = helpMenu
        return mainMenu
    }

    /// The Repository menu's items, also used as the repositories table's context menu (with Copy Clone URL).
    static func repositoryItems(includingCopyCloneURL: Bool) -> [NSMenuItem] {
        var items = [
            Self.item("Rename", #selector(MainWindowController.renameRepository(_:))),
            Self.item("Edit Description", #selector(MainWindowController.editDescription(_:))),
            NSMenuItem.separator(),
            Self.item("Set as Default Branch", #selector(MainWindowController.setDefaultBranch(_:))),
            NSMenuItem.separator(),
            Self.item("Sync Now", #selector(MainWindowController.syncNow(_:)), key: "r", modifiers: [.command, .option]),
            Self.item("Open on GitHub", #selector(MainWindowController.openOnGitHub(_:))),
            Self.item("Detach from Upstream…", #selector(MainWindowController.detachFromUpstream(_:))),
            NSMenuItem.separator(),
            Self.item("Move to Trash…", #selector(MainWindowController.moveToTrash(_:)), key: "\u{8}", modifiers: [.command])
        ]
        if includingCopyCloneURL == true {
            items.insert(
                contentsOf: [Self.item("Copy Clone URL", #selector(MainWindowController.copyCloneURL(_:))), NSMenuItem.separator()], at: 3)
        }
        return items
    }

    // MARK: - Menus

    private static func applicationMenu() -> NSMenu {
        let menu = NSMenu(title: "GitShell")
        menu.addItem(Self.item("About GitShell", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        menu.addItem(.separator())
        menu.addItem(Self.item("Settings…", #selector(AppDelegate.showSettings(_:)), key: ","))
        menu.addItem(.separator())
        let servicesMenu = NSMenu(title: "Services")
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        services.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        menu.addItem(services)
        menu.addItem(.separator())
        menu.addItem(Self.item("Hide GitShell", #selector(NSApplication.hide(_:)), key: "h"))
        menu.addItem(Self.item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), key: "h", modifiers: [.command, .option]))
        menu.addItem(Self.item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(Self.item("Quit GitShell", #selector(NSApplication.terminate(_:)), key: "q"))
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(Self.item("New Repository…", #selector(MainWindowController.newRepository(_:)), key: "n"))
        menu.addItem(
            Self.item("Mirror from GitHub…", #selector(MainWindowController.mirrorFromGitHub(_:)), key: "n", modifiers: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(Self.item("Close", #selector(NSWindow.performClose(_:)), key: "w"))
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(Self.item("Undo", Selector(("undo:")), key: "z"))
        menu.addItem(Self.item("Redo", Selector(("redo:")), key: "z", modifiers: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(Self.item("Cut", #selector(NSText.cut(_:)), key: "x"))
        menu.addItem(Self.item("Copy", #selector(NSText.copy(_:)), key: "c"))
        menu.addItem(Self.item("Paste", #selector(NSText.paste(_:)), key: "v"))
        menu.addItem(Self.item("Select All", #selector(NSText.selectAll(_:)), key: "a"))
        menu.addItem(.separator())
        menu.addItem(Self.item("Copy Clone URL", #selector(MainWindowController.copyCloneURL(_:)), key: "c", modifiers: [.command, .shift]))
        menu.addItem(Self.item("Copy Commit Hash", #selector(MainWindowController.copyCommitHash(_:)), key: "c", modifiers: [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(Self.item("Find", #selector(MainWindowController.focusSearch(_:)), key: "f"))
        return menu
    }

    /// FR-26: the font panel changes the font of the focused list.
    private static func formatMenu() -> NSMenu {
        let menu = NSMenu(title: "Format")
        let showFonts = Self.item("Show Fonts", #selector(NSFontManager.orderFrontFontPanel(_:)), key: "t")
        showFonts.target = NSFontManager.shared
        menu.addItem(showFonts)
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "View")
        menu.addItem(Self.item("Refresh", #selector(MainWindowController.refresh(_:)), key: "r"))
        menu.addItem(.separator())
        menu.addItem(Self.item("Bigger", #selector(FontAdjustableTableView.makeListFontBigger(_:)), key: "+"))
        menu.addItem(Self.item("Smaller", #selector(FontAdjustableTableView.makeListFontSmaller(_:)), key: "-"))
        menu.addItem(Self.item("Actual Size", #selector(FontAdjustableTableView.resetListFont(_:)), key: "0"))
        menu.addItem(.separator())
        menu.addItem(Self.item("Show Toolbar", #selector(NSWindow.toggleToolbarShown(_:)), key: "t", modifiers: [.command, .option]))
        menu.addItem(Self.item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), key: "f", modifiers: [.command, .control]))
        return menu
    }

    private static func repositoryMenu() -> NSMenu {
        let menu = NSMenu(title: "Repository")
        for item in Self.repositoryItems(includingCopyCloneURL: false) {
            menu.addItem(item)
        }
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(Self.item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        menu.addItem(Self.item("Zoom", #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(Self.item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    // MARK: - Helpers

    private static func submenuItem(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func item(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if key.isEmpty == false {
            item.keyEquivalentModifierMask = modifiers
        }
        return item
    }
}
