import Foundation
import GitShellKit

/// Persistence of the four server settings (spec section 9).
extension ServerSettings {
    static let hostKey = "server.host"
    static let userKey = "server.user"
    static let portKey = "server.port"
    static let repositoryPathKey = "server.repositoryPath"

    /// Reads the saved settings; missing or invalid values fall back to the defaults.
    static func load(from defaults: UserDefaults) -> ServerSettings {
        let standard = ServerSettings.standard
        var port = defaults.integer(forKey: Self.portKey)
        if port == 0 {
            port = standard.port
        }
        let settings = ServerSettings(
            host: defaults.string(forKey: Self.hostKey) ?? standard.host,
            user: defaults.string(forKey: Self.userKey) ?? standard.user,
            port: port,
            repositoryPath: defaults.string(forKey: Self.repositoryPathKey) ?? standard.repositoryPath
        )
        if settings.isValid == false {
            return standard
        }
        return settings
    }

    func save(to defaults: UserDefaults) -> Void {
        defaults.set(self.host, forKey: Self.hostKey)
        defaults.set(self.user, forKey: Self.userKey)
        defaults.set(self.port, forKey: Self.portKey)
        defaults.set(self.repositoryPath, forKey: Self.repositoryPathKey)
    }
}
