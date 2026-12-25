import Foundation
import Observation

@Observable final class ReviewPromptManager {
    enum Event { case exported, paid }
    private let defaults: UserDefaults
    private let now: () -> Date
    var showing = false
    private var queued = false
    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        if defaults.object(forKey: "firstLaunch") == nil { defaults.set(now(), forKey: "firstLaunch") }
    }
    private func elapsed(_ key: String) -> TimeInterval {
        now().timeIntervalSince(defaults.object(forKey: key) as? Date ?? .distantPast)
    }
    func suppress() {
        defaults.set(now(), forKey: "lastInterruption")
        showing = false
        queued = false
    }
    func presentQueued() {
        if queued {
            queued = false
            defaults.set(now(), forKey: "lastPrompt")
            showing = true
        }
    }
    func achieved(_ event: Event, deferPresentation: Bool = false) {
        let eligible: Bool
        switch event {
        case .exported:
            let count = defaults.integer(forKey: "exportCount") + 1
            defaults.set(count, forKey: "exportCount")
            eligible = count == 2
        case .paid:
            eligible = !defaults.bool(forKey: "firstPaid") && elapsed("firstLaunch") >= 3 * 86400
            defaults.set(true, forKey: "firstPaid")
        }
        guard eligible, elapsed("firstLaunch") >= 300, elapsed("lastInterruption") >= 300,
              elapsed("lastPrompt") >= 30 * 86400 else { return }
        queued = true
        if !deferPresentation { presentQueued() }
    }
}
