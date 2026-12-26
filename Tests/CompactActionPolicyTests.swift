import Foundation

@main
struct CompactActionPolicyTests {
    static func main() {
        let suite = "com.hartbeatos.tests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Cannot create test preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(KnowledgeAction.restored(from: defaults) == .download)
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
        print("Compact action preference tests passed (default, all six selections, conditional visibility, contextual frame step numbering, default-off automatic preference, legacy Whisper and invalid preference fallback).")
    }
}
