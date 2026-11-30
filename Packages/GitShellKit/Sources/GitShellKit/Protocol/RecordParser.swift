import Foundation

/// Turns command output into model values and failed results into `GitShellError` (spec section 7).
public enum RecordParser {
    private static let newline = UInt8(ascii: "\n")
    private static let tab = UInt8(ascii: "\t")

    // MARK: - Records

    public static func repositories(from data: Data) throws -> [Repository] {
        return try Self.records(in: data, fieldCount: 8, command: "list").map { fields in
            return try Self.repository(from: fields)
        }
    }

    public static func refs(from data: Data) throws -> [Ref] {
        return try Self.records(in: data, fieldCount: 4, command: "refs").compactMap { fields in
            return try Self.ref(from: fields)
        }
    }

    public static func commits(from data: Data) throws -> [Commit] {
        return try Self.records(in: data, fieldCount: 5, command: "log").map { fields in
            return try Self.commit(from: fields)
        }
    }

    public static func mirrorStatus(from data: Data) throws -> MirrorStatus {
        let records = try Self.records(in: data, fieldCount: 4, command: "mirror-status")
        guard let fields = records.first else {
            throw GitShellError.malformedOutput(command: "mirror-status", line: "")
        }
        let line = Self.joined(fields)
        let upstream = try Self.upstreamURL(fields[0], command: "mirror-status", line: line)
        let synced = try Self.optionalDate(fields[1], command: "mirror-status", line: line)
        let failed = try Self.syncFailed(fields[2], command: "mirror-status", line: line)
        return MirrorStatus(upstream: upstream, lastSuccessfulSync: synced, lastAttemptFailed: failed, message: fields[3])
    }

    /// The `protocol` output, trimmed of whitespace.
    public static func protocolVersion(from data: Data) -> String {
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Errors

    /// Maps a finished command to its error, or `nil` when it succeeded.
    public static func error(from result: CommandResult) -> GitShellError? {
        if result.exitStatus == 0 {
            return nil
        }
        let stderr = String(decoding: result.standardError, as: UTF8.self)
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.exitStatus == 255 {
            return .connection(message: trimmed)
        }
        for line in stderr.split(separator: "\n", omittingEmptySubsequences: true) where line.hasPrefix("error\t") == true {
            let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            var code = ""
            if fields.count > 1 {
                code = String(fields[1])
            }
            var message = ""
            if fields.count > 2 {
                message = String(fields[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return .server(code: ServerErrorCode(rawValue: code) ?? .unknown, message: message)
        }
        return .unexpected(exitStatus: result.exitStatus, stderr: trimmed)
    }

    // MARK: - Line splitting

    /// Splits stdout into records of exactly `fieldCount` fields. The last field keeps any TABs.
    static func records(in data: Data, fieldCount: Int, command: String) throws -> [[String]] {
        var records: [[String]] = []
        for line in data.split(separator: Self.newline, omittingEmptySubsequences: true) {
            let fields = line.split(separator: Self.tab, maxSplits: fieldCount - 1, omittingEmptySubsequences: false)
            guard fields.count == fieldCount else {
                throw GitShellError.malformedOutput(command: command, line: String(decoding: line, as: UTF8.self))
            }
            records.append(fields.map { String(decoding: $0, as: UTF8.self) })
        }
        return records
    }

    // MARK: - Record builders

    private static func repository(from fields: [String]) throws -> Repository {
        let line = Self.joined(fields)
        let lastChange = try Self.optionalDate(fields[2], command: "list", line: line)
        guard let size = Int(fields[3]) else {
            throw GitShellError.malformedOutput(command: "list", line: line)
        }
        var mirror: MirrorInfo?
        if fields[4].isEmpty == false {
            let upstream = try Self.upstreamURL(fields[4], command: "list", line: line)
            let synced = try Self.optionalDate(fields[5], command: "list", line: line)
            let failed = try Self.syncFailed(fields[6], command: "list", line: line)
            mirror = MirrorInfo(upstream: upstream, lastSuccessfulSync: synced, lastAttemptFailed: failed)
        }
        else if fields[6].isEmpty == false {
            throw GitShellError.malformedOutput(command: "list", line: line)
        }
        return Repository(
            name: fields[0], defaultBranch: Self.nonEmpty(fields[1]), lastChange: lastChange, sizeKiB: size, mirror: mirror, description: fields[7]
        )
    }

    /// Returns `nil` for refs that are neither branches nor tags.
    private static func ref(from fields: [String]) throws -> Ref? {
        let fullName = fields[0]
        let kind: Ref.Kind
        let prefix: String
        if fullName.hasPrefix("refs/heads/") == true {
            kind = .branch
            prefix = "refs/heads/"
        }
        else if fullName.hasPrefix("refs/tags/") == true {
            kind = .tag
            prefix = "refs/tags/"
        }
        else {
            return nil
        }
        let date = try Self.optionalDate(fields[2], command: "refs", line: Self.joined(fields))
        return Ref(
            kind: kind, fullName: fullName, name: String(fullName.dropFirst(prefix.count)), commit: fields[1], date: date, subject: fields[3])
    }

    private static func commit(from fields: [String]) throws -> Commit {
        let line = Self.joined(fields)
        guard let date = try Self.optionalDate(fields[2], command: "log", line: line) else {
            throw GitShellError.malformedOutput(command: "log", line: line)
        }
        var parents: [String] = []
        if fields[1].isEmpty == false {
            parents = fields[1].split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        }
        return Commit(hash: fields[0], parents: parents, date: date, author: fields[3], subject: fields[4])
    }

    // MARK: - Field helpers

    private static func optionalDate(_ field: String, command: String, line: String) throws -> Date? {
        if field.isEmpty == true {
            return nil
        }
        guard let seconds = Int(field) else {
            throw GitShellError.malformedOutput(command: command, line: line)
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    private static func upstreamURL(_ field: String, command: String, line: String) throws -> URL {
        guard let url = URL(string: field) else {
            throw GitShellError.malformedOutput(command: command, line: line)
        }
        return url
    }

    private static func syncFailed(_ field: String, command: String, line: String) throws -> Bool {
        if field == "ok" {
            return false
        }
        if field == "error" {
            return true
        }
        throw GitShellError.malformedOutput(command: command, line: line)
    }

    private static func nonEmpty(_ field: String) -> String? {
        if field.isEmpty == true {
            return nil
        }
        return field
    }

    private static func joined(_ fields: [String]) -> String {
        return fields.joined(separator: "\t")
    }
}
