import Foundation
import AgyBarCore

final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    init() {
        d.register(defaults: [
            "demoMode": false,
            "autoPresent": true,
            "presentOnRequest": true,
            "hideWhenOffline": true,
            "showControlStrip": true,
            "showClaudeCompanion": true,
        ])
    }

    var layout: BarLayout {
        get { BarLayout.decode(d.data(forKey: "barLayout")) ?? .standard }
        set { d.set(newValue.encoded(), forKey: "barLayout") }
    }

    var demoMode: Bool {
        get { d.bool(forKey: "demoMode") }
        set { d.set(newValue, forKey: "demoMode") }
    }

    var autoPresent: Bool {
        get { d.bool(forKey: "autoPresent") }
        set { d.set(newValue, forKey: "autoPresent") }
    }

    var presentOnRequest: Bool {
        get { d.bool(forKey: "presentOnRequest") }
        set { d.set(newValue, forKey: "presentOnRequest") }
    }

    var hideWhenOffline: Bool {
        get { d.bool(forKey: "hideWhenOffline") }
        set { d.set(newValue, forKey: "hideWhenOffline") }
    }

    var showControlStrip: Bool {
        get { d.bool(forKey: "showControlStrip") }
        set { d.set(newValue, forKey: "showControlStrip") }
    }

    var showClaudeCompanion: Bool {
        get { d.bool(forKey: "showClaudeCompanion") }
        set { d.set(newValue, forKey: "showClaudeCompanion") }
    }
}
