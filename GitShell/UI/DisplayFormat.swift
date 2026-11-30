import AppKit

/// Shared formatting for dates, sizes and hashes (spec section 4).
@MainActor
enum DisplayFormat {
    static let shortHashLength = 7
    static let monospacedFont = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .medium
        return formatter
    }()

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// "3 days ago"; an em dash for a missing date.
    static func relative(_ date: Date?) -> String {
        guard let date else {
            return "—"
        }
        return Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    /// The full date for tooltips; empty for a missing date.
    static func full(_ date: Date?) -> String {
        guard let date else {
            return ""
        }
        return Self.fullFormatter.string(from: date)
    }

    static func size(kiB: Int) -> String {
        return Self.sizeFormatter.string(fromByteCount: Int64(kiB) * 1_024)
    }

    static func shortHash(_ hash: String) -> String {
        return String(hash.prefix(Self.shortHashLength))
    }

    /// `github.com/<owner>/<repo>` for an upstream URL.
    static func upstreamName(_ url: URL) -> String {
        let web = url.absoluteString.replacingOccurrences(of: "https://", with: "")
        if web.hasSuffix(".git") == true {
            return String(web.dropLast(4))
        }
        return web
    }

    static func copyToPasteboard(_ string: String) -> Void {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}
