import Foundation
import Testing
@testable import Shreddish

/// Liste partagée par lien (spec 037) : contenu dans le fragment, relu à l'identique, liens courts.
struct ShoppingLinkTests {
    private let site = URL(string: "https://shreddish.test")!

    private func decode(_ url: URL) throws -> [String: Any] {
        var text = try #require(url.fragment()).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        let json = try (try #require(Data(base64Encoded: text)) as NSData).decompressed(using: .zlib) as Data
        return try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
    }

    @Test func listTravelsInTheFragmentOnly() throws {
        let sections = [("Fruits et légumes", ["Pommes de terre — 1,5 kg", "Œufs « bio » — 6"]), ("Épicerie", ["Riz — 500 g"])]
        let url = try #require(ShoppingLink.url(title: "Courses du 30 déc. au 5 janv.", sections: sections, language: "fr", site: site))
        #expect(url.absoluteString.hasPrefix("https://shreddish.test/liste#"))
        #expect(url.query() == nil)
        #expect(url.path() == "/liste")
        #expect(url.fragment()?.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } == true)
        let payload = try decode(url)
        #expect(payload["v"] as? Int == 1)
        #expect(payload["l"] as? String == "fr")
        #expect(payload["t"] as? String == "Courses du 30 déc. au 5 janv.")
        let rows = try #require(payload["r"] as? [[Any]])
        #expect(rows.map { $0[0] as? String } == ["Fruits et légumes", "Épicerie"])
        #expect(rows[0][1] as? [String] == ["Pommes de terre — 1,5 kg", "Œufs « bio » — 6"])
    }

    /// Grosse semaine : lien assez court pour un message.
    @Test func bigListStaysShort() throws {
        let foods = ["Filet de poulet", "Riz basmati", "Brocoli surgelé", "Fromage blanc 0 %", "Flocons d'avoine", "Bananes", "Saumon fumé", "Lentilles vertes"]
        let sections = (0..<6).map { aisle in
            ("Rayon \(aisle)", foods.enumerated().map { "\($1) \(aisle) — \(($0 + 2) * 125 + aisle * 10) g (\($0 + 1) paquets)" })
        }
        let url = try #require(ShoppingLink.url(title: "Courses", sections: sections, language: "fr", site: site))
        #expect(url.absoluteString.count < 2000)
    }

    @Test func emptyOrHugeListHasNoLink() {
        #expect(ShoppingLink.url(title: "Courses", sections: [], language: "fr", site: site) == nil)
        #expect(ShoppingLink.url(title: "Courses", sections: [("Rayon", [])], language: "fr", site: site) == nil)
        let huge = [("Rayon", (0...400).map { "Article \($0)" })]
        #expect(ShoppingLink.url(title: "Courses", sections: huge, language: "fr", site: site) == nil)
    }
}
