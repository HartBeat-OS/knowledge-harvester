import Foundation

enum KnowledgeAction: String, CaseIterable, Identifiable {
    case download, video, local, audio, screenshot, localVisual
    var showsDirectDownloadSetup: Bool { self == .download }
    var showsScreenCaptureSetup: Bool { self == .video }
    var showsLocalMediaSetup: Bool { self == .local }
    var showsSystemAudioSetup: Bool { self == .audio }
    var selectedActionCaption: String? {
        if self == .localVisual || supportsAutomaticVisualExtraction || showsLocalMediaSetup || showsSystemAudioSetup { return nil }
        return "2 > Click/tap on the button below"
    }
    func showsVisualExtraction(automatic: Bool) -> Bool {
        self == .localVisual || (supportsAutomaticVisualExtraction && automatic)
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
