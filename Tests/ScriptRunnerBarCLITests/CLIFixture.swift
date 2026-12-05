import Foundation
import XCTest

/// A scripts folder and a settings domain of its own, so tests never touch your real ones, and the real `srb` binary.
final class CLIFixture {
    struct Output {
        let code: Int32
        let out: String
        let err: String
    }

    let directory: URL
    let dataDirectory: URL
    let suite = "srb.tests.\(UUID().uuidString)"

    init() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        dataDirectory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-data-\(UUID().uuidString)")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: dataDirectory)
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(suite).plist")
    }

    static var binary: URL {
        Bundle(for: CLIFixture.self).bundleURL.deletingLastPathComponent().appendingPathComponent("srb")
    }

    @discardableResult
    func script(_ filename: String, _ body: String, executable: Bool = true) throws -> URL {
        let url = directory.appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: url.path)
        return url
    }

    func path(_ name: String) -> String { directory.appendingPathComponent(name).path }

    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: path(name)) }

    func run(_ arguments: [String], stdin: String? = nil, environment: [String: String] = [:]) throws -> Output {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["SRB_SCRIPTS_DIR"] = directory.path
        env["SRB_DEFAULTS_SUITE"] = suite
        env["SRB_DATA_DIR"] = dataDirectory.path
        env["NO_COLOR"] = "1"
        process.environment = env.merging(environment) { _, new in new }

        let out = Pipe(), err = Pipe(), input = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = stdin == nil ? FileHandle.nullDevice : input
        try process.run()
        if let stdin {
            input.fileHandleForWriting.write(Data(stdin.utf8))
            try input.fileHandleForWriting.close()
        }
        let outData = ReadBox(), errData = ReadBox()
        let group = DispatchGroup()
        for (pipe, box) in [(out, outData), (err, errData)] {
            group.enter()
            DispatchQueue.global().async {
                box.data = pipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
        }
        process.waitUntilExit()
        group.wait()
        return Output(code: process.terminationStatus, out: String(decoding: outData.data, as: UTF8.self), err: String(decoding: errData.data, as: UTF8.self))
    }

    private final class ReadBox: @unchecked Sendable {
        var data = Data()
    }
}
