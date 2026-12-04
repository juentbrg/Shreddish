import Foundation

/// Base d'une estimation de coût (spec 027) : le ticket de caisse, ou ce que l'on mange dans la semaine (ticket moins
/// le stock qui se garde pour la suite). Le budget se compare toujours au ticket (FR-2701) ; la semaine qui achète du
/// stock reste « dans le plafond » tant que ce qui est mangé y tient (FR-2723).
public enum BudgetBasis: String, Codable, Sendable, CaseIterable {
    case checkout
    case eaten
}
