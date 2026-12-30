import Foundation
import HealthKit
import SwiftData

/// Gleicht HealthKit mit der App ab: beim Öffnen und im Hintergrund, sobald neue Daten ankommen.
@MainActor final class SyncEngine: ObservableObject {
    static let shared = SyncEngine()
    static let container: ModelContainer = {
        do { return try ModelContainer(for: Plan.self, Session.self, DayRecord.self) }
        catch { fatalError("Datenbank konnte nicht geöffnet werden: \(error)") }
    }()

    @Published private(set) var lastSync: Date?
    @Published private(set) var problem: String?
    private var running: Task<Void, Never>?
    private var again = false
    private var observing = false
    private var context: ModelContext { Self.container.mainContext }

    /// Muss bei jedem App-Start laufen, auch wenn iOS die App im Hintergrund weckt.
    func startObserving() {
        guard !observing, HKHealthStore.isHealthDataAvailable(), UserDefaults.standard.bool(forKey: Prefs.healthAsked) else { return }
        observing = true
        for type in HealthService.observedTypes {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, done, error in
                guard error == nil else { done(); return }
                Task { @MainActor in
                    await SyncEngine.shared.sync()
                    done() // ohne diese Rückmeldung stellt iOS die Hintergrund-Updates ein
                }
            }
            HealthService.store.execute(query)
            HealthService.store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
        }
    }

    func connect() async {
        do {
            try await HealthService.requestAccess()
            UserDefaults.standard.set(true, forKey: Prefs.healthAsked)
            startObserving()
            await sync()
        } catch { problem = "Apple Health konnte nicht verbunden werden." }
    }

    func sync() async {
        guard UserDefaults.standard.bool(forKey: Prefs.healthAsked) else { return }
        if let running { again = true; await running.value; return }
        let task = Task { @MainActor in
            repeat { self.again = false; await self.run() } while self.again
            self.running = nil
        }
        running = task
        await task.value
    }

    private func run() async {
        let cal = Calendar.current, today = cal.startOfDay(for: .now)
        let from = cal.date(byAdding: .day, value: -90, to: today) ?? today
        // Schlägt eine Abfrage fehl (z. B. iPhone gesperrt), bleiben die alten Werte stehen.
        async let active = try? HealthService.daily(.activeEnergyBurned, unit: .kilocalorie(), sum: true, from: from)
        async let hrv = try? HealthService.daily(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), sum: false, from: from)
        async let rhr = try? HealthService.daily(.restingHeartRate, unit: HealthService.bpm, sum: false, from: from)
        async let kcal = try? HealthService.daily(.dietaryEnergyConsumed, unit: .kilocalorie(), sum: true, from: from)
        async let protein = try? HealthService.daily(.dietaryProtein, unit: .gram(), sum: true, from: from)
        async let carbs = try? HealthService.daily(.dietaryCarbohydrates, unit: .gram(), sum: true, from: from)
        async let fat = try? HealthService.daily(.dietaryFatTotal, unit: .gram(), sum: true, from: from)
        async let water = try? HealthService.daily(.dietaryWater, unit: .literUnit(with: .milli), sum: true, from: from)
        async let sleep = try? HealthService.sleep(from: from)
        async let workouts = try? HealthService.workouts(from: from)

        let maps: [(ReferenceWritableKeyPath<DayRecord, Double?>, [String: Double]?)] = [
            (\.activeKcal, await active), (\.hrv, await hrv), (\.restingHR, await rhr), (\.kcalIn, await kcal), (\.protein, await protein),
            (\.carbs, await carbs), (\.fat, await fat), (\.waterMl, await water)
        ]
        let nights = await sleep, found = await workouts

        do {
            var records = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<DayRecord>()).map { ($0.key, $0) })
            var days: [DayRecord] = []
            for i in 0...90 {
                guard let d = cal.date(byAdding: .day, value: i, to: from) else { continue }
                let key = DayRecord.key(d)
                let r = records[key] ?? { let n = DayRecord(day: d); context.insert(n); records[key] = n; return n }()
                for (path, map) in maps { if let map { r[keyPath: path] = map[key] } }
                if let nights {
                    let n = nights[key]
                    r.sleepCore = n?.core; r.sleepDeep = n?.deep; r.sleepREM = n?.rem; r.sleepOther = n?.other; r.sleepAwake = n?.awake
                }
                days.append(r)
            }
            for (i, r) in days.enumerated() {
                let base = days[max(0, i - 30)..<i]
                r.recovery = Recovery.compute(hrv: r.hrv, hrvBase: base.compactMap(\.hrv), rhr: r.restingHR, rhrBase: base.compactMap(\.restingHR),
                                              sleep: r.sleep?.asleep, sleepGoal: Prefs.sleepGoal)?.score
            }
            if let found { try assign(found) }
            try context.save()
            if found != nil { lastSync = .now; problem = nil }
        } catch { problem = "Der Abgleich hat nicht geklappt. Er wird beim nächsten Öffnen wiederholt." }
    }

    /// Ordnet jedes Watch-Training dem passenden eigenen Eintrag zu oder legt eines an.
    private func assign(_ workouts: [WorkoutInfo]) throws {
        let ignored = Set(UserDefaults.standard.stringArray(forKey: Prefs.ignored) ?? [])
        var sessions = try context.fetch(FetchDescriptor<Session>())
        for w in workouts where !ignored.contains(w.id.uuidString) {
            let linked = sessions.first { $0.workoutID == w.id }
            var target = linked
            if linked == nil || linked?.isAuto == true {
                let free = sessions.filter { $0.workoutID == nil }
                let slot = TimeSlot(start: w.start, end: w.end, kind: w.kind)
                if let i = Matcher.best(for: slot, in: free.map { TimeSlot(start: $0.start, end: $0.end ?? .now, kind: $0.kind) }) {
                    target = free[i]
                    if let old = linked { context.delete(old); sessions.removeAll { $0 === old } }
                }
            }
            let s = target ?? {
                let n = Session(title: w.title, kind: w.kind, start: w.start, end: w.end)
                n.isAuto = true; context.insert(n); sessions.append(n); return n
            }()
            s.workoutID = w.id; s.kcal = w.kcal; s.avgHR = w.avgHR; s.maxHR = w.maxHR
            if s.kind == .endurance, s.km == nil || s.isAuto { s.km = w.km }
        }
    }
}

// MARK: Pläne und alte Daten übernehmen

@MainActor enum Importer {
    static func activate(_ plan: Plan, in context: ModelContext) {
        for p in (try? context.fetch(FetchDescriptor<Plan>())) ?? [] { p.isActive = p === plan }
    }

    @discardableResult static func save(_ parsed: ParsedPlan, in context: ModelContext) -> Plan {
        let plan = Plan(name: parsed.name)
        context.insert(plan)
        for (i, d) in parsed.days.enumerated() {
            let day = PlanDay(name: d.name, order: i)
            plan.days.append(day)
            for (j, e) in d.exercises.enumerated() {
                day.exercises.append(PlanExercise(name: e.name, order: j, sets: e.sets, reps: e.reps, rest: e.rest, km: e.km, minutes: e.minutes, isEndurance: e.isEndurance))
            }
        }
        return plan
    }

    /// Übernimmt Pläne, Kraftwerte und selbst eingetragene Ausdauer. Watch-Trainings kommen direkt aus Health.
    static func restore(_ b: WebBackup, in context: ModelContext) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
        var plans = 0, trainings = 0
        let known = Set(((try? context.fetch(FetchDescriptor<Session>())) ?? []).map { $0.title + DayRecord.key($0.start) })
        let names = Set(((try? context.fetch(FetchDescriptor<Plan>())) ?? []).map(\.name))
        for p in (b.plans ?? [:]).values where !names.contains(p.name) {
            let days = p.days.map { d in ParsedDay(name: d.name, exercises: d.ex.map { ParsedExercise(name: $0.name, sets: $0.sets ?? 3, reps: $0.reps ?? "8-12", rest: $0.rest ?? 90) }) }
            let plan = save(ParsedPlan(name: p.name, days: days), in: context)
            if p.active == true { activate(plan, in: context) }
            plans += 1
        }
        for (_, logs) in Dictionary(grouping: (b.logs ?? [:]).values, by: { $0.date + ($0.day ?? "") }) {
            guard let first = logs.first, let start = f.date(from: first.date + " 12:00") else { continue }
            let title = first.day ?? "Training"
            if known.contains(title + DayRecord.key(start)) { continue }
            let s = Session(title: title, kind: .strength, start: start, end: start.addingTimeInterval(3600))
            context.insert(s)
            var n = 0
            for l in logs.sorted(by: { $0.name < $1.name }) { for x in l.sets { s.sets.append(SetLog(exercise: l.name, kg: x.kg, reps: x.reps, order: n, date: start)); n += 1 } }
            trainings += 1
        }
        for c in (b.cardio ?? [:]).values where c.src == nil {
            guard let start = f.date(from: c.date + " 12:00"), !known.contains(c.type + DayRecord.key(start)) else { continue }
            let s = Session(title: c.type, kind: .endurance, start: start, end: start.addingTimeInterval(c.min * 60), km: c.km)
            s.avgHR = c.hr; context.insert(s); trainings += 1
        }
        try? context.save()
        return "\(plans) Pläne und \(trainings) Trainings übernommen."
    }
}
