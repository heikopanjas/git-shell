import AppKit
import GitShellKit

/// The window content: repositories on top, details below, and the whole-window
/// connecting, connection-failed and protocol-mismatch states on top of both (spec section 4).
@MainActor
final class MainViewController: NSViewController {
    let repositoriesViewController: RepositoriesViewController
    let detailViewController: DetailViewController
    private let store: RepositoryStore
    private let splitViewController = NSSplitViewController()
    private let statusView = PlaceholderView()
    private var hasAppliedDefaultDivider = false
    private var observers: [ObservationLoop] = []

    init(store: RepositoryStore) {
        self.store = store
        self.repositoriesViewController = RepositoriesViewController(store: store)
        self.detailViewController = DetailViewController(store: store)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() -> Void {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1_200, height: 760))

        self.splitViewController.splitView.isVertical = false
        self.splitViewController.splitView.dividerStyle = .thin
        self.splitViewController.splitView.autosaveName = "MainSplit"
        let top = NSSplitViewItem(viewController: self.repositoriesViewController)
        top.minimumThickness = 120
        let bottom = NSSplitViewItem(viewController: self.detailViewController)
        bottom.minimumThickness = 200
        self.splitViewController.addSplitViewItem(top)
        self.splitViewController.addSplitViewItem(bottom)
        self.addChild(self.splitViewController)

        let splitView = self.splitViewController.view
        splitView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(splitView)
        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        self.statusView.pin(to: view)
        self.view = view
    }

    override func viewDidLoad() -> Void {
        super.viewDidLoad()
        self.observers.append(
            ObservationLoop { [weak self] in
                self?.render()
            })
    }

    override func viewDidAppear() -> Void {
        super.viewDidAppear()
        // Default heights 45 % / 55 %, unless the split view restored saved positions.
        guard self.hasAppliedDefaultDivider == false else {
            return
        }
        self.hasAppliedDefaultDivider = true
        if UserDefaults.standard.object(forKey: "NSSplitView Subview Frames MainSplit") == nil {
            let splitView = self.splitViewController.splitView
            splitView.setPosition(splitView.bounds.height * 0.45, ofDividerAt: 0)
        }
        self.view.window?.makeFirstResponder(self.repositoriesViewController.tableView)
    }

    private func render() -> Void {
        let host = self.store.settings.host
        let destination = self.store.settings.destination
        let retry = PlaceholderView.Action(title: "Retry") { [weak self] in
            self?.store.connect()
        }
        let settings = PlaceholderView.Action(title: "Settings") {
            NSApp.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil)
        }
        switch self.store.connection {
            case .connected:
                self.statusView.hide()
            case .connecting:
                self.statusView.show(key: "connecting:\(host)", spinner: true, title: "Connecting to \(host)…", delayed: true)
            case .failed(let error):
                // ssh itself failed (exit 255): the host-key hint applies. Otherwise ssh worked but the commands did not.
                var title = "Can't use the GitShell commands on \(host)"
                var hint = ""
                if case .connection = error {
                    title = "Can't reach \(host)"
                    hint = "If this is the first connection, run ssh \(destination) once in Terminal to accept the host key."
                }
                let message = error.localizedDescription
                self.statusView.show(key: "failed:\(host):\(message)", title: title, message: message, hint: hint, actions: [retry, settings])
            case .protocolMismatch(let version):
                let message = "The server scripts speak protocol \(version); this GitShell needs \(GitShellClient.supportedProtocolVersion)."
                self.statusView.show(key: "mismatch:\(version)", title: message, actions: [retry, settings])
        }
    }
}
