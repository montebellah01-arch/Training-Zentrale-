import XCTest
#if canImport(Core)
@testable import Core
#else
@testable import TrainingsZentrale
#endif

final class CoreTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_798_600_000)
    func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }

    func testPlanWithDays() {
        let p = PlanParser.parse("Plan: Winter\n\nTag: Oberkörper\n- Bankdrücken 3x8-10, 120 s\n2. Rudern 4 Sätze à 8 – 12\nTag: Laufen\nDauerlauf 5,5 km 30 min")
        XCTAssertEqual(p.name, "Winter")
        XCTAssertEqual(p.days.map(\.name), ["Oberkörper", "Laufen"])
        XCTAssertEqual(p.days[0].exercises, [ParsedExercise(name: "Bankdrücken", sets: 3, reps: "8-10", rest: 120), ParsedExercise(name: "Rudern", sets: 4, reps: "8-12")])
        XCTAssertEqual(p.days[1].exercises[0].km, 5.5)
        XCTAssertEqual(p.days[1].exercises[0].minutes, 30)
    }
    func testPlanFromCSVAndFreeHeadings() {
        let p = PlanParser.parse("Übung;Sätze;Wiederholungen\nPush\nBankdrücken;4;6-10\nT-Bar-Rudern;3;10\nPull\n| Klimmzüge | 3 | x 8 |\nLatzug 3 x 12")
        XCTAssertEqual(p.days.map(\.name), ["Push", "Pull"])
        XCTAssertEqual(p.days[0].exercises.map(\.name), ["Bankdrücken", "T-Bar-Rudern"])
        XCTAssertEqual(p.days[1].exercises.last?.reps, "12")
    }
    func testEmptyPlan() { XCTAssertTrue(PlanParser.parse("Hallo\n\n").days.isEmpty) }

    func testWebBackup() {
        let b = WebBackup.decode(#"{"plans":{"p1":{"name":"A","active":true,"days":[{"name":"T","ex":[{"name":"Dips","sets":3,"reps":"8","rest":60,"m":"Brust"}]}]}},"logs":{"x":{"date":"2026-12-29","key":"dips","name":"Dips","day":"T","sets":[{"kg":0,"reps":9}]}},"cardio":{},"body":{}}"#)
        XCTAssertEqual(b?.plans?["p1"]?.days[0].ex[0].name, "Dips")
        XCTAssertEqual(b?.logs?["x"]?.sets[0].reps, 9)
        XCTAssertNil(WebBackup.decode("{}")); XCTAssertNil(WebBackup.decode("quatsch"))
    }

    func testMatcher() {
        let w = TimeSlot(start: at(0), end: at(60), kind: .strength)
        let s = [TimeSlot(start: at(5), end: at(55), kind: .endurance), TimeSlot(start: at(-100), end: at(5), kind: .strength),
                 TimeSlot(start: at(10), end: at(58), kind: .strength)]
        XCTAssertEqual(Matcher.best(for: w, in: s), 2)
        XCTAssertEqual(Matcher.best(for: w, in: [TimeSlot(start: at(-40), end: at(-1), kind: .strength)]), 0)
        XCTAssertNil(Matcher.best(for: w, in: [TimeSlot(start: at(200), end: at(260), kind: .strength)]))
    }

    func testSleepUsesOneSourceAndMergesOverlap() {
        let s = Sleep.summary([
            .init(stage: .core, start: at(0), end: at(120), source: "Watch"), .init(stage: .core, start: at(60), end: at(180), source: "Watch"),
            .init(stage: .deep, start: at(180), end: at(240), source: "Watch"), .init(stage: .awake, start: at(240), end: at(270), source: "Watch"),
            .init(stage: .asleep, start: at(0), end: at(200), source: "Andere"), .init(stage: .inBed, start: at(0), end: at(900), source: "iPhone")])
        XCTAssertEqual(s?.core, 3); XCTAssertEqual(s?.deep, 1); XCTAssertEqual(s?.awake, 0.5); XCTAssertEqual(s?.asleep, 4)
        XCTAssertNil(Sleep.summary([.init(stage: .inBed, start: at(0), end: at(60), source: "a")]))
    }
    func testSleepDay() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func d(_ day: Int, _ h: Int) -> Date { c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h))! }
        XCTAssertEqual(Sleep.day(for: d(29, 23), calendar: c), d(30, 0))
        XCTAssertEqual(Sleep.day(for: d(30, 7), calendar: c), d(30, 0))
    }

    func testRecovery() {
        let base = [50.0, 50, 50, 50, 50], r = [55.0, 55, 55, 55, 55]
        XCTAssertEqual(Recovery.compute(hrv: 50, hrvBase: base, rhr: 55, rhrBase: r, sleep: 8, sleepGoal: 8)?.score, 81)
        XCTAssertLessThan(Recovery.compute(hrv: 35, hrvBase: base, rhr: 61, rhrBase: r, sleep: 5, sleepGoal: 8)!.score, 50)
        XCTAssertNil(Recovery.compute(hrv: 50, hrvBase: [50], rhr: nil, rhrBase: [], sleep: 8, sleepGoal: 8))
    }

    func testRating() {
        XCTAssertEqual(Rating.points(minutes: 30, intensity: .medium), 6)
        XCTAssertEqual(Rating.points(minutes: 60, intensity: .hard), 10)
        XCTAssertEqual(Rating.points(minutes: 0, intensity: .veryEasy), 1)
        XCTAssertEqual(Intensity.from(avgHR: 152, maxHR: 190), .hard)
        XCTAssertEqual(Strength.oneRM(kg: 60, reps: 10), 80)
    }

    func testFeedback() {
        let g = Goals(kcal: 2000, protein: 150, carbs: 0, fat: 70, waterMl: 2500)
        let i = Intake(kcal: nil, protein: 150, carbs: 200, fat: 80, waterMl: nil)
        XCTAssertEqual(i.energy, 2120)
        let l = EveningFeedback.lines(i, g)
        XCTAssertEqual(l.map(\.status), [.good, .good, .over, .open])
        XCTAssertEqual(l[2].text, "80 von 70 g, 10 g mehr als geplant")
        XCTAssertEqual(EveningFeedback.headline(l, i, g), "2 von 4 Zielen erreicht.")
        XCTAssertTrue(EveningFeedback.lines(i, Goals()).isEmpty)
        XCTAssertNil(Intake().energy)
    }
}
