import Foundation

struct ParsedExercise: Equatable {
    var name: String
    var sets = 3
    var reps = "8-12"
    var rest = 90
    var km: Double?
    var minutes: Double?
    var isEndurance: Bool { km != nil || minutes != nil }
}
struct ParsedDay: Equatable { var name: String; var exercises: [ParsedExercise] = [] }
struct ParsedPlan: Equatable { var name: String; var days: [ParsedDay] = [] }

/// Liest Pläne aus Text, wie er aus TXT, CSV, PDF oder einem Foto kommt.
enum PlanParser {
    static func parse(_ text: String, fallbackName: String = "Mein Plan") -> ParsedPlan {
        var plan = ParsedPlan(name: fallbackName)
        var pendingHeading: String?
        func add(_ e: ParsedExercise) {
            if let h = pendingHeading { plan.days.append(ParsedDay(name: h)); pendingHeading = nil }
            if plan.days.isEmpty { plan.days.append(ParsedDay(name: "Tag 1")) }
            plan.days[plan.days.count - 1].exercises.append(e)
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = clean(raw)
            if line.isEmpty { continue }
            if let g = match(line, #"^plan\s*:\s*(.+)$"#) { plan.name = g[0]; continue }
            if let g = match(line, #"^tag\s*:\s*(.+)$"#) { pendingHeading = g[0]; continue }
            // Steht direkt hinter dem Namen eine Strecke oder Zeit, ist es Ausdauer („Dauerlauf 5,5 km“)
            let enduranceFirst = match(line, #"^\p{L}[^\d]*\d+(?:[.,]\d+)?\s*(?:km|min)"#) != nil
            if let e = enduranceFirst ? endurance(line) : (strength(line) ?? endurance(line)) { add(e); continue }
            // Tabellenköpfe überspringen, kurze Zeilen ohne Sätze sind Tagesnamen
            if match(line, #"(wiederholung|sätze|übung)"#) != nil { continue }
            if line.count < 60 { pendingHeading = line.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) }
        }
        return plan
    }

    private static func strength(_ l: String) -> ParsedExercise? {
        guard let g = match(l, #"^(\p{L}[^\d]*?)[\s:,;–-]*(\d{1,2})\s*(?:x|×|\*|sätze(?:\s+(?:à|mit))?|;|,)\s*(\d{1,3}(?:\s*[-–]\s*\d{1,3})?)"#),
              let sets = Int(g[1]) else { return nil }
        var e = ParsedExercise(name: name(g[0]))
        e.sets = min(12, max(1, sets))
        e.reps = g[2].replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "–", with: "-")
        if let r = match(l, #"(\d{2,3})\s*(?:s|sek|sekunden)\b"#), let s = Int(r[0]) { e.rest = min(900, s) }
        return e
    }

    private static func endurance(_ l: String) -> ParsedExercise? {
        let km = match(l, #"(\d+(?:[.,]\d+)?)\s*km\b"#).flatMap { number($0[0]) }
        let min = match(l, #"(\d+(?:[.,]\d+)?)\s*min"#).flatMap { number($0[0]) }
        guard km != nil || min != nil, let g = match(l, #"^(\p{L}[^\d]*)"#) else { return nil }
        return ParsedExercise(name: name(g[0]), sets: 1, reps: "", rest: 0, km: km, minutes: min)
    }

    private static func name(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " :,;-–")) }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"^[\s\-*•|]+|^\s*\d{1,2}[.)]\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "|", with: " ").replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces)
    }

    static func number(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<max(1, m.numberOfRanges)).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }
}

/// Sicherung aus der bisherigen Web-App („Sicherung kopieren“ im Profil).
struct WebBackup: Decodable {
    struct Ex: Decodable { var name: String; var sets: Int?; var reps: String?; var rest: Int? }
    struct Day: Decodable { var name: String; var ex: [Ex] }
    struct Plan: Decodable { var name: String; var active: Bool?; var days: [Day] }
    struct SetEntry: Decodable { var kg: Double; var reps: Int }
    struct Log: Decodable { var date: String; var name: String; var day: String?; var sets: [SetEntry] }
    struct Cardio: Decodable { var date: String; var type: String; var km: Double?; var min: Double; var hr: Double?; var src: String? }
    var plans: [String: Plan]?
    var logs: [String: Log]?
    var cardio: [String: Cardio]?

    static func decode(_ text: String) -> WebBackup? {
        guard let b = try? JSONDecoder().decode(WebBackup.self, from: Data(text.utf8)),
              b.plans != nil || b.logs != nil || b.cardio != nil else { return nil }
        return b
    }
}
