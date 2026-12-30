import CloudKit
import Foundation
import ShreddishCore
import SwiftData
import Testing
@testable import Shreddish

/// Deux appareils échangent de vrais `CKRecord`, sans iCloud (spec 039).
@MainActor
struct CloudLedgerTests {
    @MainActor
    private final class Device {
        var container: ModelContainer
        let file = FileManager.default.temporaryDirectory.appending(path: "cloud-\(UUID().uuidString).json")
        let defaults: UserDefaults
        let targets: NutritionTargets
        var hasProfile = true
        lazy var ledger = makeLedger()
        var context: ModelContext { container.mainContext }

        init() throws {
            container = try ShreddishStore.makeContainer(inMemory: true)
            defaults = try #require(UserDefaults(suiteName: "ledger-\(UUID().uuidString)"))
            targets = try NutritionCalculator.targets(for: ProfileInput(
                sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .moderate, goal: .cut
            ))
            container.mainContext.insert(Preferences())
        }

        func makeLedger(store: String = "base 1") -> CloudLedger {
            CloudLedger(file: file, store: store) { [unowned self] in
                hasProfile ? CloudMirror(context: context, today: LocalDay(year: 2026, month: 11, day: 11), targets: targets, defaults: defaults) : nil
            }
        }

        /// Base réinitialisée ou remplacée, réglages de l'app gardés.
        func replaceStore() throws {
            container = try ShreddishStore.makeContainer(inMemory: true)
            container.mainContext.insert(Preferences())
            ledger = makeLedger(store: "base 2")
        }

        func addWeek() throws -> WeeklyPlan {
            let dish = MealDTO(
                type: .lunch, name: "Riz thon", ingredients: [
                    IngredientDTO(name: "Riz", quantity: 80, unit: "g", aisle: .epicerie, costEur: 0.2),
                    IngredientDTO(name: "Thon", quantity: 100, unit: "g", aisle: .epicerie, costEur: 1),
                ],
                steps: ["Cuire."], prepMinutes: 10, costEur: 0.2, kcal: 500, proteinG: 30, carbsG: 60, fatG: 10, prepSessionRef: nil
            )
            let week = WeekPlanDTO(prepSessions: [], days: [DayPlanDTO(dayOffset: 0, meals: [dish])])
            return try PlanStore.saveWeek(
                week, startDay: LocalDay(year: 2026, month: 11, day: 11), targets: targets, createdAt: .now, in: context
            )
        }

        /// Envoi accepté par iCloud.
        func send() throws -> [CKRecord] {
            let ids = try ledger.pending().compactMap { if case .saveRecord(let id) = $0 { id } else { nil } }
            let records = Array(ledger.records(for: ids).values)
            ledger.didSave(records)
            return records
        }
    }

    @Test func recordsCarryTheWeekToAnotherDevice() throws {
        let phone = try Device(), tablet = try Device()
        let plan = try phone.addWeek()
        let bought = try #require(plan.shoppingItems.first)
        bought.isChecked = true
        let records = try phone.send()
        #expect(records.count == 3)
        #expect(try phone.ledger.pending().isEmpty)
        try tablet.ledger.receive(records)
        #expect(try tablet.ledger.pending().isEmpty)
        let received = try #require(PlanStore.activePlans(in: tablet.context).first)
        #expect(received.id == plan.id)
        #expect(received.days.first?.meals.first?.name == "Riz thon")
        #expect(received.shoppingItems.filter(\.isChecked).map(\.key) == [bought.key])
    }

    /// Contenu chiffré par iCloud : rien de lisible hors de `encryptedValues`.
    @Test func onlyTheFormatIsInClear() throws {
        let phone = try Device()
        _ = try phone.addWeek()
        for record in try phone.send() where record.recordID.recordName.hasPrefix("plan-") {
            #expect(record.allKeys().filter { record[$0] != nil && !record.encryptedValues.allKeys().contains($0) } == ["format"])
            #expect(record.encryptedValues.allKeys() == ["payload"])
        }
    }

    @Test func memorySurvivesARelaunch() throws {
        let phone = try Device()
        let plan = try phone.addWeek()
        _ = try phone.send()
        phone.ledger.memory.isReady = true
        phone.ledger = phone.makeLedger()
        #expect(phone.ledger.memory.isReady)
        #expect(try phone.ledger.pending().isEmpty)
        try PlanStore.deletePlan(plan, in: phone.context)
        #expect(try phone.ledger.pending() == [.deleteRecord(CloudLedger.recordID(CloudMirror.planName(plan.id)))])
        phone.ledger.reset()
        #expect(!FileManager.default.fileExists(atPath: phone.file.path()))
        #expect(phone.ledger.memory.documents.names.isEmpty)
    }

    /// Base réinitialisée : ce qui manque n'est pas pris pour des suppressions, tout revient d'iCloud.
    @Test func aNewStoreNeverDeletesTheCloud() throws {
        let phone = try Device()
        let planID = try phone.addWeek().id
        let records = try phone.send()
        phone.ledger.memory.isReady = true
        try phone.replaceStore()
        #expect(!phone.ledger.memory.isReady)
        #expect(!(try phone.ledger.pending()).contains { if case .deleteRecord = $0 { true } else { false } })
        try phone.ledger.receive(records)
        #expect(PlanStore.activePlans(in: phone.context).map(\.id) == [planID])
    }

    /// Fichier recréé ou copié : autre empreinte ; écrit sur place : la même.
    @Test func fingerprintFollowsTheFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        try Data("a".utf8).write(to: url)
        let first = CloudLedger.fingerprint(of: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data("bcd".utf8))
        try handle.close()
        #expect(CloudLedger.fingerprint(of: url) == first)
        let copy = url.appendingPathExtension("copie")
        try FileManager.default.copyItem(at: url, to: copy)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: copy, to: url)
        #expect(CloudLedger.fingerprint(of: url) != first)
    }

    /// Repas venu d'un autre appareil, allergie notée ici seulement : signalé comme les autres.
    @Test func receivedMealIsCheckedAgainstLocalAllergies() throws {
        let phone = try Device(), tablet = try Device()
        _ = try phone.addWeek()
        let preferences = try #require(try tablet.context.fetch(FetchDescriptor<Preferences>()).first)
        preferences.allergyList = ["Poisson"]
        try tablet.ledger.receive(try phone.send())
        let meal = try #require(PlanStore.activePlans(in: tablet.context).first?.days.first?.meals.first)
        #expect(AllergyGuard.conflict(in: meal.dto, preferences: preferences) != nil)
        #expect(preferences.allergyList == ["Poisson"])
    }

    /// Document d'une version plus récente : ignoré, jamais remplacé.
    @Test func newerFormatIsLeftAlone() throws {
        let phone = try Device(), tablet = try Device()
        let plan = try phone.addWeek()
        let record = try #require(try phone.send().first { $0.recordID.recordName == CloudMirror.planName(plan.id) })
        record["format"] = CloudPayload.version + 1
        try tablet.ledger.receive([record])
        #expect(PlanStore.activePlans(in: tablet.context).isEmpty)
        #expect(!(try tablet.ledger.pending()).contains { $0 == .saveRecord(record.recordID) || $0 == .deleteRecord(record.recordID) })
    }

    /// Sans profil, rien n'est lu ni noté comme reçu.
    @Test func withoutProfileNothingIsReceived() throws {
        let phone = try Device(), tablet = try Device()
        _ = try phone.addWeek()
        tablet.hasProfile = false
        #expect(throws: CloudLedger.Failure.self) { try tablet.ledger.receive(try phone.send()) }
        #expect(tablet.ledger.memory.documents.names.isEmpty)
    }

    @Test func errorsHaveAClearStatus() {
        #expect(CloudSync.status(for: CKError(.networkUnavailable)) == .offline)
        #expect(CloudSync.status(for: CKError(.notAuthenticated)) == .noAccount)
        #expect(CloudSync.status(for: CKError(.quotaExceeded)) == .full)
        #expect(CloudSync.status(for: CancellationError()) == .failed)
    }

    /// Coupée par défaut, et jamais active quand iCloud est indisponible.
    @Test func offByDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "cloud-\(UUID().uuidString)"))
        #expect(!CloudSync(isAvailable: true, defaults: defaults).isEnabled)
        defaults.set(true, forKey: CloudSync.enabledKey)
        #expect(CloudSync(isAvailable: true, defaults: defaults).isEnabled)
        #expect(!CloudSync(isAvailable: false, defaults: defaults).isEnabled)
    }
}
