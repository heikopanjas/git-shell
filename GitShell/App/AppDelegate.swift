import AppKit
import GitShellKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store: RepositoryStore
    private var mainWindowController: MainWindowController?
    private var settingsWindowController: SettingsWindowController?

    override init() {
        // One transport for the app's lifetime, so its 4-process limit and shared ssh connection span settings changes.
        let transport = ProcessSSHTransport()
        self.store = RepositoryStore { settings in
            return GitShellClient(settings: settings, transport: transport)
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) -> Void {
        NSApp.mainMenu = MainMenu.make()
        let controller = MainWindowController(store: self.store)
        controller.showWindow(nil)
        self.mainWindowController = controller
        self.store.connect()
    }

    func applicationDidBecomeActive(_ notification: Notification) -> Void {
        self.store.applicationDidBecomeActive()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    @objc func showSettings(_ sender: Any?) -> Void {
        if self.settingsWindowController == nil {
            self.settingsWindowController = SettingsWindowController(store: self.store)
        }
        self.settingsWindowController?.showSettings()
    }
}
