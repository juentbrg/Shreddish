import ShreddishCore
import SwiftUI

/// Saisie du profil, partagée entre onboarding et édition.
struct ProfileDraft: Equatable {
    var sex: Sex = .male
    var birthDate: Date
    var height = ""
    var weight = ""
    /// Ancien niveau unique, conservé pour les profils d'avant la spec 002 (non affiché).
    var activity: ActivityLevel = .moderate
    var dailyActivity: DailyActivity = .sedentary { didSet { usesLegacyActivity = false } }
    var training: TrainingLoad = .defaultLoad { didSet { usesLegacyActivity = false } }
    var goal: Goal = .cut
    /// Profil d'avant la spec 002 dont l'activité n'a pas été retouchée : ancien facteur gardé (FR-104).
    private(set) var usesLegacyActivity = false

    /// Défaut : 30 ans à la date du jour.
    init(clock: any AppClock) {
        birthDate = clock.calendar.date(byAdding: .year, value: -30, to: clock.now) ?? clock.now
    }

    init(profile: Profile) {
        sex = profile.sex
        birthDate = profile.birthDate
        height = Format.number(profile.heightCm)
        weight = Format.number(profile.weightKg)
        activity = profile.activity
        dailyActivity = profile.dailyActivity ?? .sedentary
        training = profile.training ?? .defaultLoad
        goal = profile.goal
        usesLegacyActivity = profile.dailyActivity == nil
    }

    func input(clock: any AppClock) -> ProfileInput? {
        guard let height = Format.parse(height), let weight = Format.parse(weight) else { return nil }
        let age = clock.calendar.dateComponents([.year], from: birthDate, to: clock.now).year ?? 0
        return ProfileInput(
            sex: sex, age: age, heightCm: height, weightKg: weight, activity: activity, goal: goal,
            dailyActivity: usesLegacyActivity ? nil : dailyActivity, training: usesLegacyActivity ? nil : training
        )
    }

    /// Champs hors limites, dans l'ordre d'affichage.
    func fieldErrors(clock: any AppClock) -> [ProfileValidationError] {
        var errors: [ProfileValidationError] = []
        let age = clock.calendar.dateComponents([.year], from: birthDate, to: clock.now).year ?? 0
        if !NutritionCalculator.ageRange.contains(age) { errors.append(.ageOutOfRange) }
        if let value = Format.parse(height), !NutritionCalculator.heightRange.contains(value) { errors.append(.heightOutOfRange) }
        if let value = Format.parse(weight), !NutritionCalculator.weightRange.contains(value) { errors.append(.weightOutOfRange) }
        return errors
    }

    /// Message d'erreur de saisie, `nil` si le profil est valide.
    func validationMessage(clock: any AppClock) -> String? {
        guard let input = input(clock: clock) else {
            return height.isEmpty || weight.isEmpty ? nil : String(localized: "Taille et poids doivent être des nombres.")
        }
        do {
            try NutritionCalculator.validate(input)
            return nil
        } catch {
            return error.message
        }
    }

    func apply(to profile: Profile) {
        guard let height = Format.parse(height), let weight = Format.parse(weight) else { return }
        profile.sex = sex
        profile.birthDate = birthDate
        profile.heightCm = height
        profile.weightKg = weight
        profile.activity = activity
        if !usesLegacyActivity {
            profile.dailyActivity = dailyActivity
            profile.training = training
        }
        // Ajustement choisi pour l'ancien objectif : −30 % de sèche n'a pas de sens en maintien.
        if profile.goal != goal { profile.calorieAdjustment = nil }
        profile.goal = goal
    }
}

extension ProfileValidationError {
    var message: String {
        switch self {
        case .ageOutOfRange: String(localized: "Âge accepté : de 18 à 90 ans. L'app est réservée aux adultes.")
        case .heightOutOfRange: String(localized: "Taille acceptée : de 120 à 230 cm.")
        case .weightOutOfRange: String(localized: "Poids accepté : de 35 à 250 kg.")
        case .overrideOutOfRange(.proteinPerKg): String(localized: "Protéines : de 1,2 à 3 g par kg.")
        case .overrideOutOfRange(.fatPerKg): String(localized: "Lipides : de 0,6 à 1,5 g par kg.")
        case .overrideOutOfRange(.calorieAdjustment): String(localized: "Ajustement calorique : de −30 % à +20 %.")
        case .trainingOutOfRange: String(localized: "Entraînement : de 0 à 14 séances, de 15 à 240 minutes.")
        }
    }
}
