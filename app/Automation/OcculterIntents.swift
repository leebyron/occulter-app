import AppIntents
import Foundation

private struct ActionError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor private func performCommand(_ args: [String]) throws {
    if let message = OcculterPerform(args) { throw ActionError(message) }
}

private func minutes(_ duration: Measurement<UnitDuration>) throws -> String {
    let value = duration.converted(to: .minutes).value
    guard (1...1440).contains(value), value.rounded() == value else {
        throw ActionError(String(localized: "Choose a whole number of minutes from 1 minute to 24 hours."))
    }
    return String(Int(value))
}

struct StayAwake: AppIntent {
    static let title: LocalizedStringResource = "Stay Awake"
    static let description = IntentDescription("Keep your Mac awake. Leave Duration empty to stay awake forever.")
    @Parameter(title: "Duration", defaultUnit: .minutes) var duration: Measurement<UnitDuration>?
    static var parameterSummary: some ParameterSummary {
        When(\.$duration, .hasAnyValue) {
            Summary("Stay awake for \(\.$duration)")
        } otherwise: {
            Summary("Stay awake forever") { \.$duration }
        }
    }
    @MainActor func perform() async throws -> some IntentResult {
        try performCommand(["awake", try duration.map(minutes) ?? "forever"])
        return .result()
    }
}

struct StayAwakeUntil: AppIntent {
    static let title: LocalizedStringResource = "Stay Awake Until"
    static let description = IntentDescription("Keep your Mac awake until the next occurrence of the selected local time.")
    @Parameter(title: "Time", kind: .time) var time: Date
    static var parameterSummary: some ParameterSummary { Summary("Stay awake until \(\.$time)") }
    @MainActor func perform() async throws -> some IntentResult {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        guard let hour = parts.hour, let minute = parts.minute else { throw ActionError(String(localized: "Choose a time.")) }
        try performCommand(["until", String(format: "%02d:%02d", hour, minute)])
        return .result()
    }
}

struct ExtendStayAwake: AppIntent {
    static let title: LocalizedStringResource = "Extend Stay Awake"
    @Parameter(title: "Duration", defaultUnit: .minutes) var duration: Measurement<UnitDuration>
    static var parameterSummary: some ParameterSummary { Summary("Extend Stay Awake by \(\.$duration)") }
    @MainActor func perform() async throws -> some IntentResult {
        try performCommand(["extend", minutes(duration)])
        return .result()
    }
}

struct StopStayingAwake: AppIntent {
    static let title: LocalizedStringResource = "Stop Staying Awake"
    static let description = IntentDescription("Allow normal sleep without revealing a hidden screen.")
    @MainActor func perform() async throws -> some IntentResult {
        try performCommand(["stop"])
        return .result()
    }
}

struct HideScreen: AppIntent {
    static let title: LocalizedStringResource = "Hide Screen"
    static let description = IntentDescription("Hide the screen. If Stay Awake is off, turn it on until the screen is shown again.")
    @MainActor func perform() async throws -> some IntentResult {
        try performCommand(["hide"])
        return .result()
    }
}

struct OcculterShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StayAwake(), phrases: ["Stay awake with \(.applicationName)"], shortTitle: "Stay Awake", systemImageName: "eye")
        AppShortcut(intent: StayAwakeUntil(), phrases: ["Set a wake deadline with \(.applicationName)"], shortTitle: "Stay Awake Until", systemImageName: "clock")
        AppShortcut(intent: ExtendStayAwake(), phrases: ["Extend Stay Awake with \(.applicationName)"], shortTitle: "Extend Stay Awake", systemImageName: "plus.circle")
        AppShortcut(intent: StopStayingAwake(), phrases: ["Stop staying awake with \(.applicationName)"], shortTitle: "Stop Staying Awake", systemImageName: "moon")
        AppShortcut(intent: HideScreen(), phrases: ["Hide my screen with \(.applicationName)"], shortTitle: "Hide Screen", systemImageName: "eye.slash")
    }
}
