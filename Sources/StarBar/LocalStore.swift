import SwiftData
import Foundation

// One independently committed snapshot per storefront listing, plus the configuration.
@Model final class Snapshot {
    @Attribute(.unique) var key: String
    var payload: Data

    init(_ key: String, _ payload: Data) {
        self.key = key
        self.payload = payload
    }
}

@MainActor final class LocalStore {
    private let context: ModelContext
    private var rows: [String: Snapshot]
    private static let settings = "settings"

    init(url: URL? = nil) throws {
        let config = url.map { ModelConfiguration(url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Snapshot.self, configurations: config)
        context = ModelContext(container)
        context.autosaveEnabled = false
        rows = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Snapshot>()).map { ($0.key, $0) })
    }

    static func disk() throws -> LocalStore {
        let directory = URL.applicationSupportDirectory.appending(path: "StarBar", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try LocalStore(url: directory.appending(path: "Monitor.store"))
    }

    func load() throws -> (Configuration, [String: Feed]) {
        let decoder = JSONDecoder()
        let config = try rows[Self.settings].map { try decoder.decode(Configuration.self, from: $0.payload) }
        var feeds = [String: Feed]()
        for (key, value) in rows where key != Self.settings {
            feeds[key] = try decoder.decode(Feed.self, from: value.payload)
        }
        return (config ?? Configuration(), feeds)
    }

    func save(_ changes: [String: Feed], configuration: Configuration? = nil) throws {
        let encoder = JSONEncoder()
        var updates = try changes.mapValues { try encoder.encode($0) }
        if let configuration { updates[Self.settings] = try encoder.encode(configuration) }
        var next = rows
        if configuration != nil {
            for (key, row) in rows where updates[key] == nil {
                context.delete(row)
                next.removeValue(forKey: key)
            }
        }
        for (key, data) in updates {
            if let row = rows[key] {
                row.payload = data
            } else {
                let row = Snapshot(key, data)
                context.insert(row)
                next[key] = row
            }
        }
        do {
            try context.save()
            rows = next
        } catch {
            context.rollback()
            throw error
        }
    }
}
