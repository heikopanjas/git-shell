import AppKit
import GitShellKit

/// The bottom item: the mirror header strip above branches & tags | history.
@MainActor
final class DetailViewController: NSViewController {
    let refsViewController: RefsViewController
    let historyViewController: HistoryViewController
    private let store: RepositoryStore
    private let mirrorHeader = MirrorHeaderView()
    private let splitViewController = NSSplitViewController()
    private let placeholder = PlaceholderView()
    private var hasAppliedDefaultDivider = false
    private var observers: [ObservationLoop] = []

    init(store: RepositoryStore) {
        self.store = store
        self.refsViewController = RefsViewController(store: store)
        self.historyViewController = HistoryViewController(store: store)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() -> Void {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1_200, height: 420))

        self.splitViewController.splitView.isVertical = true
        self.splitViewController.splitView.dividerStyle = .thin
        self.splitViewController.splitView.autosaveName = "DetailSplit"
        let refsItem = NSSplitViewItem(viewController: self.refsViewController)
        refsItem.minimumThickness = 200
        refsItem.holdingPriority = NSLayoutConstraint.Priority(260)
        let historyItem = NSSplitViewItem(viewController: self.historyViewController)
        historyItem.minimumThickness = 360
        self.splitViewController.addSplitViewItem(refsItem)
        self.splitViewController.addSplitViewItem(historyItem)
        self.addChild(self.splitViewController)

        self.mirrorHeader.onOpenUpstream = { [weak self] in
            self?.openUpstream()
        }
        let stack = NSStackView(views: [self.mirrorHeader, self.splitViewController.view])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            self.mirrorHeader.widthAnchor.constraint(equalTo: stack.widthAnchor),
            self.splitViewController.view.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        self.placeholder.pin(to: view)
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
        // Default widths 30 % / 70 %, unless the split view restored saved positions.
        guard self.hasAppliedDefaultDivider == false else {
            return
        }
        self.hasAppliedDefaultDivider = true
        if UserDefaults.standard.object(forKey: "NSSplitView Subview Frames DetailSplit") == nil {
            let splitView = self.splitViewController.splitView
            splitView.setPosition(splitView.bounds.width * 0.3, ofDividerAt: 0)
        }
    }

    private func render() -> Void {
        guard let repository = self.store.selectedRepository else {
            self.mirrorHeader.isHidden = true
            self.placeholder.show(key: "none", title: "Select a repository")
            return
        }
        self.placeholder.hide()
        if let status = self.store.mirrorStatus {
            self.mirrorHeader.update(
                upstream: status.upstream, lastSuccessfulSync: status.lastSuccessfulSync, lastAttemptFailed: status.lastAttemptFailed,
                message: status.message)
            self.mirrorHeader.isHidden = false
        }
        else if let mirror = repository.mirror {
            self.mirrorHeader.update(
                upstream: mirror.upstream, lastSuccessfulSync: mirror.lastSuccessfulSync, lastAttemptFailed: mirror.lastAttemptFailed, message: "")
            self.mirrorHeader.isHidden = false
        }
        else {
            self.mirrorHeader.isHidden = true
        }
    }

    private func openUpstream() -> Void {
        guard let mirror = self.store.selectedRepository?.mirror else {
            return
        }
        NSWorkspace.shared.open(mirror.webURL)
    }
}
