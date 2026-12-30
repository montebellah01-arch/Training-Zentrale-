import SwiftData
import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        SyncEngine.shared.startObserving()
        return true
    }
}

@main struct TrainingsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @StateObject private var sync = SyncEngine.shared

    var body: some Scene {
        WindowGroup {
            TabView {
                DashboardView().tabItem { Label("Übersicht", systemImage: "square.stack.3d.up.fill") }
                TrainingView().tabItem { Label("Training", systemImage: "dumbbell.fill") }
                HistoryView().tabItem { Label("Verlauf", systemImage: "clock.arrow.circlepath") }
                SettingsView().tabItem { Label("Einstellungen", systemImage: "slider.horizontal.3") }
            }
            .tint(.accent)
            .preferredColorScheme(.dark)
            .environmentObject(sync)
            .environment(\.locale, Locale(identifier: "de_DE"))
        }
        .modelContainer(SyncEngine.container)
        .onChange(of: phase) { _, new in
            if new == .active { Task { await sync.sync() } }
        }
    }
}

// MARK: Gestaltung

extension ShapeStyle where Self == Color {
    static var ground: Color { Color(red: 0.086, green: 0.047, blue: 0.055) }
    static var panel: Color { Color(red: 0.157, green: 0.086, blue: 0.098) }
    static var accent: Color { Color(red: 0.95, green: 0.25, blue: 0.19) }
    static var calm: Color { Color(red: 0.55, green: 0.66, blue: 1.0) }
    static var food: Color { Color(red: 0.98, green: 0.76, blue: 0.30) }
    static var good: Color { Color(red: 0.44, green: 0.89, blue: 0.61) }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.panel, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct Stat: View {
    let title: String, value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.bold()).fontWidth(.condensed)
            Text(title).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension Double {
    func text(_ digits: Int = 0) -> String { formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "de_DE"))) }
    var hoursText: String { let m = Int((self * 60).rounded()); return "\(m / 60) h \(m % 60) min" }
}

extension Session {
    var intensity: Intensity? { avgHR.map { Intensity.from(avgHR: $0, maxHR: max(Intensity.estimatedMaxHR(age: Prefs.age), maxHR ?? 0)) } }
    /// Ohne Puls gibt es keine Bewertung statt einer geratenen.
    var points: Int? { intensity.map { Rating.points(minutes: minutes, intensity: $0) } }
}
