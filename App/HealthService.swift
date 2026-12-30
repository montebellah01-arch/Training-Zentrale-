import Foundation
import HealthKit

struct WorkoutInfo {
    var id: UUID, title: String, kind: Kind, start: Date, end: Date
    var km: Double?, kcal: Double?, avgHR: Double?, maxHR: Double?
}

/// Alle Zugriffe auf Apple Health.
enum HealthService {
    static let store = HKHealthStore()
    static let bpm = HKUnit.count().unitDivided(by: .minute())

    private static let quantityIDs: [HKQuantityTypeIdentifier] = [
        .activeEnergyBurned, .heartRate, .restingHeartRate, .heartRateVariabilitySDNN,
        .dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal, .dietaryWater,
        .distanceWalkingRunning, .distanceCycling, .distanceSwimming
    ]
    static var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for id in quantityIDs { types.insert(HKQuantityType(id)) }
        types.insert(HKCategoryType(.sleepAnalysis))
        types.insert(HKObjectType.workoutType())
        return types
    }
    /// Bei diesen Daten weckt HealthKit die App im Hintergrund.
    static var observedTypes: [HKSampleType] {
        let ids: [HKQuantityTypeIdentifier] = [.activeEnergyBurned, .restingHeartRate, .heartRateVariabilitySDNN, .dietaryEnergyConsumed, .dietaryProtein, .dietaryWater]
        var types: [HKSampleType] = ids.map { HKQuantityType($0) }
        types.append(HKCategoryType(.sleepAnalysis))
        types.append(HKObjectType.workoutType())
        return types
    }

    static func requestAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try await store.requestAuthorization(toShare: [HKQuantityType(.dietaryWater)], read: readTypes)
    }

    /// Tageswerte je Tag: Summe oder Durchschnitt. Wirft, wenn das iPhone gesperrt ist.
    static func daily(_ id: HKQuantityTypeIdentifier, unit: HKUnit, sum: Bool, from: Date) async throws -> [String: Double] {
        let samples = HKSamplePredicate.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: from, end: nil))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: samples, options: sum ? .cumulativeSum : .discreteAverage,
            anchorDate: Calendar.current.startOfDay(for: from), intervalComponents: DateComponents(day: 1))
        var out: [String: Double] = [:]
        for s in try await query.result(for: store).statistics() {
            if let q = sum ? s.sumQuantity() : s.averageQuantity() { out[DayRecord.key(s.startDate)] = q.doubleValue(for: unit) }
        }
        return out
    }

    static func sleep(from: Date) async throws -> [String: SleepSummary] {
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let pieces = try await query.result(for: store).compactMap { s -> SleepPiece? in
            guard let v = HKCategoryValueSleepAnalysis(rawValue: s.value) else { return nil }
            let stage: SleepStage
            switch v {
            case .inBed: stage = .inBed
            case .awake: stage = .awake
            case .asleepCore: stage = .core
            case .asleepDeep: stage = .deep
            case .asleepREM: stage = .rem
            default: stage = .asleep
            }
            return SleepPiece(stage: stage, start: s.startDate, end: s.endDate, source: s.sourceRevision.source.bundleIdentifier)
        }
        return Dictionary(grouping: pieces) { DayRecord.key(Sleep.day(for: $0.end, calendar: .current)) }.compactMapValues(Sleep.summary)
    }

    static func workouts(from: Date) async throws -> [WorkoutInfo] {
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: from, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store).map(info)
    }

    private static func info(_ w: HKWorkout) -> WorkoutInfo {
        let (title, kind) = name(w.workoutActivityType)
        let meters = [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming]
            .compactMap { w.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }.max()
        let hr = w.statistics(for: HKQuantityType(.heartRate))
        return WorkoutInfo(
            id: w.uuid, title: title, kind: kind, start: w.startDate, end: w.endDate,
            km: kind == .endurance ? meters.map { $0 / 1000 } : nil,
            kcal: w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
            avgHR: hr?.averageQuantity()?.doubleValue(for: bpm), maxHR: hr?.maximumQuantity()?.doubleValue(for: bpm))
    }

    private static func name(_ t: HKWorkoutActivityType) -> (String, Kind) {
        switch t {
        case .traditionalStrengthTraining, .functionalStrengthTraining: ("Krafttraining", .strength)
        case .coreTraining: ("Rumpftraining", .strength)
        case .running: ("Laufen", .endurance)
        case .cycling: ("Radfahren", .endurance)
        case .walking: ("Gehen", .endurance)
        case .hiking: ("Wandern", .endurance)
        case .swimming: ("Schwimmen", .endurance)
        case .rowing: ("Rudern", .endurance)
        case .elliptical: ("Crosstrainer", .endurance)
        case .stairClimbing: ("Stepper", .endurance)
        case .highIntensityIntervalTraining: ("Intervalltraining", .endurance)
        case .soccer: ("Fußball", .endurance)
        default: ("Training", .endurance)
        }
    }

    static func addWater(ml: Double) async throws {
        let type = HKQuantityType(.dietaryWater)
        try await store.save(HKQuantitySample(type: type, quantity: HKQuantity(unit: .literUnit(with: .milli), doubleValue: ml), start: .now, end: .now))
    }
}
