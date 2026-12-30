import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// iCloud simulé : documents et version de chacun.
private final class FakeCloud {
    var documents: [String: (fields: CloudFields, version: Int)] = [:]
    /// Suppressions vues par chaque appareil (numéro de version croissant).
    var deleted: [String: Int] = [:]
    var version = 0
}

/// Un appareil : base, réglages, mémoire de synchronisation.
@MainActor
private final class Device {
    let container: ModelContainer
    let context: ModelContext
    let defaults: UserDefaults
    let targets: NutritionTargets
    var today: LocalDay
    var state = CloudState()
    var seen = 0

    init(today: LocalDay) throws {
        container = try ShreddishStore.makeContainer(inMemory: true)
        context = container.mainContext
        defaults = try #require(UserDefaults(suiteName: "cloud-\(UUID().uuidString)"))
        targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        self.today = today
        context.insert(Preferences())
    }

    var mirror: CloudMirror { CloudMirror(context: context, today: today, targets: targets, defaults: defaults) }
    var plans: [WeeklyPlan] { PlanStore.activePlans(in: context) }
    var preferences: Preferences { (try? context.fetch(FetchDescriptor<Preferences>()))?.first ?? Preferences() }

    func pull(_ cloud: FakeCloud) throws {
        var received: [String: CloudFields?] = [:]
        for (name, document) in cloud.documents where document.version > seen { received[name] = .some(document.fields) }
        for (name, version) in cloud.deleted where version > seen { received[name] = .some(nil) }
        seen = cloud.version
        guard !received.isEmpty else { return }
        let before = try mirror.snapshot(known: state.names)
        try mirror.apply(state.changes(from: received, now: before))
        let after = try mirror.snapshot(known: state.names.union(received.keys))
        state.settle(received, system: [:], before: before, after: after)
    }

    /// Nombre de documents envoyés ou supprimés.
    @discardableResult
    func push(_ cloud: FakeCloud) throws -> Int {
        let now = try mirror.snapshot(known: state.names)
        let (saves, deletes) = state.pending(now: now)
        for (name, fields) in saves {
            cloud.version += 1
            // Passage par le format enregistré.
            cloud.documents[name] = (try CloudPayload.decode(CloudPayload.encode(fields)), cloud.version)
            cloud.deleted[name] = nil
            state.didSave(name, fields: fields, now: now[name] ?? [:], system: nil)
        }
        for name in deletes {
            cloud.version += 1
            cloud.documents[name] = nil
            cloud.deleted[name] = cloud.version
            state.didDelete(name)
        }
        if seen + saves.count + deletes.count == cloud.version { seen = cloud.version }
        return saves.count + deletes.count
    }

    @discardableResult
    func sync(_ cloud: FakeCloud) throws -> Int {
        try pull(cloud)
        return try push(cloud)
    }

    @discardableResult
    func week(from start: LocalDay, at date: Date = .now) throws -> WeeklyPlan {
        try PlanStore.saveWeek(try Fixture.week(), startDay: start, targets: targets, createdAt: date, today: today, in: context)
    }

    /// Contenu comparable d'un appareil à l'autre.
    var menu: [String] {
        plans.flatMap(\.sortedDays).map { day in "\(day.dayKey) \(day.plan?.id.uuidString.prefix(4) ?? "") " + day.sortedMeals.map(\.name).joined(separator: ", ") }
    }

    var ticked: Set<String> { Set(plans.flatMap(\.shoppingItems).filter(\.isChecked).map(\.key)) }
}

/// Synchronisation iCloud (spec 039) : deux appareils, un iCloud simulé.
@MainActor
struct CloudSyncTests {
    static let day = LocalDay(year: 2026, month: 11, day: 11)

    private func pair() throws -> (Device, Device, FakeCloud) {
        (try Device(today: Self.day), try Device(today: Self.day), FakeCloud())
    }

    /// Plus rien à envoyer : aucun appareil ne renvoie en boucle ce qu'il reçoit.
    private func settle(_ devices: [Device], _ cloud: FakeCloud) throws {
        for _ in 0..<4 { for device in devices { try device.sync(cloud) } }
        for device in devices { #expect(try device.sync(cloud) == 0) }
    }

    @Test func secondDeviceGetsTheWeekAndTheTicks() throws {
        let (phone, tablet, cloud) = try pair()
        let plan = try phone.week(from: Self.day)
        let item = try #require(plan.shoppingItems.first)
        item.isChecked = true
        try phone.sync(cloud)
        #expect(try tablet.sync(cloud) == 0)
        #expect(tablet.plans.map(\.id) == [plan.id])
        #expect(tablet.menu == phone.menu)
        #expect(tablet.ticked == [item.key])
        #expect(tablet.plans[0].shoppingItems.count == plan.shoppingItems.count)
        let received = try #require(tablet.plans[0].sortedDays.first?.sortedMeals.first)
        #expect(received.dto == plan.sortedDays[0].sortedMeals[0].dto)
        #expect(try phone.sync(cloud) == 0)
    }

    @Test func ticksFromBothDevicesAreKept() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        let keys = phone.plans[0].shoppingItems.map(\.key).sorted()
        phone.plans[0].shoppingItems.first { $0.key == keys[0] }?.isChecked = true
        tablet.plans[0].shoppingItems.first { $0.key == keys[1] }?.isChecked = true
        try settle([phone, tablet], cloud)
        #expect(phone.ticked == [keys[0], keys[1]])
        #expect(tablet.ticked == phone.ticked)
        phone.plans[0].shoppingItems.first { $0.key == keys[1] }?.isChecked = false
        try settle([phone, tablet], cloud)
        #expect(tablet.ticked == [keys[0]])
    }

    /// Repas mangé sur la tablette : ni envoyé, ni modifié par un repas changé sur le téléphone.
    @Test func loggedMealsStayOnTheirDevice() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        let eaten = try #require(tablet.plans[0].sortedDays[0].sortedMeals.first { $0.type == .lunch })
        let name = eaten.name
        eaten.setStatus(.eaten, at: .now)
        #expect(try tablet.sync(cloud) == 0)
        let lunch = try #require(phone.plans[0].sortedDays[0].sortedMeals.first { $0.type == .lunch })
        try PlanStore.replaceMeal(lunch, with: meal(.lunch, name: "Pâtes thon"), in: phone.context)
        let other = try #require(phone.plans[0].sortedDays[1].sortedMeals.first { $0.type == .lunch })
        try PlanStore.replaceMeal(other, with: meal(.lunch, name: "Curry"), in: phone.context)
        try settle([phone, tablet], cloud)
        #expect(tablet.plans[0].sortedDays[0].sortedMeals.first { $0.type == .lunch }?.name == name)
        #expect(tablet.plans[0].sortedDays[0].sortedMeals.first { $0.type == .lunch }?.status == .eaten)
        #expect(tablet.plans[0].sortedDays[0].meals.count == 4)
        #expect(tablet.plans[0].sortedDays[1].sortedMeals.first { $0.type == .lunch }?.name == "Curry")
        #expect(phone.plans[0].sortedDays[0].sortedMeals.first { $0.type == .lunch }?.name == "Pâtes thon")
        #expect(phone.plans[0].days.flatMap(\.meals).allSatisfy { $0.status == .planned })
    }

    /// Repas modifié sur place : même objet, fiche ouverte intacte.
    @Test func changedMealIsUpdatedInPlace() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        let open = try #require(tablet.plans[0].sortedDays[2].sortedMeals.first { $0.type == .dinner })
        let dinner = try #require(phone.plans[0].sortedDays[2].sortedMeals.first { $0.type == .dinner })
        try PlanStore.replaceMeal(dinner, with: meal(.dinner, name: "Soupe"), in: phone.context)
        try settle([phone, tablet], cloud)
        #expect(open.name == "Soupe")
        #expect(tablet.plans[0].sortedDays[2].sortedMeals.map(\.name) == phone.plans[0].sortedDays[2].sortedMeals.map(\.name))
    }

    /// Deux semaines faites hors ligne sur les mêmes jours : la plus récente gagne partout, l'autre passe en historique.
    @Test func newestOfferedWeekWinsEverywhere() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day, at: Date(timeIntervalSince1970: 1_000))
        let newest = try tablet.week(from: Self.day.adding(days: 2), at: Date(timeIntervalSince1970: 2_000))
        try settle([phone, tablet], cloud)
        #expect(phone.menu == tablet.menu)
        for device in [phone, tablet] {
            #expect(device.plans.count == 2)
            let days = device.plans.flatMap(\.sortedDays).map(\.dayKey)
            #expect(Set(days).count == days.count)
            #expect(device.plans.last?.id == newest.id)
            #expect(device.plans.last?.days.count == 7)
        }
    }

    /// Deux appareils planifiés chacun de leur côté, puis reliés : la semaine perdante, sans jour, ne reste pas affichée.
    @Test func overtakenWeekIsNeverShownEmpty() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try tablet.week(from: Self.day)
        try phone.sync(cloud)
        try tablet.sync(cloud)
        #expect(tablet.plans.count == 1)
        #expect(tablet.plans.allSatisfy { !$0.days.isEmpty })
        try settle([phone, tablet], cloud)
        #expect(phone.plans.map(\.id) == tablet.plans.map(\.id))
        #expect(phone.plans.allSatisfy { !$0.days.isEmpty })
    }

    @Test func replacedWeekFollowsOnTheOtherDevice() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day, at: Date(timeIntervalSince1970: 1_000))
        try settle([phone, tablet], cloud)
        let eaten = try #require(tablet.plans[0].sortedDays[0].sortedMeals.first)
        eaten.setStatus(.eaten, at: .now)
        try phone.week(from: Self.day, at: Date(timeIntervalSince1970: 2_000))
        try settle([phone, tablet], cloud)
        #expect(tablet.plans.map(\.id) == phone.plans.map(\.id))
        #expect(tablet.plans.count == 1)
        // Journal du jour gardé dans la nouvelle semaine.
        #expect(tablet.plans[0].sortedDays[0].meals.filter { $0.status == .eaten }.count == 1)
        #expect(tablet.plans[0].sortedDays[0].meals.count == 4)
    }

    /// Semaine découpée par une plus courte au milieu : mêmes jours des deux côtés.
    @Test func splitWeekKeepsEveryDay() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day, at: Date(timeIntervalSince1970: 1_000))
        try settle([phone, tablet], cloud)
        var short = try Fixture.week()
        short.days = Array(short.days.prefix(2))
        try PlanStore.saveWeek(
            short, startDay: Self.day.adding(days: 2), targets: phone.targets, createdAt: Date(timeIntervalSince1970: 2_000),
            today: Self.day, in: phone.context
        )
        try settle([phone, tablet], cloud)
        #expect(phone.plans.count == 3)
        #expect(tablet.menu == phone.menu)
        #expect(tablet.plans.flatMap(\.days).count == 7)
        for plan in tablet.plans { #expect(plan.sortedDays.map(\.offset) == Array(0..<plan.days.count)) }
    }

    @Test func deletedWeekLeavesUnlessLogged() throws {
        let (phone, tablet, cloud) = try pair()
        let third = try Device(today: Self.day)
        let plan = try phone.week(from: Self.day)
        try settle([phone, tablet, third], cloud)
        third.plans[0].sortedDays[0].sortedMeals[0].setStatus(.eaten, at: .now)
        try PlanStore.deletePlan(plan, in: phone.context)
        try settle([phone, tablet, third], cloud)
        #expect(try tablet.context.fetchCount(FetchDescriptor<WeeklyPlan>()) == 0)
        #expect(cloud.documents.keys.filter { $0.hasPrefix("plan-") }.isEmpty)
        // Journal gardé, planning en historique.
        #expect(third.plans.isEmpty)
        #expect(try third.context.fetchCount(FetchDescriptor<WeeklyPlan>()) == 1)
    }

    /// Fiche ouverte sur un repas, une semaine, une recette ou un article supprimés par l'autre appareil : encore lisibles.
    @Test func deletedItemsStayReadable() throws {
        let (phone, tablet, cloud) = try pair()
        let plan = try phone.week(from: Self.day)
        phone.context.insert(SavedRecipe(meal: meal(name: "Dahl"), savedAt: .now))
        try settle([phone, tablet], cloud)
        tablet.state = try JSONDecoder().decode(CloudState.self, from: JSONEncoder().encode(tablet.state))
        let week = try #require(tablet.plans.first)
        let open = week.sortedDays[2].sortedMeals[1], item = try #require(week.shoppingItems.first)
        let recipe = try #require(try tablet.context.fetch(FetchDescriptor<SavedRecipe>()).first)
        try PlanStore.deletePlan(plan, in: phone.context)
        try phone.context.delete(model: SavedRecipe.self)
        try settle([phone, tablet], cloud)
        #expect(tablet.plans.isEmpty)
        #expect(!open.steps.isEmpty)
        #expect(!open.ingredients.isEmpty)
        #expect(open.status == .planned)
        // Lien vers la semaine coupé ou non selon SwiftData : lisible dans les deux cas.
        #expect(open.day?.plan.map { $0.targets != nil } ?? true)
        #expect(!item.name.isEmpty && week.targets != nil && recipe.dto.name == "Dahl")
    }

    /// Une coche reçue ne recrée pas la liste.
    @Test func aTickKeepsTheRows() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        let rows = Set(tablet.plans[0].shoppingItems.map(\.persistentModelID))
        phone.plans[0].shoppingItems.first?.isChecked = true
        try settle([phone, tablet], cloud)
        #expect(Set(tablet.plans[0].shoppingItems.map(\.persistentModelID)) == rows)
        #expect(tablet.ticked.count == 1)
    }

    /// Semaine finie depuis plus de 7 jours : retirée d'iCloud, gardée sur chaque appareil.
    @Test func pastWeekLeavesTheCloudOnly() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        phone.today = Self.day.adding(days: 20)
        tablet.today = phone.today
        try settle([phone, tablet], cloud)
        #expect(cloud.documents.keys.filter { $0.hasPrefix("plan-") }.isEmpty)
        for device in [phone, tablet] { #expect(try device.context.fetchCount(FetchDescriptor<WeeklyPlan>()) == 1) }
    }

    /// Entretien du lancement (prix, courses figées) sur les deux appareils : aucun échange sans fin.
    @Test func launchMaintenanceSettles() throws {
        let (phone, tablet, cloud) = try pair()
        try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        for device in [phone, tablet] { PlanStore.cleanUpStoredData(in: device.context, today: Self.day) }
        try settle([phone, tablet], cloud)
        for device in [phone, tablet] {
            device.today = Self.day.adding(days: 8)
            PlanStore.cleanUpStoredData(in: device.context, today: device.today)
        }
        try settle([phone, tablet], cloud)
        #expect(phone.menu == tablet.menu)
    }

    @Test func receiptAndValidationFollow() throws {
        let (phone, tablet, cloud) = try pair()
        let plan = try phone.week(from: Self.day)
        try settle([phone, tablet], cloud)
        ShoppingReceipt.record(54.2, planID: plan.id, at: .now, in: phone.context)
        ShoppingValidation.validate(plan, at: .now, in: phone.context)
        try settle([phone, tablet], cloud)
        #expect(ShoppingReceipt.find(planID: plan.id, in: tablet.context)?.amountEUR == 54.2)
        #expect(PlanStore.isShoppingValidated(tablet.plans[0], in: tablet.context))
        ShoppingValidation.reopen(plan, in: phone.context)
        try settle([phone, tablet], cloud)
        #expect(!PlanStore.isShoppingValidated(tablet.plans[0], in: tablet.context))
    }

    /// Même recette enregistrée des deux côtés : une seule reste, la même.
    @Test func recipesMergeByName() throws {
        let (phone, tablet, cloud) = try pair()
        for device in [phone, tablet] { device.context.insert(SavedRecipe(meal: meal(name: "Dahl"), savedAt: .now)) }
        phone.context.insert(SavedRecipe(meal: meal(name: "Chili"), savedAt: .now))
        try settle([phone, tablet], cloud)
        func recipes(_ device: Device) throws -> [String] {
            try device.context.fetch(FetchDescriptor<SavedRecipe>()).map { "\($0.name) \($0.id)" }.sorted()
        }
        #expect(try recipes(phone) == recipes(tablet))
        #expect(try recipes(phone).count == 2)
        let chili = try #require(try tablet.context.fetch(FetchDescriptor<SavedRecipe>()).first { $0.name == "Chili" })
        tablet.context.delete(chili)
        try settle([phone, tablet], cloud)
        #expect(try recipes(phone).count == 1)
    }

    /// Premier échange : les réglages d'iCloud remplacent ceux, par défaut, du nouvel appareil ; ensuite, champ par champ.
    @Test func tastesAndStockFollow() throws {
        let (phone, tablet, cloud) = try pair()
        phone.preferences.weeklyBudget = 48
        phone.preferences.likedFoods = ["Saumon"]
        ManualStock.save([ManualStockItem(productId: "riz", quantity: 500, addedDay: 1, estimated: false)], in: phone.defaults)
        ManualStock.save([ManualStockItem(productId: "oeufs", quantity: 6, addedDay: 1, estimated: false)], in: tablet.defaults)
        try settle([phone, tablet], cloud)
        #expect(tablet.preferences.weeklyBudget == 48)
        #expect(tablet.preferences.likedFoods == ["Saumon"])
        #expect(Set(ManualStock.items(in: phone.defaults).map(\.productId)) == ["riz", "oeufs"])
        #expect(Set(ManualStock.items(in: tablet.defaults).map(\.productId)) == ["riz", "oeufs"])
        phone.preferences.weeklyBudget = 55
        tablet.preferences.maxPrepMinutes = 35
        ManualStock.save(ManualStock.items(in: phone.defaults).filter { $0.productId != "riz" }, in: phone.defaults)
        try settle([phone, tablet], cloud)
        for device in [phone, tablet] {
            #expect(device.preferences.weeklyBudget == 55)
            #expect(device.preferences.maxPrepMinutes == 35)
            #expect(ManualStock.items(in: device.defaults).map(\.productId) == ["oeufs"])
        }
    }

    /// Appareil neuf activé le premier : ses réglages d'origine n'effacent pas ceux de l'autre, les listes s'ajoutent.
    @Test func aNewDeviceNeverResetsTastes() throws {
        let (phone, tablet, cloud) = try pair()
        phone.preferences.weeklyBudget = 48
        phone.preferences.batchCooking = true
        phone.preferences.likedFoods = ["Saumon"]
        phone.preferences.excludedFoods = ["Champignon"]
        phone.preferences.equipment = ["Four"]
        tablet.preferences.likedFoods = ["Riz"]
        try settle([tablet, phone], cloud)
        for device in [phone, tablet] {
            #expect(device.preferences.weeklyBudget == 48)
            #expect(device.preferences.batchCooking)
            #expect(Set(device.preferences.likedFoods) == ["Saumon", "Riz"])
            #expect(device.preferences.excludedFoods == ["Champignon"])
            #expect(device.preferences.equipment == ["Four"])
        }
        // Remis à la valeur d'origine, aliment retiré : suivi aussi.
        phone.preferences.batchCooking = false
        phone.preferences.likedFoods = ["Riz"]
        try settle([tablet, phone], cloud)
        #expect(!tablet.preferences.batchCooking)
        #expect(tablet.preferences.likedFoods == ["Riz"])
    }

    /// Document d'une version plus récente : ni remplacé, ni supprimé.
    @Test func newerDocumentIsLeftAlone() throws {
        let phone = try Device(today: Self.day)
        let plan = try phone.week(from: Self.day)
        phone.state.lock(CloudMirror.planName(plan.id), system: nil)
        #expect(phone.state.pending(now: try phone.mirror.snapshot(known: [])).saves.keys.contains(CloudMirror.planName(plan.id)) == false)
        #expect(phone.state.pending(now: [:]).deletes.isEmpty)
    }

    // MARK: Liste fermée

    /// Tout ce qui part, clé par clé : un champ ajouté au code fait échouer ce test tant qu'il n'est pas relu ici.
    @Test func onlyTheListedKeysLeave() throws {
        let phone = try Device(today: Self.day)
        try fillWithHealthData(phone)
        let documents = try phone.mirror.snapshot(known: [])
        var keys: Set<String> = []
        for (name, fields) in documents {
            let kind = name.split(separator: "-").first.map(String.init) ?? name
            for (field, data) in fields {
                let label = "\(kind).\(field.split(separator: ":").first.map(String.init) ?? field)"
                keys.insert(label)
                // Contenu des tableaux et objets ; clés libres (astuces) hors du relevé.
                if label != "plan.hacks" { Self.collect(try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed), label, &keys) }
            }
        }
        let ingredient = ["aisle", "costEur", "foodCode", "name", "pieceG", "quantity", "unit"]
        let dish = ["type", "name", "time", "session", "ingredients", "steps", "prepMinutes", "kcal", "protein", "carbs", "fat"]
        let price = ["meal", "ingredients", "unitPrices"]
        var allowed: Set<String> = [
            "plan.start", "plan.created", "plan.current", "plan.sessions", "plan.pantry", "plan.hacks", "plan.day", "plan.cost",
            "plan.tick", "plan.validated", "plan.paid", "plan.paid.amount", "plan.paid.date",
            "recipe.content", "recipe.cost", "recipe.saved", "recipe.queued",
            "taste.budget", "taste.tolerance", "taste.prepMinutes", "taste.batch", "taste.liked", "taste.disliked", "taste.equipment",
            "taste.availability", "stock.item", "stock.removed",
        ]
        allowed.formUnion(["index", "dayOffset", "title", "durationMinutes", "steps", "written"].map { "plan.sessions.\($0)" })
        allowed.formUnion(["durationMinutes", "steps", "signature"].map { "plan.sessions.written.\($0)" })
        allowed.formUnion(["id", "productId", "quantity", "addedDay", "estimated", "frozen"].map { "stock.item.\($0)" })
        allowed.formUnion(ingredient.map { "plan.pantry.\($0)" })
        for (dishes, prices) in [("plan.day", "plan.cost"), ("recipe.content", "recipe.cost")] {
            allowed.formUnion(dish.map { "\(dishes).\($0)" })
            allowed.formUnion(ingredient.map { "\(dishes).ingredients.\($0)" })
            allowed.formUnion(price.map { "\(prices).\($0)" })
        }
        #expect(keys.subtracting(allowed).isEmpty)
        #expect(keys.isSuperset(of: ["taste.budget", "taste.liked", "taste.disliked", "taste.equipment", "plan.day.kcal", "plan.tick"]))
        #expect(Set(documents.keys.map { String($0.split(separator: "-").first ?? "") }) == ["plan", "recipe", "taste", "stock"])
    }

    /// Valeurs repérables dans chaque donnée de santé, du corps, du journal et du foyer : aucune dans ce qui part.
    @Test func noHealthValueLeaves() throws {
        let phone = try Device(today: Self.day)
        try fillWithHealthData(phone)
        let sent = try phone.mirror.snapshot(known: []).map { name, fields in
            name + fields.map { "\($0.key)=\(String(data: $0.value, encoding: .utf8) ?? "")" }.joined(separator: "\n")
        }.joined(separator: "\n")
            // Identifiants et dates tirés au hasard : « 2207 » peut s'y trouver.
            .replacing(/[0-9A-F]{8}-(?:[0-9A-F]{4}-){3}[0-9A-F]{12}|\d{9}\.\d+/.ignoresCase(), with: "")
        for secret in ["SECRET", "83.217", "91.357", "171.913", "4321", "2207", "eaten", "skipped", "statusRaw", "eatenFraction"] {
            #expect(!sent.contains(secret), "\(secret) part vers iCloud")
        }
    }

    private static func collect(_ value: Any, _ path: String, _ keys: inout Set<String>) {
        if let list = value as? [Any] { for item in list { collect(item, path, &keys) } }
        guard let object = value as? [String: Any] else { return }
        for (key, item) in object {
            keys.insert("\(path).\(key)")
            collect(item, "\(path).\(key)", &keys)
        }
    }

    private func fillWithHealthData(_ device: Device) throws {
        let context = device.context
        let profile = Profile(sex: .male, birthDate: Date(timeIntervalSince1970: 4_321_000), heightCm: 171.913, weightKg: 83.217,
                              activity: .moderate, goal: .cut)
        context.insert(profile)
        context.insert(WeightEntry(day: Self.day, weightKg: 91.357, recordedAt: .now))
        context.insert(WaterEntry(day: Self.day, ml: 4_321, at: .now))
        let member = HouseholdMember(name: "SECRET membre")
        member.allergyList = ["SECRET allergie"]
        member.weightKg = 91.357
        context.insert(member)
        let preferences = device.preferences
        preferences.weeklyBudget = 48
        preferences.tolerance = 0.2
        preferences.maxPrepMinutes = 35
        preferences.batchCooking = true
        preferences.likedFoods = ["Saumon"]
        preferences.excludedFoods = ["Champignon"]
        preferences.equipment = ["Four"]
        preferences.allergyList = ["SECRET allergie"]
        preferences.supplementList = ["SECRET complément"]
        preferences.dietsRaw = ["SECRET régime"]
        preferences.trainingTimeMinutes = 4_321
        preferences.eatingWindow = EatingWindow(startMinutes: 4_321, endMinutes: 4_321)
        let plan = try device.week(from: Self.day)
        plan.pantry = [ingredient("Riz", 100)]
        PlanHacks.store(["thon": .accepted], planId: plan.id, in: device.defaults)
        let meals = plan.sortedDays[0].sortedMeals
        meals[0].setStatus(.eaten, at: .now)
        meals[1].setStatus(.skipped, at: .now)
        plan.sortedDays[0].extras.append(ExtraEntry(
            name: "SECRET écart", quantityLabel: "SECRET", macros: MacroTotals(kcal: 4_321, proteinG: 1, carbsG: 1, fatG: 1), loggedAt: .now
        ))
        plan.shoppingItems.first?.isChecked = true
        ShoppingReceipt.record(54.2, planID: plan.id, at: Date(timeIntervalSince1970: 1_000), in: context)
        ShoppingValidation.validate(plan, at: Date(timeIntervalSince1970: 1_000), in: context)
        context.insert(SavedRecipe(meal: meal(name: "Dahl", prepSessionRef: 1, time: "12:30"), savedAt: Date(timeIntervalSince1970: 1_000)))
        ManualStock.save([ManualStockItem(productId: "riz", quantity: 500, addedDay: 1, estimated: false)], in: device.defaults)
        ManualStock.remove(key: "thon|g", on: 1, in: device.defaults)
        try context.save()
    }
}
