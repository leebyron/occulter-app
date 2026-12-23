import Foundation
import AppIntents

// Replace the Objective-C bridge to exercise all five actions without touching the display.
@MainActor private var request: [String] = []
@MainActor private var failure: String?
@MainActor func OcculterPerform(_ args: [String]) -> String? {
    request = args
    return failure
}

@main struct IntentTests {
    @MainActor static func main() async throws {
        let start = StayAwake()
        _ = try await start.perform()
        precondition(request == ["awake", "forever"])
        start.duration = .init(value: 1.5, unit: .hours)
        _ = try await start.perform()
        precondition(request == ["awake", "90"])
        start.duration = .init(value: 25, unit: .hours)
        do { _ = try await start.perform(); fatalError("Accepted invalid duration") } catch {}
        let until = StayAwakeUntil()
        until.time = Calendar.current.date(bySettingHour: 17, minute: 3, second: 0, of: Date())!
        _ = try await until.perform()
        precondition(request == ["until", "17:03"])
        let extend = ExtendStayAwake()
        extend.duration = .init(value: 15, unit: .minutes)
        _ = try await extend.perform()
        precondition(request == ["extend", "15"])
        _ = try await StopStayingAwake().perform()
        precondition(request == ["stop"])
        _ = try await HideScreen().perform()
        precondition(request == ["hide"])
        failure = "The screen is already hidden or changing state."
        do { _ = try await HideScreen().perform(); fatalError("Ignored app error") }
        catch { precondition(error.localizedDescription == failure) }
        precondition(request == ["hide"])
        print("Five App Intents, duration conversion, local time and errors passed")
    }
}
