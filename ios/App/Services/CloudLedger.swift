import CloudKit
import Foundation
import ShreddishCore

/// Documents de l'appareil face aux enregistrements iCloud (spec 039), sans réseau : reçus, à envoyer, acceptés.
@MainActor
final class CloudLedger {
    /// Fichier à part de la base, valable pour elle seule : base réinitialisée ou remplacée, la mémoire repart de zéro. Sinon, tout
    /// ce qui manque passerait pour des suppressions, chez les autres appareils aussi.
    struct Memory: Codable {
        var format = CloudPayload.version
        var store = ""
        var documents = CloudState()
        var engine: CKSyncEngine.State.Serialization?
        /// iCloud lu en entier une première fois : rien ne part avant.
        var isReady = false
        /// Zone déjà vue : sa disparition vient d'un effacement, pas d'un premier lancement.
        var hasZone = false
    }

    enum Failure: Error { case noProfile }

    nonisolated static let zoneID = CKRecordZone.ID(zoneName: "Shreddish")
    nonisolated static let recordType = "Document"
    static let payloadKey = "payload", formatKey = "format"

    var memory: Memory { didSet { save() } }
    private let file: URL?
    /// Empreinte de la base.
    private let store: String
    /// `nil` sans profil : rien à lire ni à écrire.
    private let mirror: () -> CloudMirror?
    /// Contenu de l'appareil au moment de l'envoi, par document.
    private var sent: [String: CloudFields] = [:]

    init(file: URL?, store: String, mirror: @escaping () -> CloudMirror?) {
        self.file = file
        self.store = store
        self.mirror = mirror
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
        // Format plus récent que celui de la mémoire : tout relire, documents jusque-là illisibles compris.
        memory = saved.flatMap { $0.format == CloudPayload.version && $0.store == store ? $0 : nil } ?? Memory(store: store)
    }

    /// Fichier de la base : numéro et date de création, différents dès qu'elle est recréée ou remplacée par une copie.
    static func fingerprint(of url: URL) -> String {
        let values = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        let number = values?[.systemFileNumber] as? Int ?? 0, created = (values?[.creationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(number)-\(created)"
    }

    static var defaultFile: URL { URL.applicationSupportDirectory.appending(path: "cloud-sync.json") }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(memory).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Tout oublier : autre compte iCloud, données effacées.
    func reset() {
        sent = [:]
        memory = Memory(store: store)
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: Réception

    /// Écrit sur l'appareil les enregistrements reçus et les suppressions ; une erreur laisse la mémoire inchangée.
    func receive(_ records: [CKRecord], deleted: [CKRecord.ID] = []) throws {
        guard let mirror = mirror() else { throw Failure.noProfile }
        var documents = memory.documents
        var received: [String: CloudFields?] = [:], system: [String: Data] = [:]
        for record in records where record.recordID.zoneID.zoneName == Self.zoneID.zoneName {
            let name = record.recordID.recordName
            system[name] = Self.system(of: record)
            if let fields = Self.fields(of: record) {
                received[name] = .some(fields)
            } else {
                documents.lock(name, system: system[name])
            }
        }
        for id in deleted { received[id.recordName] = .some(nil) }
        let before = try mirror.snapshot(known: documents.names)
        try mirror.apply(documents.changes(from: received, now: before))
        let after = try mirror.snapshot(known: documents.names.union(received.keys))
        documents.settle(received, system: system, before: before, after: after)
        memory.documents = documents
    }

    // MARK: Envoi

    func pending() throws -> [CKSyncEngine.PendingRecordZoneChange] {
        guard let mirror = mirror() else { throw Failure.noProfile }
        let (saves, deletes) = memory.documents.pending(now: try mirror.snapshot(known: memory.documents.names))
        return saves.keys.sorted().map { .saveRecord(Self.recordID($0)) } + deletes.sorted().map { .deleteRecord(Self.recordID($0)) }
    }

    /// Enregistrements à envoyer, au contenu du moment ; absent : plus rien à envoyer pour ce document.
    func records(for ids: [CKRecord.ID]) -> [CKRecord.ID: CKRecord] {
        guard let now = try? mirror()?.snapshot(known: memory.documents.names) else { return [:] }
        let saves = memory.documents.pending(now: now).saves
        var result: [CKRecord.ID: CKRecord] = [:]
        for id in ids {
            guard let fields = saves[id.recordName], let payload = try? CloudPayload.encode(fields) else { continue }
            let record = memory.documents.entries[id.recordName]?.system.flatMap(Self.record(system:))
                ?? CKRecord(recordType: Self.recordType, recordID: id)
            record.encryptedValues[Self.payloadKey] = payload
            record[Self.formatKey] = CloudPayload.version
            result[id] = record
            sent[id.recordName] = now[id.recordName]
        }
        return result
    }

    func didSave(_ records: [CKRecord]) {
        var documents = memory.documents
        for record in records {
            let name = record.recordID.recordName
            guard let fields = Self.fields(of: record), let now = sent.removeValue(forKey: name) else { continue }
            documents.didSave(name, fields: fields, now: now, system: Self.system(of: record))
        }
        memory.documents = documents
    }

    func didDelete(_ ids: [CKRecord.ID]) {
        var documents = memory.documents
        for id in ids { documents.didDelete(id.recordName) }
        memory.documents = documents
    }

    func forget(_ id: CKRecord.ID) { memory.documents.forget(id.recordName) }

    // MARK: Enregistrements

    static func recordID(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zoneID) }

    /// `nil` : écrit par une version plus récente, ou illisible.
    private static func fields(of record: CKRecord) -> CloudFields? {
        guard let format = record[formatKey] as? Int, format <= CloudPayload.version,
              let payload = record.encryptedValues[payloadKey] as? Data else { return nil }
        return try? CloudPayload.decode(payload)
    }

    private static func system(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func record(system: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: system) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }
}
