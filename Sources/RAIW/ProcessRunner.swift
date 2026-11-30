import Foundation

struct ProcessOutcome: Sendable {
    var status: Int32
    var stdout: String
    var stderr: String
    var launchError: String?

    var combined: String {
        if let launchError, stdout.isEmpty, stderr.isEmpty {
            return launchError
        }
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + stderr
    }
}

/// Processus annulable. `cancel()` envoie SIGTERM au processus en cours.
final class CancellableProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?

    func track(_ process: Process) {
        lock.lock()
        self.process = process
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let process = self.process
        lock.unlock()
        process?.terminate()
    }
}

enum ProcessRunner {
    static func run(
        executable: String,
        arguments: [String],
        currentDirectory: URL? = nil,
        extraEnvironment: [String: String] = [:],
        job: CancellableProcess? = nil,
        onChunk: (@Sendable (String) -> Void)? = nil
    ) async -> ProcessOutcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = runBlocking(
                    executable: executable,
                    arguments: arguments,
                    currentDirectory: currentDirectory,
                    extraEnvironment: extraEnvironment,
                    job: job,
                    onChunk: onChunk
                )
                continuation.resume(returning: outcome)
            }
        }
    }

    private static func runBlocking(
        executable: String,
        arguments: [String],
        currentDirectory: URL?,
        extraEnvironment: [String: String],
        job: CancellableProcess?,
        onChunk: (@Sendable (String) -> Void)?
    ) -> ProcessOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectory {
            process.currentDirectoryURL = currentDirectory
        }
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in extraEnvironment {
            environment[key] = value
        }
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        let home = environment["HOME"] ?? NSHomeDirectory()
        let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:\(path)"
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        job?.track(process)

        let stdoutBuffer = TextBuffer()
        let stderrBuffer = TextBuffer()
        let group = DispatchGroup()

        func attach(_ pipe: Pipe, buffer: TextBuffer) {
            group.enter()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    group.leave()
                    return
                }
                let chunk = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                buffer.append(chunk)
                onChunk?(chunk)
            }
        }
        attach(stdoutPipe, buffer: stdoutBuffer)
        attach(stderrPipe, buffer: stderrBuffer)

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            group.leave()
            group.leave()
            return ProcessOutcome(status: -1, stdout: "", stderr: "", launchError: error.localizedDescription)
        }

        process.waitUntilExit()
        _ = group.wait(timeout: .now() + 15)
        return ProcessOutcome(
            status: process.terminationStatus,
            stdout: stdoutBuffer.snapshot(),
            stderr: stderrBuffer.snapshot(),
            launchError: nil
        )
    }
}

private final class TextBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    func append(_ chunk: String) {
        lock.lock()
        text += chunk
        lock.unlock()
    }

    func snapshot() -> String {
        lock.lock()
        defer { lock.unlock() }
        return text
    }
}

enum LogText {
    static func normalize(_ chunk: String) -> String {
        var text = chunk.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        guard let regex = try? NSRegularExpression(pattern: "\u{001B}\\[[0-9;?]*[A-Za-z]") else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }
}
