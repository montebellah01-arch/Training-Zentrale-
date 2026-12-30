import SwiftData
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.modelContext) private var context
    @AppStorage(Prefs.kcal) private var kcal = 0.0
    @AppStorage(Prefs.protein) private var protein = 0.0
    @AppStorage(Prefs.carbs) private var carbs = 0.0
    @AppStorage(Prefs.fat) private var fat = 0.0
    @AppStorage(Prefs.water) private var water = 0.0
    @AppStorage(Prefs.sleep) private var sleep = 8.0
    @AppStorage(Prefs.birthYear) private var birthYear = 0
    @State private var backup = ""
    @State private var info: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Mit Apple Health verbinden") { Task { await sync.connect() } }
                    if let d = sync.lastSync { LabeledContent("Letzter Abgleich", value: d.formatted(date: .omitted, time: .shortened)) }
                } header: { Text("Apple Health") } footer: {
                    Text("Fehlen Werte, prüfe in der Health-App unter Teilen, Apps, ob alles erlaubt ist. Für die Ernährung muss auch Yazio dort schreiben dürfen.")
                }
                Section("Tagesziele") {
                    goal("Kalorien (kcal)", $kcal); goal("Eiweiß (g)", $protein); goal("Kohlenhydrate (g)", $carbs); goal("Fett (g)", $fat); goal("Wasser (ml)", $water)
                    Stepper("Schlaf: \(sleep.text(1)) h", value: $sleep, in: 5...11, step: 0.5)
                }
                Section {
                    LabeledContent("Geburtsjahr") { TextField("z. B. 1995", value: $birthYear, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                } footer: { Text("Daraus wird dein Maximalpuls geschätzt, für die Bewertung der Trainings.") }
                Section {
                    TextField("Sicherung einfügen", text: $backup, axis: .vertical).lineLimit(1...4)
                    Button("Übernehmen") {
                        if let b = WebBackup.decode(backup) { info = Importer.restore(b, in: context); backup = "" } else { info = "Das ist keine gültige Sicherung." }
                    }.disabled(backup.isEmpty)
                } header: { Text("Aus der Web-App übernehmen") } footer: { Text(info ?? "Tippe dort im Profil auf „Sicherung kopieren“.") }
            }
            .scrollContentBackground(.hidden).background(.ground).scrollDismissesKeyboard(.interactively)
            .navigationTitle("Einstellungen")
        }
    }
    private func goal(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) { TextField("0", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
    }
}
