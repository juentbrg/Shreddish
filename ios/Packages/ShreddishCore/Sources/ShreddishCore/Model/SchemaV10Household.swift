import Foundation
import SwiftData

/// Membre du foyer, forme V10 à V14 figée (spec 017 FR-1704 ajoute ses allergies en V15). Ne jamais modifier.
extension SchemaV10 {
    @Model
    public final class HouseholdMember {
        public var id = UUID()
        public var name = ""
        public var createdAt = Date()
        public var portion = 1.0
        public var sexRaw: String?
        public var birthDate: Date?
        public var heightCm: Double?
        public var weightKg: Double?
        public var activityRaw: String?
        public var goalRaw: String?

        public init(name: String, portion: Double = 1, createdAt: Date = .now) {
            self.name = name
            self.portion = portion
            self.createdAt = createdAt
        }
    }
}
