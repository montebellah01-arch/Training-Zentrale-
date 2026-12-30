import PDFKit
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import Vision

struct TrainingView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Plan.created, order: .reverse) private var plans: [Plan]
    @Query(filter: #Predicate<Session> { $0.end == nil }) private var open: [Session]
    @State private var workout: ActiveWorkout?
    @State private var addEndurance = false
    @State private var addPlan = false

    struct ActiveWorkout: Identifiable { let session: Session; let day: PlanDay?; var id: PersistentIdentifier { session.persistentModelID } }
    private var active: Plan? { plans.first(where: \.isActive) ?? plans.first }

    var body: some View {
        NavigationStack {
            List {
                if let s = open.first {
                    Section { Button { workout = .init(session: s, day: day(for: s)) } label: { Label("\(s.title) fortsetzen", systemImage: "play.fill").bold() } }
                }
                if let plan = active {
                    Section(plan.name) {
                        ForEach(plan.sortedDays) { d in
                            Button { start(d) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(d.name).font(.headline)
                                    Text(d.sortedExercises.map(\.name).joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            .foregroundStyle(.primary).disabled(!open.isEmpty)
                        }
                    }
                }
                Section {
                    Button { startFree() } label: { Label("Freies Krafttraining", systemImage: "dumbbell") }.disabled(!open.isEmpty)
                    Button { addEndurance = true } label: { Label("Ausdauer eintragen", systemImage: "figure.run") }
                } footer: { Text("Trainings mit der Apple Watch kommen von selbst dazu.") }
                Section("Pläne") {
                    ForEach(plans) { p in
                        NavigationLink { PlanEditor(plan: p) } label: { HStack { Text(p.name); Spacer(); if p === active { Text("Aktiv").foregroundStyle(.secondary) } } }
                    }
                    .onDelete { $0.map { plans[$0] }.forEach(context.delete) }
                    Button { addPlan = true } label: { Label("Plan hinzufügen", systemImage: "plus") }
                }
            }
            .scrollContentBackground(.hidden).background(.ground)
            .navigationTitle("Training")
            .fullScreenCover(item: $workout) { WorkoutView(session: $0.session, day: $0.day) }
            .sheet(isPresented: $addEndurance) { EnduranceForm() }
            .sheet(isPresented: $addPlan) { PlanImport() }
        }
    }

    private func day(for s: Session) -> PlanDay? { active?.days.first { $0.name == s.title } }
    private func start(_ d: PlanDay) { begin(Session(title: d.name, kind: .strength, start: .now), d) }
    private func startFree() { begin(Session(title: "Freies Training", kind: .strength, start: .now), nil) }
    private func begin(_ s: Session, _ d: PlanDay?) { context.insert(s); try? context.save(); workout = .init(session: s, day: d) }
}

// MARK: Training protokollieren

struct WorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Bindable var session: Session
    let day: PlanDay?
    @State private var newName = ""
    @State private var extra: [String] = []
    @State private var confirmDiscard = false

    private var names: [String] {
        var out = day?.sortedExercises.filter { !$0.isEndurance }.map(\.name) ?? []
        for n in session.sortedSets.map(\.exercise) + extra where !out.contains(n) { out.append(n) }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(names, id: \.self) { n in ExerciseSection(session: session, name: n, target: day?.exercises.first { $0.name == n }) }
                if let runs = day?.sortedExercises.filter(\.isEndurance), !runs.isEmpty {
                    Section("Ausdauer im Plan") {
                        ForEach(runs) { r in
                            LabeledContent(r.name, value: [r.targetKm.map { $0.text(1) + " km" }, r.targetMinutes.map { $0.text() + " min" }].compactMap { $0 }.joined(separator: ", "))
                        }
                    }
                }
                Section("Weitere Übung") {
                    HStack {
                        TextField("Name", text: $newName).onSubmit(addExercise)
                        Button("Hinzufügen", action: addExercise).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section { TextField("Notiz", text: $session.note, axis: .vertical) }
                Section {
                    Button("Training beenden") { finish() }.bold().disabled(session.sets.isEmpty)
                    Button("Training verwerfen", role: .destructive) { confirmDiscard = true }
                }
            }
            .scrollContentBackground(.hidden).background(.ground)
            .navigationTitle(session.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Später weiter") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Text(session.start, style: .timer).monospacedDigit().foregroundStyle(.secondary) }
            }
            .confirmationDialog("Alle Sätze dieses Trainings löschen?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { context.delete(session); try? context.save(); dismiss() }
            }
        }
    }

    private func addExercise() {
        let n = newName.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { extra.append(n); newName = "" }
    }
    private func finish() {
        session.end = .now
        try? context.save()
        Task { await SyncEngine.shared.sync() }
        dismiss()
    }
}

private struct ExerciseSection: View {
    @Environment(\.modelContext) private var context
    @Query private var history: [SetLog]
    let session: Session, name: String, target: PlanExercise?
    @State private var kg = ""
    @State private var reps = ""
    @State private var restUntil: Date?

    init(session: Session, name: String, target: PlanExercise?) {
        self.session = session; self.name = name; self.target = target
        _history = Query(filter: #Predicate<SetLog> { $0.exercise == name }, sort: \SetLog.date)
    }

    private var done: [SetLog] { session.sortedSets.filter { $0.exercise == name } }
    private var before: [SetLog] { history.filter { $0.session !== session } }
    private var last: [SetLog] { guard let s = before.last?.session else { return [] }; return s.sortedSets.filter { $0.exercise == name } }
    private var record: Double { before.map { Strength.oneRM(kg: $0.kg, reps: $0.reps) }.max() ?? 0 }

    var body: some View {
        Section {
            ForEach(Array(done.enumerated()), id: \.element.persistentModelID) { i, s in
                HStack {
                    Text("Satz \(i + 1)").foregroundStyle(.secondary)
                    Spacer()
                    if record > 0, Strength.oneRM(kg: s.kg, reps: s.reps) > record + 0.01 { Label("Rekord", systemImage: "trophy.fill").foregroundStyle(.food).font(.footnote) }
                    Text(s.text).bold()
                }
            }
            .onDelete { idx in idx.map { done[$0] }.forEach(context.delete) }
            HStack {
                TextField("kg", text: $kg).keyboardType(.decimalPad).accessibilityLabel("Gewicht in Kilogramm")
                Text("×").foregroundStyle(.secondary)
                TextField("Wdh.", text: $reps).keyboardType(.numberPad).accessibilityLabel("Wiederholungen")
                Button("Speichern", action: save).buttonStyle(.borderedProminent).disabled((Int(reps) ?? 0) < 1)
            }
            .textFieldStyle(.roundedBorder)
            if let restUntil, restUntil > .now { HStack { Text("Pause"); Spacer(); Text(timerInterval: Date.now...restUntil, countsDown: true).monospacedDigit() } }
        } header: { Text(name) } footer: {
            VStack(alignment: .leading) {
                if let t = target { Text("Ziel: \(t.sets) × \(t.reps)") }
                if !last.isEmpty { Text("Letztes Mal: " + last.map(\.text).joined(separator: ", ")) }
            }
        }
        .onAppear(perform: prefill)
    }

    private func prefill() {
        guard kg.isEmpty, reps.isEmpty, let s = done.last ?? last.first else { return }
        kg = s.kg > 0 ? s.kg.text(2).replacingOccurrences(of: ".", with: "") : ""; reps = "\(s.reps)"
    }
    private func save() {
        guard let r = Int(reps), r > 0 else { return }
        let order = (session.sets.map(\.order).max() ?? -1) + 1
        session.sets.append(SetLog(exercise: name, kg: max(0, PlanParser.number(kg) ?? 0), reps: r, order: order))
        try? context.save()
        let rest = target?.rest ?? 90
        if rest > 0 { restUntil = Date.now.addingTimeInterval(Double(rest)) }
    }
}

extension SetLog { var text: String { (kg > 0 ? kg.text(2) + " kg" : "Körper") + " × \(reps)" } }

struct EnduranceForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    private let types = ["Laufen", "Radfahren", "Gehen", "Wandern", "Schwimmen", "Rudern", "Crosstrainer", "Intervalltraining", "Fußball"]
    @State private var type = "Laufen"
    @State private var start = Date.now.addingTimeInterval(-1800)
    @State private var km = ""
    @State private var minutes = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sportart", selection: $type) { ForEach(types, id: \.self) { Text($0) } }
                DatePicker("Beginn", selection: $start, in: ...Date.now)
                TextField("Distanz in km", text: $km).keyboardType(.decimalPad)
                TextField("Dauer in Minuten", text: $minutes).keyboardType(.decimalPad)
            }
            .navigationTitle("Ausdauer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Speichern", action: save).disabled((PlanParser.number(minutes) ?? 0) <= 0) }
            }
        }
    }
    private func save() {
        guard let m = PlanParser.number(minutes), m > 0 else { return }
        context.insert(Session(title: type, kind: .endurance, start: start, end: start.addingTimeInterval(m * 60), km: PlanParser.number(km)))
        try? context.save()
        Task { await SyncEngine.shared.sync() }
        dismiss()
    }
}

// MARK: Pläne

struct PlanEditor: View {
    @Environment(\.modelContext) private var context
    @Bindable var plan: Plan

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $plan.name)
                Button(plan.isActive ? "Aktiver Plan" : "Als aktiven Plan verwenden") { Importer.activate(plan, in: context) }.disabled(plan.isActive)
            }
            ForEach(plan.sortedDays) { DaySection(day: $0) }
            Button("Tag hinzufügen") { plan.days.append(PlanDay(name: "Tag \(plan.days.count + 1)", order: (plan.days.map(\.order).max() ?? -1) + 1)) }
        }
        .scrollContentBackground(.hidden).background(.ground)
        .navigationTitle(plan.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .onDisappear { try? context.save() }
    }
}

private struct DaySection: View {
    @Environment(\.modelContext) private var context
    @Bindable var day: PlanDay
    var body: some View {
        Section {
            TextField("Name des Tages", text: $day.name).font(.headline)
            ForEach(day.sortedExercises) { e in NavigationLink { ExerciseEditor(exercise: e) } label: { LabeledContent(e.name, value: e.summary) } }
                .onDelete { idx in let l = day.sortedExercises; idx.map { l[$0] }.forEach(context.delete) }
                .onMove { from, to in var l = day.sortedExercises; l.move(fromOffsets: from, toOffset: to); for (i, e) in l.enumerated() { e.order = i } }
            Button("Übung hinzufügen") { day.exercises.append(PlanExercise(name: "Neue Übung", order: (day.exercises.map(\.order).max() ?? -1) + 1)) }
            Button("Tag löschen", role: .destructive) { context.delete(day) }
        }
    }
}

extension PlanExercise {
    var summary: String {
        isEndurance ? [targetKm.map { $0.text(1) + " km" }, targetMinutes.map { $0.text() + " min" }].compactMap { $0 }.joined(separator: ", ") : "\(sets) × \(reps)"
    }
}

private struct ExerciseEditor: View {
    @Bindable var exercise: PlanExercise
    var body: some View {
        Form {
            TextField("Name", text: $exercise.name)
            Toggle("Ausdauer", isOn: $exercise.isEndurance)
            if exercise.isEndurance {
                TextField("Distanz in km", value: $exercise.targetKm, format: .number).keyboardType(.decimalPad)
                TextField("Dauer in Minuten", value: $exercise.targetMinutes, format: .number).keyboardType(.decimalPad)
            } else {
                Stepper("Sätze: \(exercise.sets)", value: $exercise.sets, in: 1...12)
                TextField("Wiederholungen, z. B. 8-12", text: $exercise.reps)
                Stepper("Pause: \(exercise.rest) s", value: $exercise.rest, in: 0...600, step: 15)
            }
        }
        .scrollContentBackground(.hidden).background(.ground).navigationTitle(exercise.name)
    }
}

struct PlanImport: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var text = ""
    @State private var pickFile = false
    @State private var photo: PhotosPickerItem?
    @State private var problem: String?
    private var plan: ParsedPlan { PlanParser.parse(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { pickFile = true } label: { Label("Datei wählen (PDF, TXT, CSV)", systemImage: "doc") }
                    PhotosPicker(selection: $photo, matching: .images) { Label("Foto vom Plan wählen", systemImage: "photo") }
                    Button { text = "Plan: Mein Plan\nTag: Oberkörper\nBankdrücken 3x8-10\nTag: Laufen\nDauerlauf 5 km 30 min" } label: { Label("Selbst schreiben", systemImage: "pencil") }
                } footer: { Text(problem ?? "Der Text erscheint unten. Du kannst ihn vor dem Speichern anpassen.") }
                Section("Text") { TextEditor(text: $text).frame(minHeight: 180) }
                if !plan.days.isEmpty {
                    Section("Erkannt: \(plan.name)") {
                        ForEach(Array(plan.days.enumerated()), id: \.offset) { _, d in LabeledContent(d.name, value: d.exercises.map(\.name).joined(separator: ", ")) }
                    }
                }
            }
            .navigationTitle("Plan hinzufügen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { Importer.activate(Importer.save(plan, in: context), in: context); try? context.save(); dismiss() }.disabled(plan.days.isEmpty)
                }
            }
            .fileImporter(isPresented: $pickFile, allowedContentTypes: [.pdf, .plainText, .commaSeparatedText]) { read($0) }
            .onChange(of: photo) { _, item in if let item { Task { await read(item) } } }
        }
    }

    private func use(_ t: String?) {
        if let t, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = t; problem = nil }
        else { problem = "Darin war kein Text zu finden. Bei gescannten PDFs hilft ein Foto." }
    }
    private func read(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if url.pathExtension.lowercased() == "pdf" { use(PDFDocument(url: url)?.string) }
        else if let d = try? Data(contentsOf: url) { use(String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)) }
        else { use(nil) }
    }
    private func read(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return use(nil) }
        let lines = await Task.detached { () -> [String] in
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["de-DE", "en-US"]
            try? VNImageRequestHandler(data: data).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }.value
        use(lines.joined(separator: "\n"))
    }
}
