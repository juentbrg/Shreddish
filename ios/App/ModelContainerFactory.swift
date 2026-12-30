import Foundation
import ShreddishCore
import SwiftData

enum ModelContainerFactory {
    /// Store local sans CloudKit ; en mémoire pour previews et UI tests. Échec : écran de reprise (spec 032 S-13).
    static func make(inMemory: Bool) throws -> ModelContainer {
        try ShreddishStore.makeContainer(inMemory: inMemory)
    }

    /// Emplacement du store sur disque, propre à l'app (celui de `ShreddishStore.makeContainer`).
    static var storeURL: URL {
        ModelConfiguration(isStoredInMemoryOnly: false, groupContainer: .none, cloudKitDatabase: .none).url
    }

    /// Fichiers du store présents : base, journal SQLite (-wal, -shm), données externes (photos de progrès).
    static func storeFiles() -> [URL] {
        let url = storeURL
        let folder = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let candidates = [
            url,
            folder.appending(path: name + "-wal"),
            folder.appending(path: name + "-shm"),
            folder.appending(path: "." + url.deletingPathExtension().lastPathComponent + "_SUPPORT"),
        ]
        return candidates.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }

    /// Supprime le store et ses fichiers associés (réinitialisation confirmée par l'utilisateur).
    static func deleteStore() throws {
        for file in storeFiles() {
            try FileManager.default.removeItem(at: file)
        }
    }
}
