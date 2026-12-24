import Foundation
import SwiftData

@Model
final class CachedSnapshotRecord {
    @Attribute(.unique) var key: String
    var updatedAt: Date
    var payload: Data

    init(key: String, updatedAt: Date, payload: Data) {
        self.key = key
        self.updatedAt = updatedAt
        self.payload = payload
    }
}

@MainActor
final class DiaryCacheStore {
    static let shared = DiaryCacheStore()

    let container: ModelContainer
    private let snapshotKey = "latest_diary_snapshot"

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private init() {
        let schema = Schema([CachedSnapshotRecord.self])
        let diskConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )

        if let diskContainer = try? ModelContainer(for: schema, configurations: [diskConfig]) {
            self.container = diskContainer
        } else {
            let memoryConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                self.container = try ModelContainer(for: schema, configurations: [memoryConfig])
            } catch {
                fatalError("Не удалось инициализировать SwiftData: \(error.localizedDescription)")
            }
        }
    }

    func saveSnapshot(_ snapshot: DiarySnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }

        let context = container.mainContext
        let targetKey = snapshotKey
        var descriptor = FetchDescriptor<CachedSnapshotRecord>(
            predicate: #Predicate { $0.key == targetKey }
        )
        descriptor.fetchLimit = 1

        if let existing = try? context.fetch(descriptor).first {
            existing.payload = data
            existing.updatedAt = snapshot.fetchedAt
        } else {
            let record = CachedSnapshotRecord(
                key: targetKey,
                updatedAt: snapshot.fetchedAt,
                payload: data
            )
            context.insert(record)
        }

        try? context.save()
    }

    func loadSnapshot() -> DiarySnapshot? {
        let context = container.mainContext
        let targetKey = snapshotKey
        var descriptor = FetchDescriptor<CachedSnapshotRecord>(
            predicate: #Predicate { $0.key == targetKey }
        )
        descriptor.fetchLimit = 1

        guard let record = try? context.fetch(descriptor).first else {
            return nil
        }
        return try? decoder.decode(DiarySnapshot.self, from: record.payload)
    }

    func clear() {
        let context = container.mainContext
        let targetKey = snapshotKey
        let descriptor = FetchDescriptor<CachedSnapshotRecord>(
            predicate: #Predicate { $0.key == targetKey }
        )

        if let records = try? context.fetch(descriptor) {
            for record in records {
                context.delete(record)
            }
            try? context.save()
        }
    }
}