import Foundation

// The idle action either guides URL entry or starts the existing validated
// download workflow. It never treats an invalid URL as permission to harvest.
enum DirectDownloadActionPolicy {
    static func validURL(_ text: String) -> Bool {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return false }
        return true
    }
}

// The header is a presentation preference, independent of harvesting mode.
enum CompactHeaderPreference {
    static let key = "hartbeatKnowledgeHeaderExpanded"

    static func expanded(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    static func remember(_ expanded: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(expanded, forKey: key)
    }
}

enum KnowledgeAction: String, CaseIterable, Identifiable {
    case download, video, local, audio, screenshot, localVisual
    var showsDirectDownloadSetup: Bool { self == .download }
    var showsScreenCaptureSetup: Bool { self == .video }
    var showsLocalMediaSetup: Bool { self == .local }
    var showsSystemAudioSetup: Bool { self == .audio }
    var showsScreenShotSetup: Bool { self == .screenshot }
    func showsVisualExtraction(automatic: Bool) -> Bool {
        self == .localVisual || (supportsAutomaticVisualExtraction && automatic)
    }
    // Only a direct local-video workflow skips acquisition; Batch Mode still has Step 2.
    func visualExtractionStepNumber(batchMode: Bool) -> Int {
        !batchMode && self == .localVisual ? 2 : 3
    }
    var supportsAutomaticVisualExtraction: Bool { self == .download || self == .video }
    static let automaticVisualKey = "ivkeAutomaticAfterVideo"
    static func automaticVisualEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: automaticVisualKey)
    }
    var id: String { rawValue }
    static let preferenceKey = "hartbeatKnowledgeSelectedAction"
    static func restored(from defaults: UserDefaults = .standard) -> Self {
        // Old "whisper" selections are no longer actions; default to download without executing.
        defaults.string(forKey: preferenceKey).flatMap { Self(rawValue: $0) } ?? .download
    }
    func remember(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.preferenceKey)
    }
}
