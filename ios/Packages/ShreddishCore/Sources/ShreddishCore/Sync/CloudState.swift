import CryptoKit
import Foundation

/// Un document synchronisé : valeurs JSON par champ (« day:20261230 », « tick:riz|g »…). Deux appareils qui changent des
/// champs différents gardent les deux changements.
public typealias CloudFields = [String: Data]

/// Ce qu'un document reçu change sur l'appareil.
public enum CloudChange: Equatable, Sendable {
    /// `fields` : contenu voulu ; `changed` : champs à écrire, les autres sont déjà bons ou modifiés ici.
    case update(fields: CloudFields, changed: Set<String>)
    case delete
}

/// Mémoire de la synchronisation (spec 039), hors de la base : pour chaque document, dernier contenu d'iCloud et
/// empreinte du contenu de l'appareil au même moment. Un champ part seulement si l'appareil l'a changé depuis : les
/// différences voulues (repas déjà mangé gardé, article absent ici) ne repartent jamais en boucle.
public struct CloudState: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        var remote: CloudFields
        /// Empreintes des champs de l'appareil.
        var local: [String: Data]
        /// Champs système du document iCloud (version), illisibles ici.
        public var system: Data?
        /// Écrit par une version plus récente de l'app : ni lu ni remplacé.
        var isLocked = false
    }

    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    public var names: Set<String> { Set(entries.keys) }

    static func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data).prefix(16)) }

    // MARK: Réception

    /// Documents reçus (`nil` : supprimé) face au contenu actuel de l'appareil. Premier échange d'un document : iCloud
    /// l'emporte ; ensuite, un champ modifié ici et pas encore envoyé est gardé.
    public func changes(from received: [String: CloudFields?], now: [String: CloudFields]) -> [String: CloudChange] {
        received.compactMapValues { remote -> CloudChange? in
            guard let remote else { return .delete }
            return .update(fields: remote, changed: [])
        }.reduce(into: [:]) { result, item in
            guard case .update(let remote, _) = item.value else { return result[item.key] = .delete }
            let current = now[item.key] ?? [:], entry = entries[item.key]
            var fields = current, changed: Set<String> = []
            for key in Set(remote.keys).union(entry?.remote.keys ?? [:].keys) {
                if let entry, isEdited(key, entry: entry, now: current) || remote[key] == entry.remote[key] { continue }
                guard current[key] != remote[key] else { continue }
                fields[key] = remote[key]
                changed.insert(key)
            }
            result[item.key] = .update(fields: fields, changed: changed)
        }
    }

    /// Réception écrite sur l'appareil : `before` et `after`, contenus avant et après l'écriture.
    public mutating func settle(
        _ received: [String: CloudFields?], system: [String: Data], before: [String: CloudFields], after: [String: CloudFields]
    ) {
        for (name, remote) in received {
            guard let remote else {
                entries[name] = nil
                continue
            }
            let current = before[name] ?? [:], result = after[name] ?? [:]
            var local: [String: Data] = [:]
            for key in Set(remote.keys).union(result.keys).union(entries[name]?.local.keys ?? [:].keys) {
                if let entry = entries[name], isEdited(key, entry: entry, now: current) {
                    local[key] = entry.local[key]
                } else if entries[name] != nil || remote[key] != nil {
                    local[key] = result[key].map(Self.digest)
                }
            }
            entries[name] = Entry(remote: remote, local: local, system: system[name] ?? entries[name]?.system)
        }
    }

    /// Document d'une version plus récente de l'app.
    public mutating func lock(_ name: String, system: Data?) {
        var entry = entries[name] ?? Entry(remote: [:], local: [:])
        entry.system = system
        entry.isLocked = true
        entries[name] = entry
    }

    private func isEdited(_ key: String, entry: Entry, now: CloudFields) -> Bool {
        now[key].map(Self.digest) != entry.local[key]
    }

    // MARK: Envoi

    /// Documents à enregistrer dans iCloud et à y supprimer, d'après le contenu actuel de l'appareil.
    public func pending(now: [String: CloudFields]) -> (saves: [String: CloudFields], deletes: Set<String>) {
        var saves: [String: CloudFields] = [:]
        for (name, current) in now {
            guard let entry = entries[name] else {
                saves[name] = current
                continue
            }
            guard !entry.isLocked else { continue }
            var fields = entry.remote
            for key in Set(current.keys).union(entry.local.keys) where isEdited(key, entry: entry, now: current) {
                fields[key] = current[key]
            }
            if fields != entry.remote { saves[name] = fields }
        }
        // Jamais présent sur l'appareil (`local` vide) : rien à supprimer.
        let deletes = entries.filter { now[$0.key] == nil && !$0.value.local.isEmpty && !$0.value.isLocked }.keys
        return (saves, Set(deletes))
    }

    /// Document accepté par iCloud : `fields` envoyés, `now` contenu de l'appareil au moment de l'envoi.
    public mutating func didSave(_ name: String, fields: CloudFields, now: CloudFields, system: Data?) {
        entries[name] = Entry(remote: fields, local: now.mapValues(Self.digest), system: system)
    }

    public mutating func didDelete(_ name: String) { entries[name] = nil }

    /// Document disparu d'iCloud sans suppression reçue : renvoyé comme neuf s'il existe encore ici.
    public mutating func forget(_ name: String) { entries[name] = nil }
}

/// Contenu d'un document tel qu'enregistré dans iCloud : JSON compressé.
public enum CloudPayload {
    /// Format des documents ; une version supérieure n'est pas lue.
    public static let version = 1

    public static func encode(_ fields: CloudFields) throws -> Data {
        try (JSONEncoder().encode(fields) as NSData).compressed(using: .zlib) as Data
    }

    public static func decode(_ data: Data) throws -> CloudFields {
        try JSONDecoder().decode(CloudFields.self, from: (data as NSData).decompressed(using: .zlib) as Data)
    }
}
