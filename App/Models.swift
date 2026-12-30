import Foundation
import SwiftData

@Model final class Plan {
    var name: String
    var created: Date
    var isActive: Bool
    @Relationship(deleteRule: .cascade, inverse: \PlanDay.plan) var days: [PlanDay] = []
    var sortedDays: [PlanDay] { days.sorted { $0.order < $1.order } }

    init(name: String, isActive: Bool = false) { self.name = name; self.created = .now; self.isActive = isActive }
}

@Model final class PlanDay {
    var name: String
    var order: Int
    var plan: Plan?
    @Relationship(deleteRule: .cascade, inverse: \PlanExercise.day) var exercises: [PlanExercise] = []
    var sortedExercises: [PlanExercise] { exercises.sorted { $0.order < $1.order } }

    init(name: String, order: Int) { self.name = name; self.order = order }
}

@Model final class PlanExercise {
    var name: String
    var order: Int
    var sets: Int
    var reps: String
    var rest: Int
    var targetKm: Double?
    var targetMinutes: Double?
    var isEndurance: Bool
    var day: PlanDay?

    init(name: String, order: Int, sets: Int = 3, reps: String = "8-12", rest: Int = 90, km: Double? = nil, minutes: Double? = nil, isEndurance: Bool = false) {
        self.name = name; self.order = order; self.sets = sets; self.reps = reps; self.rest = rest
        self.targetKm = km; self.targetMinutes = minutes; self.isEndurance = isEndurance
    }
}

/// Ein Training: selbst eingetragen, von der Watch übernommen oder beides.
@Model final class Session {
    var title: String
    var kindRaw: String
    var start: Date
    var end: Date?
    var km: Double?
    var note: String = ""
    // Werte aus HealthKit
    var workoutID: UUID?
    var isAuto: Bool = false
    var kcal: Double?
    var avgHR: Double?
    var maxHR: Double?
    @Relationship(deleteRule: .cascade, inverse: \SetLog.session) var sets: [SetLog] = []

    var kind: Kind { Kind(rawValue: kindRaw) ?? .strength }
    var minutes: Double { max(0, (end ?? .now).timeIntervalSince(start) / 60) }
    var volume: Double { sets.reduce(0) { $0 + $1.kg * Double($1.reps) } }
    var sortedSets: [SetLog] { sets.sorted { $0.order < $1.order } }

    init(title: String, kind: Kind, start: Date, end: Date? = nil, km: Double? = nil) {
        self.title = title; self.kindRaw = kind.rawValue; self.start = start; self.end = end; self.km = km
    }
}

@Model final class SetLog {
    var exercise: String
    var kg: Double
    var reps: Int
    var order: Int
    var date: Date
    var session: Session?

    init(exercise: String, kg: Double, reps: Int, order: Int, date: Date = .now) {
        self.exercise = exercise; self.kg = kg; self.reps = reps; self.order = order; self.date = date
    }
}

/// Tageswerte aus HealthKit, damit das Dashboard sofort und ohne neue Abfrage da ist.
@Model final class DayRecord {
    @Attribute(.unique) var key: String
    var day: Date
    var activeKcal: Double?
    var hrv: Double?
    var restingHR: Double?
    var sleepCore: Double?
    var sleepDeep: Double?
    var sleepREM: Double?
    var sleepOther: Double?
    var sleepAwake: Double?
    var kcalIn: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var waterMl: Double?
    var recovery: Int?

    init(day: Date) { self.day = day; self.key = DayRecord.key(day) }

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    var sleep: SleepSummary? {
        guard sleepCore != nil || sleepOther != nil else { return nil }
        return SleepSummary(core: sleepCore ?? 0, deep: sleepDeep ?? 0, rem: sleepREM ?? 0, other: sleepOther ?? 0, awake: sleepAwake ?? 0)
    }
    var intake: Intake { Intake(kcal: kcalIn, protein: protein, carbs: carbs, fat: fat, waterMl: waterMl) }
}

/// Einstellungen des Nutzers. Ziele starten leer, die App erfindet keine.
enum Prefs {
    static let kcal = "goalKcal", protein = "goalProtein", carbs = "goalCarbs", fat = "goalFat", water = "goalWater"
    static let sleep = "goalSleep", birthYear = "birthYear", healthAsked = "healthAsked", ignored = "ignoredWorkouts"

    static var goals: Goals {
        let d = UserDefaults.standard
        return Goals(kcal: d.double(forKey: kcal), protein: d.double(forKey: protein), carbs: d.double(forKey: carbs), fat: d.double(forKey: fat), waterMl: d.double(forKey: water))
    }
    static var sleepGoal: Double { let v = UserDefaults.standard.double(forKey: sleep); return v > 0 ? v : 8 }
    static var age: Int? {
        let y = UserDefaults.standard.integer(forKey: birthYear)
        return y > 1900 ? Calendar.current.component(.year, from: .now) - y : nil
    }
    static func ignore(_ id: UUID) {
        let list = UserDefaults.standard.stringArray(forKey: ignored) ?? []
        UserDefaults.standard.set(list + [id.uuidString], forKey: ignored)
    }
}
