import Foundation
import os

protocol Command: Sendable {
    func read(_ shop: Shop, _ args: [String]) async throws -> Data
    func post(_ reply: ReplyPreview) async throws -> Data
}

struct CLI: Command {
    static let shared = CLI()
    private let apple = DispatchQueue(label: "StarBar.asc", qos: .utility)
    private let google = DispatchQueue(label: "StarBar.gplay", qos: .utility)

    static func path(_ shop: Shop) -> String? {
        ["/opt/homebrew/bin/", "/usr/local/bin/"].map { $0 + shop.tool }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func read(_ shop: Shop, _ args: [String]) async throws -> Data {
        try await execute(shop, args, posting: false)
    }

    static func readOnly(_ shop: Shop) -> Bool {
        let variable = shop == .apple ? "ASC_READ_ONLY" : "GPLAY_READONLY"
        let policy = ProcessInfo.processInfo.environment[variable] ?? ""
        return !["", "0", "false", "no", "off"].contains(policy.lowercased())
    }

    func post(_ reply: ReplyPreview) async throws -> Data {
        guard !Self.readOnly(reply.item.shop), !reply.arguments.isEmpty else { throw Problem.blocked }
        return try await execute(reply.item.shop, reply.arguments, posting: true)
    }

    private func execute(_ shop: Shop, _ args: [String], posting: Bool) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            // Serial queues cover settings checks, manual imports and scheduled jobs alike.
            (shop == .apple ? apple : google).async {
                continuation.resume(with: Result { try Self.run(shop, args, posting: posting) })
            }
        }
    }

    private static func run(_ shop: Shop, _ args: [String], posting: Bool) throws -> Data {
        guard let path = path(shop) else { throw Problem.missing }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args + ["--output", "json"]
        task.currentDirectoryURL = URL(fileURLWithPath: "/")
        var environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": NSHomeDirectory(), "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory()
        ]
        if !posting {
            environment["GPLAY_READONLY"] = "1"
            environment["ASC_READ_ONLY"] = "1"
        }
        task.environment = environment
        let out = Pipe(), err = Pipe()
        task.standardOutput = out
        task.standardError = err
        task.standardInput = FileHandle.nullDevice
        do { try task.run() } catch { throw Problem.missing }
        let drain = DispatchGroup()
        let diagnostic = OSAllocatedUnfairLock(initialState: Data())
        DispatchQueue.global(qos: .utility).async(group: drain) {
            let bytes = err.fileHandleForReading.readDataToEndOfFile()
            if posting { diagnostic.withLock { $0 = bytes } }
        }
        let deadline = DispatchWorkItem {
            if task.isRunning {
                task.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    if task.isRunning { kill(task.processIdentifier, SIGKILL) }
                }
            }
        }
        let singleReview = !posting && shop == .play && args.starts(with: ["reviews", "view"])
        let limit = singleReview ? 8 : (args.contains("history") ? 180 : 60)
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(limit), execute: deadline)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        deadline.cancel()
        drain.wait()
        guard task.terminationReason == .exit else { throw Problem.timeout }
        if posting && task.terminationStatus != 0 {
            throw postFailure(shop, status: task.terminationStatus, output: data, diagnostic: diagnostic.withLock { $0 })
        }
        switch task.terminationStatus {
        case 0: return data
        case 10, 11: throw Problem.auth
        case 50 where shop == .play: throw Problem.network
        case 30 where args.contains("--bucket"): throw Problem.report
        default: throw Problem.failed
        }
    }

    // Only an explicit refusal can unlock the draft. Never log the CLI's raw output.
    static func postFailure(_ shop: Shop, status: Int32, output: Data, diagnostic: Data) -> Problem {
        if shop == .apple {
            let detail = String(decoding: diagnostic, as: UTF8.self)
            if detail.contains("FORBIDDEN_ERROR") || detail.contains("NOT_AUTHORIZED") ||
                detail.contains("401 Unauthorized") || detail.contains("403 Forbidden") { return .auth }
            if detail.contains("ENTITY_ERROR") || detail.contains("NOT_FOUND_ERROR") || status == 2 { return .rejected }
            return .failed
        }
        switch status {
        case 4: return .blocked
        case 10, 11: return .auth
        case 2, 3, 20, 60: return .rejected
        case 30:
            // gplay also uses 30 when it cannot decode an HTTP success.
            struct Failure: Decodable {
                struct Reason: Decodable { let code: String }
                let error: Reason
            }
            let code = try? JSONDecoder().decode(Failure.self, from: output).error.code
            return code == "INVALID_ARGUMENT" || code == "NOT_FOUND" ? .rejected : .failed
        default: return .failed
        }
    }
}

extension Command {
    // Read-only providers have no implicit fallback to the real CLI.
    func post(_ reply: ReplyPreview) async throws -> Data { throw Problem.blocked }

    func json<T: Decodable>(_ shop: Shop, _ args: [String]) async throws -> T {
        let data = try await read(shop, args)
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw Problem.format }
    }

    func defaultAccount(_ shop: Shop) async throws -> String {
        let result: Status = try await json(shop, ["auth", "status"])
        guard let name = result.name ?? result.credentials?.first(where: \.isDefault)?.name else {
            throw Problem.auth
        }
        return name
    }
}

extension Date {
    static func timestamp(_ value: String) throws -> Date {
        if let date = try? ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) { return date }
        if let date = try? ISO8601FormatStyle().parse(value) { return date }
        throw Problem.format
    }
}

private struct Status: Decodable {
    struct Credential: Decodable { let isDefault: Bool; let name: String }
    let credentials: [Credential]?
    let name: String?
}
