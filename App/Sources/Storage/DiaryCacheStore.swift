import CryptoKit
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
    private let cacheDirectoryURL: URL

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
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let cacheDir = appSupport.appendingPathComponent("HolyDiarySecureCache", isDirectory: true)
        self.cacheDirectoryURL = cacheDir

        Self.prepareProtectedDirectory(at: cacheDir)
        let storeURL = cacheDir.appendingPathComponent("diary_cache.store")

        let schema = Schema([CachedSnapshotRecord.self])
        let diskConfig = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )

        if let diskContainer = try? ModelContainer(for: schema, configurations: [diskConfig]) {
            self.container = diskContainer
            Self.hardenFiles(in: cacheDir)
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
        guard let plainData = try? encoder.encode(snapshot),
              let encrypted = encrypt(plainData) else {
            return
        }

        let context = container.mainContext
        let targetKey = snapshotKey
        var descriptor = FetchDescriptor<CachedSnapshotRecord>(
            predicate: #Predicate { $0.key == targetKey }
        )
        descriptor.fetchLimit = 1

        if let existing = try? context.fetch(descriptor).first {
            existing.payload = encrypted
            existing.updatedAt = snapshot.fetchedAt
        } else {
            let record = CachedSnapshotRecord(
                key: targetKey,
                updatedAt: snapshot.fetchedAt,
                payload: encrypted
            )
            context.insert(record)
        }

        try? context.save()
        Self.hardenFiles(in: cacheDirectoryURL)
    }

    func loadSnapshot() -> DiarySnapshot? {
        let context = container.mainContext
        let targetKey = snapshotKey
        var descriptor = FetchDescriptor<CachedSnapshotRecord>(
            predicate: #Predicate { $0.key == targetKey }
        )
        descriptor.fetchLimit = 1

        guard let record = try? context.fetch(descriptor).first,
              let plainData = decrypt(record.payload) else {
            return nil
        }
        return try? decoder.decode(DiarySnapshot.self, from: plainData)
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

    // MARK: - AES-GCM Encryption

    private func encrypt(_ data: Data) -> Data? {
        let key = KeychainManager.shared.getOrCreateSymmetricKey(for: .cacheEncryptionKey)
        return try? AES.GCM.seal(data, using: key).combined
    }

    private func decrypt(_ data: Data) -> Data? {
        let key = KeychainManager.shared.getOrCreateSymmetricKey(for: .cacheEncryptionKey)
        guard let sealedBox = try? AES.GCM.SealedBox(combined: data) else {
            return nil
        }
        return try? AES.GCM.open(sealedBox, using: key)
    }

    // MARK: - File Protection & No iCloud Backup

    private static func prepareProtectedDirectory(at url: URL) {
        try? FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    private static func hardenFiles(in directory: URL) {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return }

        for var fileURL in items {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? fileURL.setResourceValues(values)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        }
    }
}