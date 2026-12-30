import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Session> { $0.end != nil }, sort: \Session.start, order: .reverse) private var sessions: [Session]

    var body: some View {
        NavigationStack {
            List {
                ForEach(sessions) { s in NavigationLink { SessionDetail(session: s) } label: { row(s) } }
                    .onDelete { $0.map { sessions[$0] }.forEach(delete) }
            }
            .scrollContentBackground(.hidden).background(.ground)
            .overlay { if sessions.isEmpty { ContentUnavailableView("Noch keine Trainings", systemImage: "figure.strengthtraining.traditional", description: Text("Starte eines oder verbinde Apple Health.")) } }
            .navigationTitle("Verlauf")
        }
    }

    private func row(_ s: Session) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.headline)
                Text(s.start.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                Text(s.summary).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let p = s.points { Text("\(p)/10").font(.title3.bold()).accessibilityLabel("Bewertung \(p) von 10") }
        }
    }
    private func delete(_ s: Session) {
        if let id = s.workoutID { Prefs.ignore(id) } // sonst käme es beim nächsten Abgleich zurück
        context.delete(s)
    }
}

extension Session {
    var summary: String {
        [minutes.text() + " min", km.flatMap { $0 > 0 ? $0.text(2) + " km" : nil }, sets.isEmpty ? nil : "\(sets.count) Sätze", kcal.map { $0.text() + " kcal" }].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct SessionDetail: View {
    @Bindable var session: Session
    var body: some View {
        List {
            Section("Bewertung") {
                if let i = session.intensity, let p = session.points {
                    LabeledContent("Punkte", value: "\(p) von 10")
                    LabeledContent("Intensität", value: i.label)
                } else { Text("Für die Bewertung fehlt der Puls. Starte beim Training auch ein Training auf der Apple Watch.").foregroundStyle(.secondary) }
            }
            Section("Werte") {
                LabeledContent("Dauer", value: session.minutes.text() + " min")
                if let x = session.km, x > 0 { LabeledContent("Distanz", value: x.text(2) + " km") }
                if session.volume > 0 { LabeledContent("Bewegt", value: session.volume.text() + " kg") }
                if let x = session.avgHR { LabeledContent("Puls im Schnitt", value: x.text()) }
                if let x = session.maxHR { LabeledContent("Höchster Puls", value: x.text()) }
                if let x = session.kcal { LabeledContent("Aktive Kalorien", value: x.text() + " kcal") }
                if session.workoutID != nil { LabeledContent("Quelle", value: "Apple Health") }
            }
            if !session.sets.isEmpty { Section("Sätze") { ForEach(session.sortedSets) { LabeledContent($0.exercise, value: $0.text) } } }
            Section("Notiz") { TextField("Notiz", text: $session.note, axis: .vertical) }
        }
        .scrollContentBackground(.hidden).background(.ground).navigationTitle(session.title)
    }
}
