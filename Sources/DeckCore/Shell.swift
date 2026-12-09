import Foundation

struct ProcessResult {
    var status: Int32
    var stdout: String
    var stderr: String
}

@discardableResult
func runProcess(_ exe: String, _ args: [String]) throws -> ProcessResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()
    // Drain before waiting so a full pipe can't deadlock us.
    let o = out.fileHandleForReading.readDataToEndOfFile()
    let e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return ProcessResult(
        status: p.terminationStatus,
        stdout: String(decoding: o, as: UTF8.self),
        stderr: String(decoding: e, as: UTF8.self)
    )
}

/// The PATH your terminal sees. An app opened from Finder only gets the bare system PATH, so ask
/// a login shell. nil means we couldn't find out, which is not the same as "it's missing".
public func loginShellPATH(shell: String = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh",
                           timeout: TimeInterval = 8) -> String? {
    let fm = FileManager.default
    // A file, not a pipe: something started by a shell rc file can hold a pipe open forever.
    let out = fm.temporaryDirectory.appendingPathComponent("deck-path-" + UUID().uuidString)
    guard fm.createFile(atPath: out.path, contents: nil), let handle = try? FileHandle(forWritingTo: out) else { return nil }
    defer { try? handle.close(); try? fm.removeItem(at: out) }

    let p = Process()
    p.executableURL = URL(fileURLWithPath: shell)
    p.arguments = ["-l", "-i", "-c", "echo __DECK_PATH__; /usr/bin/printenv PATH"]
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = handle
    p.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in done.signal() }
    guard (try? p.run()) != nil else { return nil }
    guard done.wait(timeout: .now() + timeout) == .success else {
        kill(p.processIdentifier, SIGKILL)
        return nil
    }
    let lines = ((try? String(contentsOf: out, encoding: .utf8)) ?? "").components(separatedBy: "\n")
    guard let i = lines.lastIndex(of: "__DECK_PATH__"), i + 1 < lines.count, !lines[i + 1].isEmpty else { return nil }
    return lines[i + 1]
}
