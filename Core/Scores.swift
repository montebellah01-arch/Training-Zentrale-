import Foundation

func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, x)) }

enum Strength {
    /// Geschätztes Maximalgewicht nach Epley. Ohne Gewicht zählen die Wiederholungen.
    static func oneRM(kg: Double, reps: Int) -> Double { kg > 0 ? kg * (1 + Double(reps) / 30) : Double(reps) }
}

enum Intensity: Int, CaseIterable {
    case veryEasy = 1, easy, medium, hard, veryHard
    var label: String { ["Sehr locker", "Locker", "Mittel", "Intensiv", "Sehr intensiv"][rawValue - 1] }
    static func from(avgHR: Double, maxHR: Double) -> Intensity {
        switch avgHR / maxHR { case ..<0.6: .veryEasy; case ..<0.7: .easy; case ..<0.8: .medium; case ..<0.9: .hard; default: .veryHard }
    }
    /// Schätzung nach Tanaka: 208 − 0,7 × Alter
    static func estimatedMaxHR(age: Int?) -> Double { age.map { 208 - 0.7 * Double($0) } ?? 190 }
}

enum Rating {
    /// 1 bis 10 aus Dauer mal Intensität
    static func points(minutes: Double, intensity: Intensity) -> Int {
        Int(clamp((sqrt(max(0, minutes) * Double(intensity.rawValue)) * 0.62).rounded(), 1, 10))
    }
}

// MARK: Zuordnung Watch-Training zu eigenem Eintrag

enum Kind: String, Codable, CaseIterable { case strength, endurance }

struct TimeSlot { var start: Date; var end: Date; var kind: Kind }

enum Matcher {
    /// Bester eigener Eintrag zum Watch-Training: gleiche Art, dann größte Überschneidung,
    /// sonst Start höchstens 45 Minuten auseinander.
    static func best(for w: TimeSlot, in slots: [TimeSlot]) -> Int? {
        var hit: (index: Int, score: Double)?
        for (i, s) in slots.enumerated() where s.kind == w.kind {
            let overlap = min(s.end, w.end).timeIntervalSince(max(s.start, w.start))
            let gap = abs(s.start.timeIntervalSince(w.start))
            let score: Double
            if overlap > 0 { score = 1e6 + overlap } else if gap <= 45 * 60 { score = 1e4 - gap } else { continue }
            if score > (hit?.score ?? 0) { hit = (i, score) }
        }
        return hit?.index
    }
}

// MARK: Schlaf

enum SleepStage: String, Codable { case inBed, asleep, core, deep, rem, awake }

struct SleepPiece { var stage: SleepStage; var start: Date; var end: Date; var source: String }

struct SleepSummary: Equatable {
    var core = 0.0, deep = 0.0, rem = 0.0, other = 0.0, awake = 0.0   // Stunden
    var asleep: Double { core + deep + rem + other }
}

enum Sleep {
    /// Nimmt nur die Quelle mit dem meisten erfassten Schlaf, damit Watch und andere Apps nicht doppelt zählen.
    static func summary(_ pieces: [SleepPiece]) -> SleepSummary? {
        Dictionary(grouping: pieces, by: \.source).values.map(one).filter { $0.asleep > 0 }.max { $0.asleep < $1.asleep }
    }
    private static func one(_ p: [SleepPiece]) -> SleepSummary {
        func hours(_ s: SleepStage) -> Double {
            var total = 0.0, end = Date.distantPast
            for x in p.filter({ $0.stage == s }).sorted(by: { $0.start < $1.start }) where x.end > end {
                total += x.end.timeIntervalSince(max(x.start, end)); end = x.end
            }
            return total / 3600
        }
        return SleepSummary(core: hours(.core), deep: hours(.deep), rem: hours(.rem), other: hours(.asleep), awake: hours(.awake))
    }
    /// Eine Nacht gehört zu dem Tag, an dem man aufwacht. Ab 18 Uhr zählt es zum nächsten Tag.
    static func day(for end: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: end.addingTimeInterval(6 * 3600))
    }
}

// MARK: Erholungsindex

struct Recovery: Equatable {
    var score: Int
    var label: String { score >= 75 ? "Gut erholt" : score >= 50 ? "Teilweise erholt" : "Wenig erholt" }
    var advice: String {
        score >= 75 ? "Heute passt ein forderndes Training." : score >= 50 ? "Trainiere normal, aber nicht am Limit." : "Heute lieber locker oder Pause."
    }

    /// Eigener Index von 0 bis 100. Apple Health liefert keinen fertigen Wert.
    /// 50 % HRV, 25 % Ruhepuls (beide gegen den eigenen Schnitt), 25 % Schlaf gegen das Ziel.
    static func compute(hrv: Double?, hrvBase: [Double], rhr: Double?, rhrBase: [Double], sleep: Double?, sleepGoal: Double) -> Recovery? {
        var sum = 0.0, weight = 0.0
        func mean(_ a: [Double]) -> Double? { a.count >= 5 ? a.reduce(0, +) / Double(a.count) : nil }
        if let x = hrv, let m = mean(hrvBase), m > 0 { sum += 0.5 * clamp(75 + (x / m - 1) * 150, 0, 100); weight += 0.5 }
        if let x = rhr, let m = mean(rhrBase), m > 0 { sum += 0.25 * clamp(75 - (x / m - 1) * 400, 0, 100); weight += 0.25 }
        guard weight > 0 else { return nil }
        if let s = sleep, sleepGoal > 0 { sum += 0.25 * clamp(s / sleepGoal * 100, 0, 100); weight += 0.25 }
        return Recovery(score: Int((sum / weight).rounded()))
    }
}

// MARK: Ernährung

struct Goals: Equatable {
    var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0, waterMl = 0.0
    var isSet: Bool { kcal + protein + carbs + fat + waterMl > 0 }
}
struct Intake: Equatable {
    var kcal: Double?, protein: Double?, carbs: Double?, fat: Double?, waterMl: Double?
    /// Schreibt die Ernährungs-App nur Makros, werden die Kalorien daraus berechnet.
    var energy: Double? {
        if let kcal, kcal > 0 { return kcal }
        guard protein != nil || carbs != nil || fat != nil else { return nil }
        return (protein ?? 0) * 4 + (carbs ?? 0) * 4 + (fat ?? 0) * 9
    }
}
struct FeedbackLine: Equatable, Identifiable {
    enum Status { case good, open, over }
    var title: String, text: String, status: Status
    var id: String { title }
}

enum EveningFeedback {
    static let hour = 19
    static func isDue(_ now: Date, calendar: Calendar) -> Bool { calendar.component(.hour, from: now) >= hour }

    static func lines(_ i: Intake, _ g: Goals) -> [FeedbackLine] {
        var out: [FeedbackLine] = []
        func n(_ x: Double) -> String { String(Int(x.rounded())) }
        func add(_ t: String, _ v: Double?, _ goal: Double, _ unit: String, upper: Bool) {
            guard goal > 0 else { return }
            guard let v, v > 0 else { out.append(.init(title: t, text: "Noch nichts erfasst", status: .open)); return }
            let q = v / goal, base = "\(n(v)) von \(n(goal)) \(unit)"
            if q < 0.9 { out.append(.init(title: t, text: "\(base), es fehlen \(n(goal - v)) \(unit)", status: .open)) }
            else if upper && q > 1.1 { out.append(.init(title: t, text: "\(base), \(n(v - goal)) \(unit) mehr als geplant", status: .over)) }
            else { out.append(.init(title: t, text: "\(base), Ziel erreicht", status: .good)) }
        }
        add("Kalorien", i.energy, g.kcal, "kcal", upper: true)
        add("Eiweiß", i.protein, g.protein, "g", upper: false)
        add("Kohlenhydrate", i.carbs, g.carbs, "g", upper: true)
        add("Fett", i.fat, g.fat, "g", upper: true)
        add("Wasser", i.waterMl, g.waterMl, "ml", upper: false)
        return out
    }

    static func headline(_ l: [FeedbackLine], _ i: Intake, _ g: Goals) -> String {
        if l.isEmpty { return "Leg zuerst deine Ziele fest." }
        if let e = i.energy, g.kcal > 0, e < g.kcal * 0.5 { return "Bisher ist wenig erfasst. Fehlt noch eine Mahlzeit?" }
        let good = l.filter { $0.status == .good }.count
        return good == l.count ? "Alle Ziele erreicht." : "\(good) von \(l.count) Zielen erreicht."
    }
}
