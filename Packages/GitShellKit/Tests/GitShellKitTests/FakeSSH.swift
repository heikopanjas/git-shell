import Foundation
import Testing

/// Builds a per-test wrapper around `Fixtures/fake-ssh` that exports the given environment.
/// The transport inherits the test process's environment unchanged, so the wrapper is how each test steers the fake.
enum FakeSSH {
    static func make(environment: [String: String] = [:]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("fake-ssh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let fake = directory.appendingPathComponent("fake-ssh")
        try FileManager.default.copyItem(at: try Fixture.url("fake-ssh"), to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)

        var script = "#!/bin/sh\n"
        for (key, value) in environment.sorted(by: { $0.key < $1.key }) {
            script += "export \(key)='\(value)'\n"
        }
        script += "exec '\(fake.path)' \"$@\"\n"
        let wrapper = directory.appendingPathComponent("ssh")
        try Data(script.utf8).write(to: wrapper)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wrapper.path)
        return wrapper
    }
}
