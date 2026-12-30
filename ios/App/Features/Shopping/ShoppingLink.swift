import Foundation
import ShreddishCore

/// Liste de courses dans un lien (spec 037) : après le « # », partie que le navigateur n'envoie jamais au serveur.
enum ShoppingLink {
    private struct Payload: Encodable {
        let v = 1
        /// Langue de la page.
        let l: String
        let t: String
        /// `[[rayon, [lignes]]]`.
        let r: [Section]

        struct Section: Encodable {
            let aisle: String
            let lines: [String]

            func encode(to encoder: any Encoder) throws {
                var container = encoder.unkeyedContainer()
                try container.encode(aisle)
                try container.encode(lines)
            }
        }
    }

    /// Limites de la page (`liste.js`) : au-delà, elle refuserait le lien.
    static let maxLines = 400
    static let maxLength = 300

    static func url(title: String, sections: [(aisle: String, lines: [String])], language: String, site: URL) -> URL? {
        let count = sections.reduce(0) { $0 + $1.lines.count }
        guard count > 0, count <= maxLines else { return nil }
        let payload = Payload(l: language, t: String(title.prefix(maxLength)), r: sections.map { section in
            .init(aisle: section.aisle, lines: section.lines.map { String($0.prefix(maxLength)) })
        })
        // DEFLATE brut, lu par `DecompressionStream("deflate-raw")`.
        guard let json = try? JSONEncoder().encode(payload), let packed = try? (json as NSData).compressed(using: .zlib) as Data else { return nil }
        let fragment = packed.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        var components = URLComponents(url: site.appending(path: "liste"), resolvingAgainstBaseURL: false)
        components?.percentEncodedFragment = fragment
        return components?.url
    }
}

extension ShoppingExport {
    static func title(_ plan: WeeklyPlan) -> String {
        String(localized: "Courses du \(Format.shortDate(plan.startDay)) au \(Format.shortDate(plan.endDay))")
    }

    /// Articles encore à acheter ; `nil` sans serveur ou sans article.
    static func link(_ plan: WeeklyPlan, site: URL?) -> URL? {
        guard let site else { return nil }
        return ShoppingLink.url(
            title: title(plan), sections: toBuy(plan).map { ($0.aisle.label, $0.items.map(line)) },
            language: Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "fr", site: site
        )
    }
}
