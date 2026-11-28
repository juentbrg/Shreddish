import Foundation

/// Plats lus au fil de la réponse de l'IA (spec 017, FR-1717) : la semaine apparaît pendant la génération.
/// Repas lu dans le flux de la semaine (spec 017, FR-1717) : jour (rang dans « days »), moment, kcal annoncées.
public struct LiveMeal: Equatable, Sendable {
    public var day: Int
    public var type: MealType?
    public var name: String
    public var kcal: Double?

    public init(day: Int, type: MealType?, name: String, kcal: Double?) {
        self.day = day
        self.type = type
        self.name = name
        self.kcal = kcal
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

    /// Lecture caractère par caractère : pile des conteneurs, dernière clé, chaîne en cours.
    private struct Scanner {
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
                    meals.append(LiveMeal(day: max(dayIndex, 0), type: draftType, name: value, kcal: draftKcal))
                    currentMeal = meals.count - 1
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
            case "{":
                if stack.last == .array(key: "days") { dayIndex += 1 }
                push(.object)
                if inMeal {
                    draftType = nil
                    draftKcal = nil
                    currentMeal = nil
                }
            case "[": push(.array(key: lastKey))
            case "}", "]":
                if !stack.isEmpty { stack.removeLast() }
                expectingValue = false
            default: break
            }
        }

        private mutating func push(_ container: Container) {
            stack.append(container)
            expectingValue = false
        }
    }
}
