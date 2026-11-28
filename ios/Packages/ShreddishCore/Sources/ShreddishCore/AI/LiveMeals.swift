import Foundation

/// Plats lus au fil de la réponse de l'IA (spec 017, FR-1717) : la semaine apparaît pendant la génération.
/// Repas lu dans le flux de la semaine (spec 017, FR-1717) : jour (rang dans « days »), moment, kcal annoncées.
public struct LiveMeal: Equatable, Sendable {
    public var day: Int
    public var type: MealType?
    public var name: String
    public var kcal: Double?
    /// Heure « HH:mm » annoncée : ordre de la journée (jeûne intermittent : déjeuner d'abord).
    public var time: String?

    public init(day: Int, type: MealType?, name: String, kcal: Double?, time: String? = nil) {
        self.day = day
        self.type = type
        self.name = name
        self.kcal = kcal
        self.time = time
    }

    /// Minutes depuis minuit, comme `Meal.clockMinutes` : heure annoncée, sinon heure type du moment.
    public var clockMinutes: Int {
        SupplementPlacement.minutes(time) ?? (type ?? .lunch).typicalMinutes
    }
}

public enum LiveMeals {
    /// Noms des repas déjà écrits dans un JSON partiel : valeur de « name » d'un objet placé directement
    /// dans un tableau « meals », quel que soit l'ordre des clés (les ingrédients ont aussi un « name »).
    public static func names(in partialJSON: String) -> [String] {
        meals(in: partialJSON).map(\.name)
    }

    /// Repas déjà nommés, avec leur jour, leur moment et leurs kcal dès qu'ils sont écrits.
    public static func meals(in partialJSON: String) -> [LiveMeal] {
        var scanner = Scanner()
        for char in partialJSON { scanner.consume(char) }
        return scanner.meals
    }

    /// Lecteur incrémental du flux : seuls les caractères reçus depuis le dernier appel sont lus
    /// (le texte cumulé grandit à chaque delta ; relire tout coûterait un passage complet à chaque fois).
    public final class Reader: @unchecked Sendable {
        private let lock = NSLock()
        private var scanner = Scanner()
        /// Octets UTF-8 déjà lus (toujours à une frontière de caractère).
        private var consumed = 0

        public init() {}

        /// `text` : texte cumulé depuis le début du flux. Le dernier caractère attend le suivant (un caractère
        /// composé peut arriver en deux deltas).
        public func read(_ text: String) -> [LiveMeal] {
            lock.withLock {
                let utf8 = text.utf8
                guard consumed < utf8.count,
                      let start = utf8.index(utf8.startIndex, offsetBy: consumed, limitedBy: utf8.endIndex),
                      let from = String.Index(start, within: text) else { return scanner.meals }
                let fresh = text[from...]
                guard let last = fresh.indices.last else { return scanner.meals }
                for char in fresh[..<last] { scanner.consume(char) }
                consumed = utf8.distance(from: utf8.startIndex, to: last.samePosition(in: utf8) ?? last)
                return scanner.meals
            }
        }
    }

    /// Lecture caractère par caractère : pile des conteneurs, dernière clé, chaîne en cours.
    fileprivate struct Scanner {
        enum Container: Equatable {
            case object
            case array(key: String?)
        }

        var meals: [LiveMeal] = []
        private var stack: [Container] = []
        /// Rang du jour en cours dans « days » (-1 avant le premier).
        private var dayIndex = -1
        /// Repas en cours : champs lus avant son nom, puis rang dans `meals` une fois nommé.
        private var draftType: MealType?
        private var draftKcal: Double?
        private var draftTime: String?
        private var currentMeal: Int?
        private var number: String?
        private var lastKey: String?
        private var expectingValue = false
        private var string: String?
        private var escaped = false

        mutating func consume(_ char: Character) {
            if string != nil {
                consumeInString(char)
            } else {
                consumeStructure(char)
            }
        }

        private mutating func consumeInString(_ char: Character) {
            if escaped {
                string?.append(char)
                escaped = false
            } else if char == "\\" {
                escaped = true
            } else if char == "\"" {
                finishString()
            } else {
                string?.append(char)
            }
        }

        private mutating func finishString() {
            let value = string ?? ""
            string = nil
            guard expectingValue else {
                lastKey = value
                return
            }
            if inMeal {
                switch lastKey {
                case "name":
                    meals.append(LiveMeal(day: max(dayIndex, 0), type: draftType, name: value, kcal: draftKcal, time: draftTime))
                    currentMeal = meals.count - 1
                case "time":
                    if let currentMeal { meals[currentMeal].time = value } else { draftTime = value }
                case "type":
                    let type = MealType(rawValue: value)
                    if let currentMeal { meals[currentMeal].type = type } else { draftType = type }
                default: break
                }
            }
            expectingValue = false
        }

        private var inMeal: Bool { stack.suffix(2) == [.array(key: "meals"), .object] }

        private mutating func finishNumber() {
            guard let text = number else { return }
            number = nil
            guard inMeal, lastKey == "kcal", let value = Double(text) else { return }
            if let currentMeal { meals[currentMeal].kcal = value } else { draftKcal = value }
        }

        private mutating func consumeStructure(_ char: Character) {
            if expectingValue, char.isNumber || char == "." || char == "-" {
                number = (number ?? "") + String(char)
                return
            }
            finishNumber()
            switch char {
            case "\"": string = ""
            case ":": expectingValue = true
            case ",": expectingValue = false
            case "{": openObject()
            case "[": push(.array(key: lastKey))
            case "}", "]":
                if !stack.isEmpty { stack.removeLast() }
                expectingValue = false
            default: break
            }
        }

        /// Nouvel objet : jour suivant dans « days », repas vierge dans « meals ».
        private mutating func openObject() {
            if stack.last == .array(key: "days") { dayIndex += 1 }
            push(.object)
            if inMeal {
                draftType = nil
                draftKcal = nil
                draftTime = nil
                currentMeal = nil
            }
        }

        private mutating func push(_ container: Container) {
            stack.append(container)
            expectingValue = false
        }
    }
}
