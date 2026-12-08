import Foundation
import HealthKit

enum StressLocalFiles {
    private static let mutationLock = NSLock()

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhysiologicalStress", isDirectory: true)
    }

    static func save<T: Encodable>(_ value: T, at url: URL) throws {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        try Task.checkCancellation()
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.complete])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(value).write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func remove(_ url: URL) throws {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        try Task.checkCancellation()
        do { try FileManager.default.removeItem(at: url) }
        catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile { }
    }

    static func load<T: Decodable>(_ type: T.Type, at url: URL) throws -> T? {
        do { return try PropertyListDecoder().decode(type, from: Data(contentsOf: url)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }
}

/// Each type commits its sample changes and cursor in the same protected file.
struct StressSampleJournal {
    struct Row: Codable {
        let end: Date
        let observation: StressObservation
    }
    private struct Checkpoint: Codable {
        let start: Date
        var anchor: Data?
        var rows: [String: Row] = [:]
    }

    let store: HKHealthStore

    func read(_ type: HKSampleType, since cutoff: Date,
              transform: (HKSample) async throws -> StressObservation?) async throws -> [StressObservation] {
        let url = StressLocalFiles.directory.appendingPathComponent(type.identifier + ".plist")
        var checkpoint: Checkpoint
        do { checkpoint = try StressLocalFiles.load(Checkpoint.self, at: url) ?? Checkpoint(start: cutoff) }
        catch is DecodingError { checkpoint = Checkpoint(start: cutoff) }
        // Keep a stable predicate with its anchor. Rebase occasionally to bound the archive.
        if cutoff.timeIntervalSince(checkpoint.start) > 7 * 86_400 || cutoff < checkpoint.start {
            checkpoint = Checkpoint(start: cutoff)
        }
        let predicate = HKQuery.predicateForSamples(withStart: checkpoint.start, end: nil)
        // A read denial is indistinguishable from no visible samples. Never serve
        // an older cache when HealthKit currently exposes no samples of this type.
        let visible: Bool = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: nil) { _, samples, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: !(samples ?? []).isEmpty) }
            }
            store.execute(query)
        }
        guard visible else {
            try Task.checkCancellation()
            try StressLocalFiles.remove(url)
            return []
        }
        var anchor: HKQueryAnchor?
        if let encoded = checkpoint.anchor {
            anchor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: encoded)
            if anchor == nil { checkpoint.rows.removeAll() }
        }
        var changed = anchor == nil
        let limit = 2048
        while true {
            try Task.checkCancellation()
            let batch: ([HKSample], [HKDeletedObject], HKQueryAnchor) = try await withCheckedThrowingContinuation { continuation in
                let query = HKAnchoredObjectQuery(type: type, predicate: predicate, anchor: anchor, limit: limit) {
                    _, additions, deletions, next, error in
                    if let error { continuation.resume(throwing: error) }
                    else if let next { continuation.resume(returning: (additions ?? [], deletions ?? [], next)) }
                    else { continuation.resume(throwing: HealthKitServiceError.invalidType) }
                }
                store.execute(query)
            }
            for sample in batch.0 where sample.endDate >= cutoff {
                if let value = try await transform(sample) {
                    checkpoint.rows[sample.uuid.uuidString] = Row(end: sample.endDate, observation: value)
                }
            }
            for deletion in batch.1 { checkpoint.rows.removeValue(forKey: deletion.uuid.uuidString) }
            anchor = batch.2
            changed = changed || !batch.0.isEmpty || !batch.1.isEmpty
            if batch.0.count + batch.1.count < limit { break }
        }
        let rows = checkpoint.rows.filter { $0.value.end >= cutoff }
        if changed || rows.count != checkpoint.rows.count {
            checkpoint.rows = rows
            checkpoint.anchor = try anchor.map { try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
            try Task.checkCancellation()
            try StressLocalFiles.save(checkpoint, at: url)
        }
        return rows.values.map(\.observation)
    }
}
