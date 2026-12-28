import Foundation

@main
struct CompactActionPolicyTests {
    static func main() {
        let suite = "com.hartbeatos.tests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Cannot create test preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(KnowledgeAction.restored(from: defaults) == .download)
        // An upgraded 10907 profile may still hold a collapsed preference.
        // Never read, overwrite or delete that legacy key in the new session.
        let legacyKey = "hartbeatKnowledgeHeaderExpanded"
        defaults.set(false, forKey: legacyKey)
        var header = CompactHeaderSession()
        precondition(header.expanded)
        header.toggle()
        precondition(!header.expanded)
        precondition(KnowledgeAction.restored(from: defaults) == .download)
        for action in KnowledgeAction.allCases {
            action.remember(in: defaults)
            precondition(!header.expanded)
        }
        precondition(CompactHeaderSession().expanded)
        precondition(!header.expanded)
        header.toggle()
        precondition(header.expanded)
        precondition(defaults.object(forKey: legacyKey) as? Bool == false)
        KnowledgeAction.download.remember(in: defaults)
        print("Compact header session tests passed (expanded each launch, collapse retained across mode changes, legacy preference ignored, session-only toggle).")
        precondition(KnowledgeAction.allCases == [.download, .video, .local, .audio, .screenshot, .localVisual])
        precondition(!KnowledgeAction.automaticVisualEnabled(in: defaults))
        defaults.set(true, forKey: KnowledgeAction.automaticVisualKey)
        precondition(KnowledgeAction.automaticVisualEnabled(in: defaults))
        for action in KnowledgeAction.allCases {
            precondition(action.showsDirectDownloadSetup == (action == .download))
            precondition(action.showsScreenCaptureSetup == (action == .video))
            precondition(action.showsLocalMediaSetup == (action == .local))
            precondition(action.showsSystemAudioSetup == (action == .audio))
            precondition(action.showsScreenShotSetup == (action == .screenshot))
            let setups = [action.showsDirectDownloadSetup, action.showsScreenCaptureSetup, action.showsLocalMediaSetup, action.showsSystemAudioSetup, action.showsScreenShotSetup]
            precondition(setups.filter { $0 }.count == (action == .localVisual ? 0 : 1))
            precondition((action.showsDirectDownloadSetup || action.showsScreenCaptureSetup) == action.supportsAutomaticVisualExtraction)
            precondition(action.showsVisualExtraction(automatic: true) == [.download, .video, .localVisual].contains(action))
            precondition(action.showsVisualExtraction(automatic: false) == (action == .localVisual))
            precondition(action.supportsAutomaticVisualExtraction == [.download, .video].contains(action))
            // Local single-mode is the only workflow where the purple panel is Step 2.
            precondition(action.visualExtractionStepNumber(batchMode: false) == (action == .localVisual ? 2 : 3))
            precondition(action.visualExtractionStepNumber(batchMode: true) == 3)
            action.remember(in: defaults)
            precondition(KnowledgeAction.restored(from: defaults) == action)
        }
        defaults.set("whisper", forKey: KnowledgeAction.preferenceKey)
        precondition(KnowledgeAction.restored(from: defaults) == .download)
        defaults.set("invalid", forKey: KnowledgeAction.preferenceKey)
        precondition(KnowledgeAction.restored(from: defaults) == .download)
        for invalid in ["", "   ", "https://", "www.youtube.com", "http://youtube.com/watch?v=example", "https://user@youtube.com/watch?v=example", "https://user:pass@youtube.com/watch?v=example", "file:///tmp/movie.mp4"] {
            precondition(!DirectDownloadActionPolicy.validURL(invalid), "Invalid URL must only guide entry: \(invalid)")
        }
        for valid in ["https://www.youtube.com/watch?v=example", "  https://youtu.be/example  "] {
            precondition(DirectDownloadActionPolicy.validURL(valid))
        }
        print("URL input policy passed (empty, incomplete, HTTP, credential-bearing, file and valid HTTPS URLs).")
        print("Compact action preference tests passed (default, all six selections, conditional visibility, contextual frame step numbering, default-off automatic preference, legacy Whisper and invalid preference fallback).")
    }
}
