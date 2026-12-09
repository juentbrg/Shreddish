import Foundation
import SwiftData

/// Aliment rapide, forme V11 à V15 figée (V16 ajoute ses allergènes et traces). Ne jamais modifier.
extension SchemaV11 {
    @Model
    public final class QuickFood {
        public var id = UUID()
        public var name = ""
        public var kcalPer100 = 0.0
        public var proteinPer100 = 0.0
        public var carbsPer100 = 0.0
        public var fatPer100 = 0.0
        public var lastGrams = 100.0
        public var barcode: String?
        public var foodCode: Int?
        public var isFavorite = false
        public var lastUsedAt = Date()
        public var useCount = 0

        public init(name: String, grams: Double, barcode: String? = nil, usedAt: Date) {
            self.name = name
            lastGrams = grams
            self.barcode = barcode
            lastUsedAt = usedAt
        }
    }
}
