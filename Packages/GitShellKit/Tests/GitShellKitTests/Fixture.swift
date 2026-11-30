import Foundation
import Testing

/// Loads files from `Fixtures/`.
enum Fixture {
    static func url(_ name: String) throws -> URL {
        return try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    static func data(_ name: String) throws -> Data {
        return try Data(contentsOf: try Self.url(name))
    }
}
