import CloudKit
import Foundation
import ShreddishCore
import SwiftData
import UIKit

/// Synchronisation iCloud en option (spec 039) : menus, courses, stock, recettes et réglages de cuisine dans la base privée de
/// l'utilisateur, jamais de donnée de santé (`CloudMirror`). Coupée par défaut ; une panne ne bloque jamais l'app.
@MainActor
@Observable
final class CloudSync {
    enum Status: Equatable {
        case idle, syncing, synced(Date), offline, noAccount, full, failed
        /// Arrêtée par un effacement des données iCloud, ici ou sur un autre appareil.
        case erased
        case erasesLater
        case accountChanged
    }

    static let enabledKey = "cloudSync"
    /// Compte iCloud dont les données restent à effacer (hors réseau au moment de la demande).
    static let eraseKey = "cloudErase"
    nonisolated static let containerID = "iCloud.app.shreddish"

    /// Simulateur sans compte et tests d'interface : page visible, synchronisation impossible.
    let isAvailable: Bool
    private(set) var isEnabled: Bool
    private(set) var status = Status.idle

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var ledger: CloudLedger?
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false

    init(isAvailable: Bool, defaults: UserDefaults = .standard) {
        self.isAvailable = isAvailable
        self.defaults = defaults
        isEnabled = isAvailable && defaults.bool(forKey: Self.enabledKey)
    }

    /// iPhone et iPad ; simulateur seulement sur demande (`-cloud`), avec un compte iCloud et une app signée.
    static var isSupported: Bool {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("-cloud")
        #else
        true
        #endif
    }

    func attach(model: AppModel, container: ModelContainer) {
        self.model = model
        let clock = model.clock
        let store = container.configurations.first.map { CloudLedger.fingerprint(of: $0.url) } ?? ""
        ledger = CloudLedger(file: isAvailable ? CloudLedger.defaultFile : nil, store: store) {
            let profile = (try? container.mainContext.fetch(FetchDescriptor<Profile>()))?.first { $0.disclaimerAcceptedAt != nil }
            return profile?.targets(clock: clock).map { CloudMirror(context: container.mainContext, today: clock.today, targets: $0) }
        }
        Task { await finishErasing() }
    }

    /// Copie iCloud connue : effaçable même synchronisation coupée.
    var hasCopy: Bool { isEnabled || ledger?.memory.hasZone == true }

    // MARK: Réglage

    func enable() async {
        guard isAvailable else { return }
        // Nouvel accord : l'effacement demandé avant est fait d'abord, jamais après le nouvel envoi.
        await finishErasing()
        guard defaults.string(forKey: Self.eraseKey) == nil else { return status = .erasesLater }
        setEnabled(true)
        await sync()
    }

    /// Coupée ici : iCloud et les autres appareils ne changent pas. Mémoire gardée, pour reprendre sans rien ressusciter.
    func disable() {
        setEnabled(false)
        stop(.idle)
    }

    /// Efface la copie iCloud ; les autres appareils gardent leurs données et arrêtent leur synchronisation.
    func erase() async {
        guard isAvailable else { return }
        let hadData = hasCopy
        setEnabled(false)
        stop(.idle)
        ledger?.reset()
        guard hadData else { return }
        // Compte noté avant la suite : jamais effacer celui de quelqu'un d'autre plus tard.
        defaults.set(defaults.string(forKey: Self.accountKey) ?? "", forKey: Self.eraseKey)
        await finishErasing()
        status = defaults.string(forKey: Self.eraseKey) == nil ? .erased : .erasesLater
    }

    private static let accountKey = "cloudAccount"

    private func finishErasing() async {
        guard isAvailable, let account = defaults.string(forKey: Self.eraseKey) else { return }
        let container = CKContainer(identifier: Self.containerID)
        do {
            guard try await container.userRecordID().recordName == account else {
                return defaults.removeObject(forKey: Self.eraseKey)
            }
            _ = try await container.privateCloudDatabase.deleteRecordZone(withID: CloudLedger.zoneID)
            defaults.removeObject(forKey: Self.eraseKey)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            defaults.removeObject(forKey: Self.eraseKey)
        } catch {
            // Hors réseau : repris au prochain lancement.
        }
    }

    private func setEnabled(_ on: Bool) {
        isEnabled = on
        defaults.set(on, forKey: Self.enabledKey)
    }

    private func stop(_ status: Status) {
        observer?.cancel()
        debounce?.cancel()
        observer = nil
        let old = engine
        engine = nil
        Task { await old?.cancelOperations() }
        self.status = status
    }

    // MARK: Échanges

    /// Lecture puis envoi : à l'ouverture de l'app et à l'activation.
    func sync() async {
        guard isEnabled, !isRunning, let ledger, defaults.string(forKey: Self.eraseKey) == nil else { return }
        isRunning = true
        defer { isRunning = false }
        guard let engine = await start() else { return }
        status = .syncing
        do {
            try await engine.fetchChanges()
            guard engine === self.engine else { return }
            if !ledger.memory.isReady {
                ledger.memory.isReady = true
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudLedger.zoneID))])
            }
            enqueue()
            try await engine.sendChanges()
            if engine === self.engine, status == .syncing { status = .synced(.now) }
        } catch {
            if engine === self.engine { status = Self.status(for: error) }
        }
    }

    /// Changements de l'appareil remis à CKSyncEngine, qui les envoie dès que possible (app en arrière-plan comprise).
    func enqueue() {
        guard isEnabled, let engine, let ledger, ledger.memory.isReady, let changes = try? ledger.pending() else { return }
        let stale = Set(engine.state.pendingRecordZoneChanges).subtracting(changes)
        engine.state.remove(pendingRecordZoneChanges: Array(stale))
        engine.state.add(pendingRecordZoneChanges: changes)
    }

    private func start() async -> CKSyncEngine? {
        if let engine { return engine }
        guard let ledger else { return nil }
        let container = CKContainer(identifier: Self.containerID)
        do {
            guard try await container.accountStatus() == .available else {
                status = .noAccount
                return nil
            }
            defaults.set(try await container.userRecordID().recordName, forKey: Self.accountKey)
        } catch {
            status = Self.status(for: error)
            return nil
        }
        guard isEnabled, engine == nil else { return engine }
        let engine = CKSyncEngine(.init(database: container.privateCloudDatabase, stateSerialization: ledger.memory.engine, delegate: self))
        self.engine = engine
        // Changements des autres appareils signalés par une notification silencieuse, sans autorisation à demander.
        UIApplication.shared.registerForRemoteNotifications()
        observer = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: ModelContext.didSave).map({ _ in () }) { self?.saved() }
        }
        return engine
    }

    /// Enregistrement sur l'appareil : envoi groupé après quelques secondes.
    private func saved() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.enqueue()
        }
    }

    static func status(for error: any Error) -> Status {
        guard let error = error as? CKError else { return .failed }
        return switch error.code {
        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy: .offline
        case .notAuthenticated, .accountTemporarilyUnavailable: .noAccount
        case .quotaExceeded: .full
        case .partialFailure: error.partialErrorsByItemID?.values.first.map(status(for:)) ?? .failed
        default: .failed
        }
    }
}

// MARK: - CKSyncEngine

extension CloudSync: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === engine, let ledger else { return }
        switch event {
        case .stateUpdate(let update): ledger.memory.engine = update.stateSerialization
        case .accountChange(let change):
            if case .signIn = change.changeType { return }
            // Autre compte ou déconnexion : données gardées ici, rien n'est mélangé.
            setEnabled(false)
            ledger.reset()
            stop(.accountChanged)
        case .fetchedDatabaseChanges(let changes): databaseChanged(changes, ledger)
        case .fetchedRecordZoneChanges(let changes):
            await receive(changes.modifications.map(\.record), deleted: changes.deletions.map(\.recordID), from: syncEngine)
        case .sentDatabaseChanges(let changes):
            if changes.savedZones.contains(where: { $0.zoneID == CloudLedger.zoneID }) { ledger.memory.hasZone = true }
        case .sentRecordZoneChanges(let changes): await sent(changes, from: syncEngine, ledger)
        default: break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine, let ledger else { return nil }
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        let records = ledger.records(for: changes.compactMap { if case .saveRecord(let id) = $0 { id } else { nil } })
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { id in
            // Rien de changé depuis : retiré de la file.
            if records[id] == nil { syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)]) }
            return records[id]
        }
    }

    private func databaseChanged(_ changes: CKSyncEngine.Event.FetchedDatabaseChanges, _ ledger: CloudLedger) {
        if changes.modifications.contains(where: { $0.zoneID == CloudLedger.zoneID }) { ledger.memory.hasZone = true }
        guard ledger.memory.hasZone, let deletion = changes.deletions.first(where: { $0.zoneID == CloudLedger.zoneID }) else { return }
        if deletion.reason == .encryptedDataReset { restart(ledger) } else { zoneErased(ledger) }
    }

    /// Clés iCloud renouvelées par l'utilisateur : contenu illisible pour tous, renvoyé depuis l'appareil.
    private func restart(_ ledger: CloudLedger) {
        ledger.memory.documents = CloudState()
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudLedger.zoneID))])
        enqueue()
    }

    /// Données effacées depuis un autre appareil ou les réglages iCloud : synchronisation arrêtée, données gardées ici.
    private func zoneErased(_ ledger: CloudLedger) {
        setEnabled(false)
        ledger.reset()
        stop(.erased)
    }

    private func receive(_ records: [CKRecord], deleted: [CKRecord.ID], from source: CKSyncEngine) async {
        guard !records.isEmpty || !deleted.isEmpty else { return }
        // Génération en cours : elle tient des repas qui ne doivent pas changer sous elle.
        while model?.isBusy == true { try? await Task.sleep(for: .seconds(1)) }
        guard source === engine, let ledger else { return }
        do {
            try ledger.receive(records, deleted: deleted)
            model?.cloudDidUpdate()
        } catch {
            // Rien n'est noté comme reçu : relu au prochain lancement.
            stop(.failed)
        }
    }

    private func sent(_ changes: CKSyncEngine.Event.SentRecordZoneChanges, from source: CKSyncEngine, _ ledger: CloudLedger) async {
        ledger.didSave(changes.savedRecords)
        ledger.didDelete(changes.deletedRecordIDs)
        var conflicts: [CKRecord] = []
        for failure in changes.failedRecordSaves {
            switch failure.error.code {
            case .serverRecordChanged: if let record = failure.error.serverRecord { conflicts.append(record) }
            case .unknownItem: ledger.forget(failure.record.recordID)
            case .zoneNotFound, .userDeletedZone:
                guard !ledger.memory.hasZone else { return zoneErased(ledger) }
                source.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudLedger.zoneID))])
            case .quotaExceeded: status = .full
            // Réseau, service : renvoyés par CKSyncEngine.
            default: break
            }
        }
        ledger.didDelete(changes.failedRecordDeletes.filter { $0.value.code == .unknownItem }.map(\.key))
        await receive(conflicts, deleted: [], from: source)
        enqueue()
    }
}
