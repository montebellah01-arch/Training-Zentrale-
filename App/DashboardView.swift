import Charts
import SwiftData
import SwiftUI

/// Oben Leistung, in der Mitte Schlaf und Erholung, unten Ernährung.
struct DashboardView: View {
    @EnvironmentObject private var sync: SyncEngine
    @Query(sort: \DayRecord.day) private var days: [DayRecord]
    @Query(sort: \Session.start) private var sessions: [Session]
    @AppStorage(Prefs.healthAsked) private var healthAsked = false

    private var today: DayRecord? { let k = DayRecord.key(.now); return days.last { $0.key == k } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !healthAsked { ConnectPanel() }
                    if let p = sync.problem { Text(p).font(.callout).foregroundStyle(.food) }
                    PerformancePanel(days: days, sessions: sessions)
                    RecoveryPanel(days: days, today: today)
                    NutritionPanel(today: today)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(.ground)
            .navigationTitle("Heute")
            .refreshable { await sync.sync() }
        }
    }
}

private struct ConnectPanel: View {
    @EnvironmentObject private var sync: SyncEngine
    var body: some View {
        Panel {
            Text("Mit Apple Health verbinden").font(.title3.bold())
            Text("Danach kommen Trainings, Puls, Schlaf und Ernährung von selbst in die App.").foregroundStyle(.secondary)
            Button("Verbinden") { Task { await sync.connect() } }.buttonStyle(.borderedProminent)
        }
    }
}

// MARK: Leistung

private struct Point: Identifiable { let day: Date; let value: Double; var id: Date { day } }

private struct PerformancePanel: View {
    enum Metric: String, CaseIterable { case active = "Aktiv", volume = "Kraft", km = "Ausdauer" }
    let days: [DayRecord], sessions: [Session]
    @State private var metric = Metric.active
    @State private var span = 30

    private var from: Date { Calendar.current.date(byAdding: .day, value: -span + 1, to: Calendar.current.startOfDay(for: .now)) ?? .now }
    private var recent: [Session] { sessions.filter { $0.start >= from && $0.end != nil } }

    private var points: [Point] {
        switch metric {
        case .active: return days.filter { $0.day >= from }.compactMap { d in d.activeKcal.map { Point(day: d.day, value: $0) } }
        case .volume: return perDay(recent.filter { $0.kind == .strength && $0.volume > 0 }) { $0.volume }
        case .km: return perDay(recent.filter { ($0.km ?? 0) > 0 }) { $0.km ?? 0 }
        }
    }
    private func perDay(_ list: [Session], _ value: (Session) -> Double) -> [Point] {
        Dictionary(grouping: list) { Calendar.current.startOfDay(for: $0.start) }
            .map { Point(day: $0.key, value: $0.value.reduce(0) { $0 + value($1) }) }.sorted { $0.day < $1.day }
    }
    private var unit: String { metric == .active ? "kcal" : metric == .volume ? "kg" : "km" }

    var body: some View {
        Panel {
            Text("Leistung").font(.title3.bold())
            HStack {
                Stat(title: "Trainings", value: "\(recent.count)")
                Stat(title: "Bewegt", value: recent.reduce(0) { $0 + $1.volume }.text() + " kg")
                Stat(title: "Strecke", value: recent.reduce(0) { $0 + ($1.km ?? 0) }.text(1) + " km")
            }
            Picker("Wert", selection: $metric) { ForEach(Metric.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            if points.isEmpty {
                Text("Noch keine Werte in diesem Zeitraum.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart(points) { p in
                    if metric == .active {
                        AreaMark(x: .value("Tag", p.day, unit: .day), y: .value(unit, p.value))
                            .foregroundStyle(LinearGradient(colors: [Color.accent.opacity(0.45), Color.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    }
                    LineMark(x: .value("Tag", p.day, unit: .day), y: .value(unit, p.value)).foregroundStyle(Color.accent).lineStyle(StrokeStyle(lineWidth: 2.5))
                    if metric != .active { PointMark(x: .value("Tag", p.day, unit: .day), y: .value(unit, p.value)).foregroundStyle(Color.accent) }
                }
                .chartYAxisLabel(unit)
                .frame(height: 180)
            }
            Picker("Zeitraum", selection: $span) { Text("14 Tage").tag(14); Text("30 Tage").tag(30); Text("90 Tage").tag(90) }.pickerStyle(.segmented)
        }
    }
}

// MARK: Schlaf und Erholung

private struct RecoveryPanel: View {
    let days: [DayRecord], today: DayRecord?
    private var trend: [Point] { days.suffix(30).compactMap { d in d.hrv.map { Point(day: d.day, value: $0) } } }

    var body: some View {
        Panel {
            Text("Schlaf und Erholung").font(.title3.bold())
            HStack(spacing: 18) {
                if let score = today?.recovery {
                    let r = Recovery(score: score)
                    Gauge(value: Double(score), in: 0...100) { Text("Erholung") } currentValueLabel: { Text("\(score)") }
                        .gaugeStyle(.accessoryCircularCapacity).tint(Color.calm).scaleEffect(1.25).frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.label).font(.headline)
                        Text(r.advice).font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Der Erholungsindex braucht mindestens 5 Tage mit HRV oder Ruhepuls von deiner Watch.").font(.callout).foregroundStyle(.secondary)
                }
            }
            if let s = today?.sleep { SleepBar(sleep: s) } else { Text("Für letzte Nacht gibt es noch keine Schlafdaten.").font(.callout).foregroundStyle(.secondary) }
            HStack {
                Stat(title: "HRV", value: today?.hrv.map { $0.text() + " ms" } ?? "–")
                Stat(title: "Ruhepuls", value: today?.restingHR.map { $0.text() } ?? "–")
                Stat(title: "Schlafziel", value: Prefs.sleepGoal.text(1) + " h")
            }
            if trend.count > 1 {
                Chart(trend) { LineMark(x: .value("Tag", $0.day, unit: .day), y: .value("HRV", $0.value)).foregroundStyle(Color.calm) }
                    .chartYScale(domain: .automatic(includesZero: false)).chartYAxisLabel("HRV in ms").frame(height: 110)
            }
        }
    }
}

private struct SleepBar: View {
    let sleep: SleepSummary
    private var parts: [(name: String, hours: Double, color: Color)] {
        [("Tief", sleep.deep, Color(red: 0.32, green: 0.38, blue: 0.86)), ("Kern", sleep.core, Color.calm),
         ("REM", sleep.rem, Color(red: 0.47, green: 0.84, blue: 0.93)), ("Schlaf", sleep.other, Color.calm), ("Wach", sleep.awake, Color.food)].filter { $0.hours > 0 }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sleep.asleep.hoursText + " geschlafen").font(.headline)
            GeometryReader { g in
                let total = max(0.01, parts.reduce(0) { $0 + $1.hours })
                HStack(spacing: 2) {
                    ForEach(parts, id: \.name) { p in p.color.frame(width: max(2, (g.size.width - 8) * p.hours / total)) }
                }
            }
            .frame(height: 16).clipShape(Capsule()).accessibilityHidden(true)
            ForEach(parts, id: \.name) { p in
                HStack { Circle().fill(p.color).frame(width: 9, height: 9); Text(p.name); Spacer(); Text(p.hours.hoursText).foregroundStyle(.secondary) }.font(.callout)
            }
        }
    }
}

// MARK: Ernährung

private struct NutritionPanel: View {
    @EnvironmentObject private var sync: SyncEngine
    @AppStorage(Prefs.kcal) private var kcal = 0.0
    @AppStorage(Prefs.protein) private var protein = 0.0
    @AppStorage(Prefs.carbs) private var carbs = 0.0
    @AppStorage(Prefs.fat) private var fat = 0.0
    @AppStorage(Prefs.water) private var water = 0.0
    @State private var waterFailed = false
    let today: DayRecord?

    private var goals: Goals { Goals(kcal: kcal, protein: protein, carbs: carbs, fat: fat, waterMl: water) }
    private var intake: Intake { today?.intake ?? Intake() }

    var body: some View {
        Panel {
            Text("Ernährung").font(.title3.bold())
            if !goals.isSet { Text("Leg in den Einstellungen deine Tagesziele fest, am besten dieselben wie in Yazio.").font(.callout).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text((intake.energy ?? 0).text()).font(.system(size: 40, weight: .bold)).fontWidth(.condensed)
                    Text(kcal > 0 ? "von \(kcal.text()) kcal" : "kcal").foregroundStyle(.secondary)
                }
                if kcal > 0 { ProgressView(value: min(1, (intake.energy ?? 0) / kcal)).tint(Color.food) }
            }
            HStack(alignment: .top, spacing: 14) {
                Macro(name: "Eiweiß", value: intake.protein, goal: protein)
                Macro(name: "Kohlenhydrate", value: intake.carbs, goal: carbs)
                Macro(name: "Fett", value: intake.fat, goal: fat)
            }
            HStack {
                Label(((intake.waterMl ?? 0) / 1000).text(2) + (water > 0 ? " von \((water / 1000).text(2)) l" : " l"), systemImage: "drop.fill")
                Spacer()
                Button("+ 250 ml") {
                    Task { do { try await HealthService.addWater(ml: 250); waterFailed = false; await sync.sync() } catch { waterFailed = true } }
                }.buttonStyle(.bordered)
            }
            if waterFailed { Text("Wasser wurde nicht gespeichert. Erlaube der App in Health das Schreiben von Wasser.").font(.footnote).foregroundStyle(.food) }
            TimelineView(.everyMinute) { t in
                if goals.isSet {
                    if EveningFeedback.isDue(t.date, calendar: .current) { FeedbackList(intake: intake, goals: goals) }
                    else { Text("Dein Tagesfeedback erscheint hier ab \(EveningFeedback.hour) Uhr.").font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
    }
}

private struct Macro: View {
    let name: String, value: Double?, goal: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text((value ?? 0).text() + " g").font(.headline)
            if goal > 0 { ProgressView(value: min(1, (value ?? 0) / goal)).tint(Color.food) }
            Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct FeedbackList: View {
    let intake: Intake, goals: Goals
    var body: some View {
        let lines = EveningFeedback.lines(intake, goals)
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text(EveningFeedback.headline(lines, intake, goals)).font(.headline)
            ForEach(lines) { l in
                Label {
                    VStack(alignment: .leading) { Text(l.title); Text(l.text).font(.footnote).foregroundStyle(.secondary) }
                } icon: {
                    Image(systemName: l.status == .good ? "checkmark.circle.fill" : l.status == .open ? "circle.dashed" : "arrow.up.circle")
                        .foregroundStyle(l.status == .good ? Color.good : Color.food)
                }
            }
        }
    }
}
