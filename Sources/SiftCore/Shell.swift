import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let stdout: String
    public let stderr: String
}

public enum ShellError: Error, Sendable {
    case notExecutable(String)
    case timedOut(String)
}

/// Runs programs directly by absolute path. No shell sits in between, so shell builtins and
/// aliases can't stand in for the real tool (zsh's own `log` silently replaces `/usr/bin/log`).
public enum Shell {
    public static func run(
        _ executable: String,
        _ arguments: [String] = [],
        environment: [String: String]? = nil,
        timeout: TimeInterval = 120
    ) async throws -> CommandResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ShellError.notExecutable(executable)
        }
        return try await withCheckedThrowingContinuation { continuation in
            let job = Job(executable: executable, arguments: arguments, environment: environment)
            DispatchQueue.global(qos: .utility).async {
                do {
                    continuation.resume(returning: try job.run(timeout: timeout))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// The first candidate that exists, e.g. Homebrew lives in different places on Intel and Apple silicon.
    public static func firstExecutable(_ candidates: [String]) -> String? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Quotes a path for display in a copyable command.
    public static func quote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Holds one process run. Only touched from the queue that runs it and its pipe readers.
private final class Job: @unchecked Sendable {
    private let process = Process()
    private let out = Pipe()
    private let err = Pipe()
    private var errData = Data()
    private let lock = NSLock()
    private var didTimeOut = false

    init(executable: String, arguments: [String], environment: [String: String]?) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
    }

    func run(timeout: TimeInterval) throws -> CommandResult {
        try process.run()

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [self] in
            guard process.isRunning else { return }
            lock.withLock { didTimeOut = true }
            process.terminate()
        }

        // Drain stderr on its own thread so neither pipe can fill up and stall the process.
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { [self] in
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        if lock.withLock({ didTimeOut }) {
            throw ShellError.timedOut(process.executableURL?.path ?? "")
        }
        return CommandResult(
            status: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }
}
