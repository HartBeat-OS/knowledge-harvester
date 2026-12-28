#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Check source wiring; actual mouse/keyboard behavior is a native runtime acceptance test.
if grep -nE 'DisclosureGroup\(|@AppStorage\(CreatorPolicy\.modeKey\)' main.swift CreatorLibraryView.swift VisualKnowledgeView.swift; then
    echo 'Unexpected native small-arrow disclosure or persisted batch mode.' >&2
    exit 1
fi
grep -Fq '@Published var batchMode = false' main.swift
grep -Fq 'isOn: $presentation.batchMode' main.swift
grep -Fq 'PanelDisclosure(number: 1, tint: .blue, isExpanded: $presentation.destinationExpanded)' main.swift
grep -Fq 'PanelDisclosure(number: 2, tint: HarvesterBrand.urlVideoTint, isExpanded: $presentation.setupExpanded)' main.swift
grep -Fq 'var showsDirectDownloadSetup: Bool { self == .download }' CompactActionPolicy.swift
grep -Fq 'var showsScreenCaptureSetup: Bool { self == .video }' CompactActionPolicy.swift
grep -Fq 'setupExpanded = choice.showsDirectDownloadSetup' main.swift
grep -Fq 'setupExpanded = action.showsDirectDownloadSetup' main.swift
grep -A2 -F 'if activeAction.showsDirectDownloadSetup {' main.swift | grep -Fq 'downloadSetup'
grep -A2 -F 'if activeAction.showsScreenCaptureSetup {' main.swift | grep -Fq 'screenCaptureSetup'
screen_setup=$(awk '/private var screenCaptureSetup: some View/{f=1} /private var localMediaSetup: some View/{f=0} f' main.swift)
grep -Fq 'Text("2").font(.headline.monospacedDigit())' <<< "$screen_setup"
grep -Fq 'Label("Screen capture setup", systemImage: "record.circle")' <<< "$screen_setup"
grep -A1 -F 'if !appBusy && !model.isCapturing {' <<< "$screen_setup" | grep -Fq 'Text("Click the button below to start screen capturing.")'
test "$(grep -Fc 'Click the button below to start screen capturing.' main.swift)" = 1
screen_instruction_line=$(grep -nF 'Click the button below to start screen capturing.' <<< "$screen_setup" | cut -d: -f1)
screen_action_line=$(grep -nF 'actionControls' <<< "$screen_setup" | cut -d: -f1)
test "$screen_instruction_line" -lt "$screen_action_line"
grep -Fq 'actionControls' <<< "$screen_setup"
grep -Fq 'automaticVisualToggle' <<< "$screen_setup"
grep -Fq 'strokeBorder(Color.red.opacity(0.65), lineWidth: 1)' <<< "$screen_setup"
# The capture controls (including Stop) must not disappear or be disabled by a parent panel.
! grep -Eq 'PanelDisclosure|\.disabled\(appBusy\)|isExpanded|menuExpanded' <<< "$screen_setup"
test "$(grep -Fc 'automaticVisualToggle' main.swift)" = 3
grep -Fq 'var showsScreenShotSetup: Bool { self == .screenshot }' CompactActionPolicy.swift
grep -A2 -F 'else if activeAction.showsScreenShotSetup {' main.swift | grep -Fq 'screenShotSetup'
shot_setup=$(awk '/private var screenShotSetup: some View/{f=1} /private var actions: some View/{f=0} f' main.swift)
grep -Fq 'Text("2").font(.headline.monospacedDigit())' <<< "$shot_setup"
grep -Fq 'Label("Screen shot setup", systemImage: "camera")' <<< "$shot_setup"
grep -Fq 'strokeBorder(Color.pink.opacity(0.65), lineWidth: 1)' <<< "$shot_setup"
grep -A1 -F 'if !appBusy {' <<< "$shot_setup" | grep -Fq 'Text("Click the button below to take a screenshot.")'
grep -Fq 'actionControls' <<< "$shot_setup"
test "$(grep -Fc 'Click the button below to take a screenshot.' main.swift)" = 1
shot_instruction_line=$(grep -nF 'Click the button below to take a screenshot.' <<< "$shot_setup" | cut -d: -f1)
shot_action_line=$(grep -nF 'actionControls' <<< "$shot_setup" | cut -d: -f1)
test "$shot_instruction_line" -lt "$shot_action_line"
if grep -Eq 'automaticVisualToggle|PanelDisclosure|\.disabled\(appBusy\)' <<< "$shot_setup"; then
    echo "Screen Shot panel wrongly includes video automation or a disabled/collapsible parent." >&2; exit 1
fi
grep -Fq 'var showsSystemAudioSetup: Bool { self == .audio }' CompactActionPolicy.swift
grep -A2 -F 'else if activeAction.showsSystemAudioSetup {' main.swift | grep -Fq 'systemAudioSetup'
audio_setup=$(awk '/private var systemAudioSetup: some View/{f=1} /private var screenShotSetup: some View/{f=0} f' main.swift)
grep -Fq 'Text("2").font(.headline.monospacedDigit())' <<< "$audio_setup"
grep -Fq 'Label("System audio capture setup", systemImage: "waveform")' <<< "$audio_setup"
grep -Fq 'strokeBorder(Color.orange.opacity(0.65), lineWidth: 1)' <<< "$audio_setup"
grep -A1 -F 'if !appBusy && !model.isCapturingSystemAudio {' <<< "$audio_setup" | grep -Fq 'Text("Click the button below to start audio capturing.")'
grep -Fq 'actionControls' <<< "$audio_setup"
test "$(grep -Fc 'Click the button below to start audio capturing.' main.swift)" = 1
audio_instruction_line=$(grep -nF 'Click the button below to start audio capturing.' <<< "$audio_setup" | cut -d: -f1)
audio_action_line=$(grep -nF 'actionControls' <<< "$audio_setup" | cut -d: -f1)
test "$audio_instruction_line" -lt "$audio_action_line"
if grep -Eq 'automaticVisualToggle|PanelDisclosure|\.disabled\(appBusy\)' <<< "$audio_setup"; then
    echo "System audio panel wrongly includes video automation or a disabled/collapsible parent." >&2; exit 1
fi
grep -Fq 'var showsLocalMediaSetup: Bool { self == .local }' CompactActionPolicy.swift
grep -A2 -F 'else if activeAction.showsLocalMediaSetup {' main.swift | grep -Fq 'localMediaSetup'
local_setup=$(awk '/private var localMediaSetup: some View/{f=1} /private var systemAudioSetup: some View/{f=0} f' main.swift)
grep -Fq 'Text("2").font(.headline.monospacedDigit())' <<< "$local_setup"
grep -Fq 'Label("Local media setup", systemImage: "doc.text")' <<< "$local_setup"
grep -Fq 'strokeBorder(Color.blue.opacity(0.65), lineWidth: 1)' <<< "$local_setup"
grep -A1 -F 'if !appBusy {' <<< "$local_setup" | grep -Fq 'Text("Click on the button below to start.")'
grep -Fq 'actionControls' <<< "$local_setup"
test "$(grep -Fc 'Click on the button below to start.' main.swift)" = 1
local_instruction_line=$(grep -nF 'Click on the button below to start.' <<< "$local_setup" | cut -d: -f1)
local_action_line=$(grep -nF 'actionControls' <<< "$local_setup" | cut -d: -f1)
test "$local_instruction_line" -lt "$local_action_line"
if grep -Eq 'automaticVisualToggle|PanelDisclosure|\.disabled\(appBusy\)' <<< "$local_setup"; then
    echo "Local Media panel wrongly includes video automation or a disabled/collapsible parent." >&2; exit 1
fi
url_action=$(awk '/private var urlVideoActionPanel: some View/{f=1} /private var screenCaptureSetup: some View/{f=0} f' main.swift)
grep -Fq 'Label("URL video harvesting", systemImage: "arrow.down.circle")' <<< "$url_action"
grep -Fq 'actionControls' <<< "$url_action"
grep -Fq 'automaticVisualToggle' <<< "$url_action"
grep -Fq 'strokeBorder(HarvesterBrand.urlVideoTint.opacity(0.65), lineWidth: 1)' <<< "$url_action"
if grep -Eq 'Text\("2"\)|PanelDisclosure|\.disabled\(appBusy\)' <<< "$url_action"; then
    echo "URL action panel duplicates Step 2 or unexpectedly collapses/disables." >&2; exit 1
fi
grep -A2 -F 'else if activeAction.showsDirectDownloadSetup {' main.swift | grep -Fq 'urlVideoActionPanel'
if grep -Fq 'Ready to download' main.swift WhisperModelManager.swift; then
    echo "Generic idle download status remains." >&2; exit 1
fi
grep -Fq 'if !presentation.batchMode && (!model.status.isEmpty || (model.busy && model.processing == nil))' main.swift
grep -Fq 'Text(model.status).font(.caption)' main.swift

if grep -Fq -e 'selectedActionCaption' -e '2 > Click/tap on the button below' main.swift CompactActionPolicy.swift; then
    echo "Obsolete standalone Step 2 caption remains." >&2; exit 1
fi
grep -Fq 'Text("Video URL")' main.swift
if grep -Fq 'Video URL (optional for Screen Capture)' main.swift || grep -Fq 'Local video setup' main.swift; then
    echo 'Obsolete shared setup remains.' >&2; exit 1
fi
test "$(grep -Fc 'Toggle("Automatically Run Step 3 Harvesting Frames from Video", isOn: Binding(' main.swift)" = 1
if grep -Fq 'Automatically Run Step 3 after video is harvested' main.swift; then
    echo 'Obsolete single-mode checkbox wording remains.' >&2; exit 1
fi
grep -A12 -F 'private var automaticVisualToggle: some View {' main.swift | grep -Fq '.disabled(appBusy)'
grep -Fq 'activeAction.showsVisualExtraction(automatic: autoVisual)' main.swift
grep -Fq 'case .video: model.beginScreenCapture(onVideoReady: automaticHandler())' main.swift
grep -Fq 'func beginScreenCapture(sourceURL: String = "", onVideoReady: VideoReadyHandler? = nil)' main.swift
grep -Fq 'let suppliedURL = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)' main.swift
grep -Fq 'let linkField = NSTextField(string: suppliedURL)' main.swift
grep -Fq 'let linkLabel = NSTextField(labelWithString: "Source URL (optional)")' main.swift
grep -Fq 'sourceURL: cleanURL, title: recordingTitle' main.swift
if sed -n '/func beginScreenCapture(/,/func beginSystemAudioCapture(/p' main.swift | grep -Eq 'url = cleanURL|platform = source.platform|let suppliedURL = url\.'; then
    echo 'Recording attribution still uses direct-download form.' >&2; exit 1
fi
test "$(grep -Fc 'offerScreenCaptureFallback(for: link)' main.swift)" = 2
grep -Fq 'let failedURL = model.takeCaptureFallbackURL()' main.swift
grep -Fq 'model.beginScreenCapture(sourceURL: failedURL, onVideoReady: automaticHandler())' main.swift
grep -Fq 'Button("Cancel", role: .cancel) { _ = model.takeCaptureFallbackURL() }' main.swift
grep -Fq 'defer { pendingCaptureFallbackURL = nil }' main.swift
grep -Fq 'pendingCaptureFallbackURL = failedURL' main.swift
grep -A3 -F 'func download(onVideoReady:' main.swift | grep -Fq 'pendingCaptureFallbackURL = nil' 
grep -Fq 'PanelDisclosure(number: 2, tint: .green, isExpanded: $batch.expanded)' CreatorLibraryView.swift
grep -Fq 'PanelDisclosure(tint: .green, isExpanded: $batch.previewExpanded)' CreatorLibraryView.swift
grep -Fq 'stepNumber: activeAction.visualExtractionStepNumber(batchMode: presentation.batchMode)' main.swift
grep -Fq 'PanelDisclosure(number: stepNumber, tint: .purple, isExpanded: $expanded)' VisualKnowledgeView.swift
grep -Fq 'let stepNumber: Int' VisualKnowledgeView.swift
grep -Fq '!batchMode && self == .localVisual ? 2 : 3' CompactActionPolicy.swift
grep -Fq 'PanelDisclosure(tint: .orange, isExpanded: $presentation.donationExpanded)' main.swift
! grep -Fq 'PanelDisclosure(number: 4' main.swift
grep -Fq 'if showsVisualExtraction || visualKnowledge.busy' main.swift
grep -Fq 'Text("Love this FREE App?")' main.swift
# Founder commitment applies only once contribution payments are enabled; amounts stay informational.
giving_panel=$(awk '/private var donation: some View/{f=1} /private var content: some View/{f=0} f' main.swift)
grep -Fq 'Text("If our HartBeat OS Knowledge Harvester makes your life better, help us make the world and this app a little better.")' <<< "$giving_panel"
grep -Fq 'Text("We could have priced this app in the hundreds of dollars, with the potential to deliver thousands of dollars in productivity value. Instead, we chose to make it available to humanity for FREE — so those who need it can use it, and those who wish to give can support worthy causes.")' <<< "$giving_panel"
grep -Fq 'Text("When contributions are enabled, 11% of each contribution to this app will directly support Ehsan’s Unity & Peace Mission.")' <<< "$giving_panel"
grep -Fq 'Text("Support this app and Ehsan.ART’s Unity & Peace (UP World) Project.")' <<< "$giving_panel"
grep -Fq 'ForEach(["$1", "$5", "$20", "Other"]' <<< "$giving_panel"
grep -Fq 'Text("Suggested contributions. Payment options are not configured yet.")' <<< "$giving_panel"
grep -Fq 'Text("Contributions are voluntary. All features remain free.")' <<< "$giving_panel"
grep -Fq 'Link("Discover Ehsan.ART", destination: URL(string: "https://ehsan.art")!)' <<< "$giving_panel"
test "$(grep -Fc 'Link(' <<< "$giving_panel")" = 1
if grep -Eq 'Button\(|onTapGesture|openURL|https?://' <<< "$(grep -vF 'Link("Discover Ehsan.ART"' <<< "$giving_panel")"; then
    echo 'Unexpected interactive payment control or destination in the Pay it forward panel.' >&2; exit 1
fi
for guide in README.md ABOUT.md USER_GUIDE.md; do
    grep -Fq 'When contributions are enabled, 11% of each contribution to this app will directly support Ehsan’s Unity & Peace Mission.' "$guide"
done
grep -Fq 'Bundle.main.url(forResource: "HartBeatOS-KnowledgeHarvester", withExtension: "icns")' main.swift
grep -Fq 'Local Video — Intelligent Frame Harvester' main.swift
grep -Fq 'case .localVisual: presentation.visualExpanded = true; visualKnowledge.choose()' main.swift
grep -Fq 'isExpanded.toggle()' main.swift
grep -Fq '.contentShape(Rectangle())' main.swift
grep -Fq 'model.refreshWhisperOnLaunch()' main.swift
grep -Fq 'Bundle.main.url(forResource: "HartBeatOS-KnowledgeMultitool", withExtension: "png")' main.swift
grep -Fq 'KnowledgeMultitoolBadge()' main.swift
grep -Fq '.frame(width: 80, height: 95)' main.swift
grep -Fq '.rotationEffect(.degrees(15))' main.swift
# Correct only the bundled art's asymmetric rotated alpha bounds, not the fallback symbol.
badge_source=$(awk '/struct KnowledgeMultitoolBadge: View/{f=1} /enum HelpPage:/{f=0} f' main.swift)
grep -B1 -F '.offset(x: -12)' <<< "$badge_source" | grep -Fq '.rotationEffect(.degrees(15))'
test "$(grep -Fc '.offset(x: -12)' <<< "$badge_source")" = 1
grep -A1 -F 'Toggle("Batch Mode", isOn: $presentation.batchMode).toggleStyle(.checkbox)' main.swift | grep -Fq '.fixedSize(horizontal: true, vertical: false)' 
grep -Fq '.frame(width: 80, height: 104)' main.swift
grep -Fq 'HartBeatLogo().frame(width: 220, height: 81)' main.swift
# Give the feedback highlight its own space above the independently clickable logo.
grep -B1 -F 'FeedbackInvitationButton { openInformation(.feedback) }.disabled(appBusy)' main.swift | grep -Fq 'VStack(spacing: 8)'
grep -Fq 'All new output is saved inside this library. Parent folder is remembered.' main.swift
! grep -Fq 'The master folder is remembered.' main.swift
# The neutral entry point above the independent logo opens a local chooser,
# not a website or rating widget. About uses the same modeless window.
grep -B1 -A2 -F 'FeedbackInvitationButton { openInformation(.feedback) }.disabled(appBusy)' main.swift | grep -Fq 'HartBeatLogo().frame(width: 220, height: 81)'
grep -Fq 'static let reviewDestination = URL(string: "https://www.trustpilot.com/")!' InvitationBranding.swift
grep -Fq 'static let githubRepository = URL(string: "https://github.com/HartBeat-OS/knowledge-harvester")!' InvitationBranding.swift
grep -Fq 'static let githubIssues = URL(string: "https://github.com/HartBeat-OS/knowledge-harvester/issues")!' InvitationBranding.swift
review_source=$(awk '/struct FeedbackInvitationButton: View/{f=1} /struct FeedbackChooserView: View/{f=0} f' InvitationBranding.swift)
grep -Fq 'Button(action: onOpen)' <<< "$review_source"
grep -Fq 'ForEach(0..<5' <<< "$review_source"
grep -Fq 'Image(systemName: "star")' <<< "$review_source"
grep -Fq 'How useful is this app?' <<< "$review_source"
grep -Fq 'Share Feedback' <<< "$review_source"
grep -Fq 'No rating is displayed or submitted.' <<< "$review_source"
! grep -Eq 'Link\(|star\.fill|5\.0|App of the Year|TrustScore|URLSession|NSWorkspace|onAppear' <<< "$review_source"
chooser_source=$(awk '/struct FeedbackChooserView: View/{f=1} /struct InvitationArtwork/{f=0} f' InvitationBranding.swift)
grep -Fq 'Link(destination: destination)' <<< "$chooser_source"
grep -Fq 'option("Review on Trustpilot",' <<< "$chooser_source"
grep -Fq 'destination: HarvesterBrand.reviewDestination' <<< "$chooser_source"
grep -Fq 'option("Star on GitHub",' <<< "$chooser_source"
grep -Fq 'destination: HarvesterBrand.githubRepository' <<< "$chooser_source"
grep -Fq 'option("Report a Bug or Suggest a Feature",' <<< "$chooser_source"
grep -Fq 'destination: HarvesterBrand.githubIssues' <<< "$chooser_source"
grep -Fq 'Issues are public; omit private information.' <<< "$chooser_source"
grep -Fq 'homepage until our review profile is linked' <<< "$chooser_source"
grep -Fq 'All feedback is optional.' <<< "$chooser_source"
grep -Fq 'Button("Close") { onClose() }.keyboardShortcut(.cancelAction)' <<< "$chooser_source"
grep -Fq 'ScrollView {' <<< "$chooser_source"
grep -Fq '.padding(.trailing, 28)' <<< "$chooser_source"
! grep -Eq 'star\.fill|URLSession|NSWorkspace|onAppear|\.sheet\(' <<< "$chooser_source"
grep -Fq 'case .feedback: FeedbackChooserView(onClose: onClose)' main.swift
grep -A2 -F 'Button { onOpen(.feedback) }' main.swift | grep -Fq 'Label("Share Feedback"'
# Each header URL is distinct, and both use the same existing hover modifier.
logo_source=$(awk '/struct HartBeatLogo: View/{f=1} /struct KnowledgeMultitoolBadge: View/{f=0} f' main.swift)
grep -Fq 'Link(destination: URL(string: "https://hartbeatos.com")!)' <<< "$logo_source"
header_source=$(awk '/private var header: some View/{f=1} /private var automaticVisualToggle: some View/{f=0} f' main.swift)
grep -A2 -F 'HartBeatLogo().frame(width: 220, height: 81)' <<< "$header_source" | grep -Fq '.modifier(InvitationHotSurface())'
title_source=$(awk '/Link\(destination: HarvesterBrand.githubRepository\)/{f=1} /Text\(hartBeatVideoVersion\)/{f=0} f' <<< "$header_source")
grep -Fq 'Text("HartBeat OS\nKnowledge Harvester")' <<< "$title_source"
grep -Fq '.font(.title3.bold())' <<< "$title_source"
grep -Fq '.foregroundStyle(.primary)' <<< "$title_source"
grep -Fq '.multilineTextAlignment(.trailing)' <<< "$title_source"
grep -Fq '.modifier(InvitationHotSurface())' <<< "$title_source"
grep -Fq '.buttonStyle(.plain)' <<< "$title_source"
grep -Fq '.help("Visit the Knowledge Harvester public GitHub repository")' <<< "$title_source"
grep -A1 -F '.accessibilityHint("Opens the public GitHub repository in your browser.")' <<< "$header_source" | grep -Fq 'Text(hartBeatVideoVersion)'
expanded_branding=$(awk '/private var expandedHeaderBranding: some View/{f=1} /private var modeChoices: some View/{f=0} f' main.swift)
test "$(grep -Fc '.modifier(InvitationHotSurface())' <<< "$expanded_branding")" = 4
test "$(grep -Fc '.modifier(InvitationHotSurface())' <<< "$header_source")" = 5
# Branding collapses independently; the compact row retains original logo and app name.
compact_header=$(awk '/private var header: some View/{f=1} /\/\/ Keep the global controls on their own row/{f=0} f' main.swift)
grep -Fq 'if presentation.headerExpanded {' <<< "$compact_header"
grep -Fq 'expandedHeaderBranding' <<< "$compact_header"
grep -Fq '.overlay(alignment: .topLeading) { headerDisclosure }' <<< "$compact_header"
grep -Fq 'HartBeatLogo().frame(width: 180, height: 58)' <<< "$compact_header"
grep -Fq 'Text("Knowledge Harvester")' <<< "$compact_header"
grep -A5 -F 'Text("Knowledge Harvester")' <<< "$compact_header" | grep -Fq '.font(.system(size: 17, weight: .bold))'
grep -A5 -F 'Text("Knowledge Harvester")' <<< "$compact_header" | grep -Fq '.lineLimit(1)'
grep -A5 -F 'Text("Knowledge Harvester")' <<< "$compact_header" | grep -Fq '.minimumScaleFactor(0.85)'
grep -A5 -F 'Text(hartBeatVideoCompactVersion)' <<< "$compact_header" | grep -Fq '.font(.caption)'
grep -A5 -F 'Text(hartBeatVideoCompactVersion)' <<< "$compact_header" | grep -Fq '.foregroundStyle(.secondary)'
grep -A5 -F 'Text(hartBeatVideoCompactVersion)' <<< "$compact_header" | grep -Fq '.multilineTextAlignment(.trailing)'
grep -A5 -F 'Text(hartBeatVideoCompactVersion)' <<< "$compact_header" | grep -Fq '.fixedSize(horizontal: true, vertical: true)'
grep -A1 -F 'Spacer(minLength: 0)' <<< "$compact_header" | grep -Fq 'Text(hartBeatVideoCompactVersion)'
grep -Fq 'private let hartBeatVideoCompactVersion = InstalledRelease().compactHeaderLabel' main.swift
! grep -Eq 'FeedbackInvitationButton|KnowledgeMultitoolBadge|openInformation\(\.shareApp\)' <<< "$compact_header"
echo 'Compact header larger title and right-aligned bundle release caption source checks passed.' 
disclosure=$(awk '/private var headerDisclosure: some View/{f=1} /private var expandedHeaderBranding: some View/{f=0} f' main.swift)
grep -Fq 'presentation.toggleHeader()' <<< "$disclosure"
grep -Fq 'presentation.headerExpanded ? "chevron.down" : "chevron.right"' <<< "$disclosure"
grep -Fq '.accessibilityLabel(presentation.headerExpanded ? "Collapse header" : "Expand header")' <<< "$disclosure"
! grep -Eq 'executeSelected|\.download\(|beginScreenCapture|beginSystemAudioCapture|\.choose\(' <<< "$disclosure"
grep -Fq '@Published private var headerSession = CompactHeaderSession()' main.swift
grep -Fq 'var headerExpanded: Bool { headerSession.expanded }' main.swift
grep -Fq 'func toggleHeader() { headerSession.toggle() }' main.swift
grep -Fq 'private(set) var expanded = true' CompactActionPolicy.swift
! grep -Eq 'CompactHeaderPreference|hartbeatKnowledgeHeaderExpanded|@AppStorage.*headerExpanded' main.swift CompactActionPolicy.swift
grep -Fq 'sections: [presentation.headerExpanded, presentation.batchMode' main.swift
echo 'Collapsible branding header, original logo, expanded-on-launch session and structural fit trigger passed.' 
echo 'Neutral feedback chooser routes, optional links, independent logo and repository-title hover checks passed.'

# The seven native utility buttons (including header disclosure) and platform menu use the same fill transition.
test "$(grep -Fc '.buttonStyle(UtilityHoverButtonStyle())' main.swift)" = 7
grep -A1 -F 'Button { presentation.panel = .settings } label: { Label("Settings", systemImage: "gearshape") }' main.swift | grep -Fq '.buttonStyle(UtilityHoverButtonStyle())'
grep -A2 -F 'Label("Change Mode",' main.swift | grep -Fq '.buttonStyle(UtilityHoverButtonStyle())'
grep -A2 -F 'Label("Change Mode",' main.swift | grep -Fq '.disabled(appBusy)'
grep -A1 -F 'Button("Instructions") { openInformation(.instructions) }' main.swift | grep -Fq '.buttonStyle(UtilityHoverButtonStyle())'
grep -A1 -F 'Button("About") { openInformation(.about) }' main.swift | grep -Fq '.buttonStyle(UtilityHoverButtonStyle())'
utility_face=$(awk '/private struct UtilityHoverButtonFace/{f=1} /struct FeedbackInvitationButton: View/{f=0} f' InvitationBranding.swift)
grep -Fq 'private var hot: Bool { enabled && hover.active }' <<< "$utility_face"
grep -Fq 'HarvesterBrand.gold.opacity(pressed ? 0.84 : 1)' <<< "$utility_face"
grep -Fq '.foregroundStyle(hot ? Color.black' <<< "$utility_face"
grep -Fq '.background(RoundedRectangle(cornerRadius: 6).fill(fill))' <<< "$utility_face"
grep -Fq '.onHover { inside in hover.active = inside }' <<< "$utility_face"
grep -Fq '.onDisappear { hover.active = false }' <<< "$utility_face"
grep -Fq '.animation(reduceMotion ? nil : .easeInOut(duration: 0.10), value: hot)' <<< "$utility_face"
! grep -Eq '\.overlay|strokeBorder|scaleEffect|offset\(' <<< "$utility_face"
grep -A1 -F 'Button("Choose…") { model.chooseFolder() }' main.swift | grep -Fq '.buttonStyle(UtilityHoverButtonStyle())'
grep -A1 -F 'Button(model.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Paste" : "Clear") { model.pasteOrClearURL() }' main.swift | grep -Fq '.buttonStyle(UtilityHoverButtonStyle())'
download_setup=$(awk '/private var downloadSetup: some View/{f=1} /private var destination: some View/{f=0} f' main.swift)
if grep -Fq 'automaticVisualToggle' <<< "$download_setup"; then
    echo "Automatic Step 3 checkbox remains in URL input form." >&2; exit 1
fi
if grep -Fq 'Paste the video URL in Step 2, then click on the button below.' <<< "$download_setup"; then
    echo "Duplicate harvesting instruction in URL form." >&2; exit 1
fi
grep -Fq 'Paste the video URL in Step 2, then click on the button below.' <<< "$url_action"
test "$(grep -Fc 'Paste the video URL in Step 2, then click on the button below.' main.swift)" = 1
instruction_line=$(grep -nF 'Paste the video URL in Step 2, then click on the button below.' <<< "$url_action" | cut -d: -f1)
action_line=$(grep -nF 'actionControls' <<< "$url_action" | cut -d: -f1)
test "$instruction_line" -lt "$action_line"
if grep -Fq -e 'Paste a complete HTTPS video URL to enable downloading.' -e 'Paste the video source URL (https://...), then click the button below to harvest it.' -e 'Click the URL Video + Audio + Transcript button below to begin harvesting.' main.swift; then
    echo "Obsolete or redundant URL guidance remains." >&2; exit 1
fi
grep -Fq 'Menu {' <<< "$download_setup"
grep -Fq 'Picker("Direct-download source", selection: $model.platform)' <<< "$download_setup"
grep -Fq 'ForEach(platforms, id: \.self) { item in Text(platformName(item)).tag(item) }' <<< "$download_setup"
grep -Fq '.pickerStyle(.inline)' <<< "$download_setup"
grep -Fq 'UtilityHoverMenuLabel(title: platformName(model.platform))' <<< "$download_setup"
grep -Fq '.menuStyle(.borderlessButton)' <<< "$download_setup"
grep -Fq '.menuIndicator(.hidden)' <<< "$download_setup"
grep -Fq '.frame(width: 146)' <<< "$download_setup"
grep -Fq '.accessibilityValue(platformName(model.platform))' <<< "$download_setup"
grep -Fq '.disabled(appBusy)' <<< "$download_setup"
grep -Fq 'UtilityHoverButtonFace(label: HStack(spacing: 6)' InvitationBranding.swift
echo 'Six utility buttons and platform menu fill transitions, existing selection/actions, disabled state and reduce-motion checks passed.'

# Full-width colored panels and all six actions now share a fill-only hover
# surface. Preserve the original palette, action handlers, and selection.
colored_hover=$(awk '/struct ColoredButtonHoverSurface:|struct ColoredButtonHoverSurface</{f=1} /struct FeedbackInvitationButton: View/{f=0} f' InvitationBranding.swift)
grep -Fq 'private var hot: Bool { enabled && hover.active }' <<< "$colored_hover"
grep -Fq '.onHover { inside in hover.active = inside }' <<< "$colored_hover"
grep -Fq '.onDisappear { hover.active = false }' <<< "$colored_hover"
grep -Fq '.animation(reduceMotion ? nil : .easeInOut(duration: 0.10), value: hot)' <<< "$colored_hover"
! grep -Eq '\.overlay|strokeBorder|scaleEffect|offset\(' <<< "$colored_hover"
panel_style=$(awk '/private struct PanelHeaderStyle: ButtonStyle/{f=1} /private struct PersistentActionButtonStyle: ButtonStyle/{f=0} f' main.swift)
action_style=$(awk '/private struct PersistentActionButtonStyle: ButtonStyle/{f=1} /private struct ReelToReelIcon: Shape/{f=0} f' main.swift)
grep -Fq 'ColoredButtonHoverSurface { hot in' <<< "$panel_style"
grep -Fq '(hot ? 0.36 : 0.21)' <<< "$panel_style"
grep -Fq 'ColoredButtonHoverSurface { hot in' <<< "$action_style"
grep -Fq 'darkInk ? $0 + (1 - $0) * 0.26 : $0 * 0.80' <<< "$action_style"
grep -Fq 'hoverFill = hoverColor ?? Color(red: adjust(red), green: adjust(green), blue: adjust(blue))' <<< "$action_style"
# Only lime and amber override the default hover color.
test "$(grep -Fc 'hoverColor: Color(red:' main.swift)" = 2
grep -Fq '.fill((hot ? hoverFill : fill).opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1.0) : 0.38))' <<< "$action_style"
grep -Fq '.foregroundStyle(isEnabled ? ink : Color.primary.opacity(0.85))' <<< "$action_style"
! grep -Eq '\.overlay|strokeBorder|scaleEffect|offset\(' <<< "$panel_style$action_style"
grep -Fq 'case .download: return .init(red: HarvesterBrand.urlVideoRGB.red, green: HarvesterBrand.urlVideoRGB.green, blue: HarvesterBrand.urlVideoRGB.blue, darkInk: true, hoverColor: Color(red: 0.36, green: 0.62, blue: 0.04))' main.swift
grep -Fq 'case .video: return .init(red: 0.86, green: 0.15, blue: 0.20, darkInk: false)' main.swift
grep -Fq 'case .local: return .init(red: 0.00, green: 0.40, blue: 0.84, darkInk: false)' main.swift
grep -Fq 'case .audio: return .init(red: 1.0, green: 0.68, blue: 0.20, darkInk: true, hoverColor: Color(red: 0.88, green: 0.40, blue: 0.04))' main.swift
grep -Fq 'case .screenshot: return .init(red: 1.0, green: 0.40, blue: 0.70, darkInk: true)' main.swift
grep -Fq 'case .localVisual: return .init(red: 0.49, green: 0.22, blue: 0.65, darkInk: false)' main.swift
grep -Fq '.buttonStyle(PanelHeaderStyle(tint: tint))' main.swift
grep -Fq '.buttonStyle(style(activeAction)).disabled(activeDisabled)' main.swift
grep -Fq '.buttonStyle(style(action))' main.swift
grep -Fq 'Button { executeSelected() } label:' main.swift
grep -Fq 'presentation.choose(action)' main.swift
grep -Fq '.accessibilityValue(!presentation.batchMode && presentation.selected == action ? "Selected" : "Not selected")' main.swift
echo 'Colored section and action hover states, preserved palette/action routes, and disabled/reduced motion checks passed.'

grep -Fq '.help("The Swiss Army Knife of Knowledge Harvesting")' main.swift
# Main window can be enlarged or reduced independent of expanded panels.
main_window=$(awk '/^    var body: some View \{/ {f=0} /ScrollView\(\.vertical\) \{/ {f=1} /\/\/ Modeless information windows/ {f=0} f' main.swift)
grep -Fq 'ScrollView(.vertical) {' <<< "$main_window"
grep -Fq 'content.frame(maxWidth: .infinity, alignment: .leading)' <<< "$main_window"
grep -Fq '.safeAreaInset(edge: .top, spacing: 0)' <<< "$main_window"
grep -Fq 'ProcessingProgressView(session: session)' <<< "$main_window"
grep -Fq '.frame(minWidth: 560, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)' <<< "$main_window"
grep -Fq '.defaultSize(width: 560, height: 540)' main.swift
grep -Fq '.windowResizability(.contentMinSize)' main.swift
if grep -Eq 'CompactHeightKey|measuredHeight|\.windowResizability\(\.contentSize\)|\.frame\(width: 560, height:' main.swift; then
    echo 'Content-driven fixed main window sizing remains.' >&2; exit 1
fi
grep -Fq 'Toggle("Automatically Resize Window to Fit Content", isOn: $appearance.automaticallyResizeWindow)' main.swift
grep -Fq 'MainWindowFitPolicy.enabled()' main.swift
grep -Fq 'MainWindowFitProbe(enabled: appearance.automaticallyResizeWindow,' <<< "$main_window"
grep -Fq 'suspended: appBusy || processingSession != nil || model.isCapturing || model.isCapturingSystemAudio ||' <<< "$main_window"
grep -Fq 'window.setFrame(target, display: true, animate: !reduceMotion)' MainWindowFitView.swift
grep -Fq 'NSWindow.willStartLiveResizeNotification' MainWindowFitView.swift
grep -Fq 'guard !window.inLiveResize, !window.isMiniaturized,' MainWindowFitView.swift
grep -Fq 'screen.visibleFrame' MainWindowFitView.swift
# Instructions and About live in a pinned footer outside the scroll viewport.
fixed_footer=$(awk '/private var footer: some View/{f=1} /^    var body: some View/{f=0} f' main.swift)
grep -Fq 'Button("Instructions") { openInformation(.instructions) }' <<< "$fixed_footer"
grep -Fq 'Button("About") { openInformation(.about) }' <<< "$fixed_footer"
grep -Fq '.fixedSize(horizontal: false, vertical: true)' <<< "$fixed_footer"
grep -Fq '.layoutPriority(1)' <<< "$fixed_footer"
grep -Fq 'MainWindowFitGeometry(footerHeight: geometry.size.height)' <<< "$fixed_footer"
grep -Fq 'MainWindowFitGeometry(bodyHeight: geometry.size.height)' <<< "$main_window"
grep -Fq 'MainWindowFitGeometry(viewportHeight: geometry.size.height)' <<< "$main_window"
grep -Fq '.fixedSize(horizontal: false, vertical: true)' <<< "$main_window"
grep -Fq 'layout: windowFitLayout, geometry: presentation.fitGeometry,' <<< "$main_window"
grep -Fq '.onPreferenceChange(MainWindowFitGeometryKey.self)' <<< "$main_window"
grep -Fq '            footer' <<< "$main_window"
grep -Fq 'geometry.isValid else { return }' MainWindowFitView.swift
grep -Fq 'current.size.height - geometry.viewportHeight' MainWindowFitPolicy.swift
grep -Fq 'geometry.bodyHeight + reserved + fittingClearance' MainWindowFitPolicy.swift
grep -Fq 'if checking { cancelFit() }' MainWindowFitView.swift
grep -Fq 'intent.verifyAfterFit()' MainWindowFitView.swift
echo 'Native resizable main window, measured full body/viewport/footer fit, bounded verification and vertical scrolling source checks passed.'
test -s Resources/HartBeatOS-KnowledgeMultitool.png
grep -Fq 'HartBeatOS-KnowledgeMultitool.png" | /usr/bin/shasum -a 256 -c -' build-mac.sh
grep -Fq 'HartBeatOS-KnowledgeMultitool.png" | /usr/bin/shasum -a 256 -c -' install-mac.sh
echo 'Compact interface source checks passed (default Single Mode, full-width headers, section order/colors, startup check, enlarged multitool branding).'
# Recording animation starts only from the native recording-start delegate.
grep -Fq 'item.button?.title = "Starting Capture…"' Capture.swift
grep -Fq 'Task { @MainActor in self.started() }' Capture.swift
sed -n '/private func didStart()/,/private func makeRecordingDot/p' Capture.swift | grep -Fq 'beginRecordingIndicator()'
test "$(grep -c 'beginRecordingIndicator()' Capture.swift)" = 2
grep -Fq 'ProcessInfo.processInfo.systemUptime - started' Capture.swift
grep -Fq 'NSWorkspace.shared.accessibilityDisplayShouldReduceMotion' Capture.swift
grep -Fq 'guard !Task.isCancelled, let self, self.state == .recording' Capture.swift
grep -Fq 'button.title = "Stop Capture · " + sample.elapsed' Capture.swift
grep -Fq 'item?.button?.title = "Saving Capture…"' Capture.swift
grep -Fq 'recordingIndicatorTask?.cancel()' Capture.swift
grep -Fq 'item?.button?.image = nil' Capture.swift
for method in 'func stop()' 'private func streamEnded(' 'private func fail(' 'private func finish('; do
  sed -n "/$method/,/^    }/p" Capture.swift | grep -Fq 'endRecordingIndicator()'
done
grep -Fq '"$ROOT/Tests/RecordingIndicatorPolicyTests.swift"' build-mac.sh
echo 'Screen recording indicator lifecycle wiring checks passed.'

# Model management belongs in Settings, not the daily action list or creator workspace.
if grep -nE 'case .*screenshot, whisper|case \.whisper: model\.|showWhisperManager|openModelManager' CompactActionPolicy.swift main.swift CreatorLibraryView.swift; then
    echo 'Unexpected standalone Whisper action or shortcut.' >&2
    exit 1
fi
grep -A3 -F 'case .settings:' main.swift | grep -Fq 'DownloaderSettingsView(appearance: appearance, model: model, whisperManager: whisperManager,'
grep -Fq 'onOpenWhisper()' main.swift
grep -Fq 'presentation.pendingWhisperWindow = true' main.swift
grep -Fq 'whisperWindow.show(model: model, manager: whisperManager, onClosed:' main.swift
grep -Fq 'owner.panel = .settings' main.swift
grep -Fq '.disabled(whisperWindow.isPresented || presentation.pendingWhisperWindow)' main.swift
grep -Fq 'Button("Refresh") { model.refreshWhisper() }.disabled(whisperManager.running || model.busy)' main.swift
grep -Fq 'showWhisperSettings = true' main.swift
# The main window's content must not expose model readiness or Refresh.
if sed -n '/private var content: some View {/,/^    var body: some View {/p' main.swift | grep -E 'whisperReadiness|refreshWhisper|WhisperModelManagerView'; then
    echo 'Whisper controls remain in main content.' >&2
    exit 1
fi
echo 'Settings-only Whisper placement checks passed.'
# Single and batch entry points use the derived fixed library, never the raw parent.
grep -Fq 'Label("Destination Parent Folder", systemImage: "folder")' main.swift
grep -Fq 'var folder: String { LibraryDestination.library(in: masterFolder).path }' main.swift
grep -Fq 'model.$masterFolder.dropFirst()' main.swift
grep -Fq 'try LibraryDestination.prepare(path: destination)' CreatorLibraryView.swift
grep -Fq 'try LibraryDestination.prepare(path: destination)' VisualKnowledgeView.swift
grep -Fq 'root.appendingPathComponent(LocalMediaOrigin.transcriptFolder' main.swift
grep -Fq 'CreatorLibraryStorage.unusedName(root: local, base: origin.title)' main.swift
grep -Fq 'LocalMediaOrigin.writeReceipt(in: stage' main.swift
grep -Fq 'fm.moveItem(at: stage, to: outputFolder)' main.swift
grep -Fq 'automatic ? parent : dest.appendingPathComponent(LocalMediaOrigin.frameFolder' VisualKnowledgeEngine.swift
grep -Fq 'LocalMediaOrigin.matchingTranscript(for: actualVideo' VisualKnowledgeEngine.swift
grep -Fq 'automatic: true' CreatorLibraryView.swift
grep -Fq 'automatic: automatic, attributions: references' VisualKnowledgeView.swift
grep -Fq 'Source attribution (optional)' VisualKnowledgeView.swift
if grep -Fq 'NSSavePanel()' main.swift; then
    echo 'Local transcript output must stay in the branded library.' >&2
    exit 1
fi
echo 'Destination Parent Folder wiring checks passed.'
# Still-image output is separate from video and audio recording folders.
grep -Fq 'LibraryDestination.screenShotsFolder(path: destination)' StillCapture.swift
grep -Fq 'static let screenShotsName = "Screen Shots"' LibraryDestination.swift
grep -Fq 'LibraryDestination.screenShotsName' main.swift
if grep -Fq 'ScreenCaptures' main.swift StillCapture.swift; then
    echo 'Old screenshot output name remains in active capture code.' >&2
    exit 1
fi
echo 'Screen Shots destination wiring checks passed.'
# Selecting the action is separate from capturing, and both capture modes save
# before copying. Never copy in the picker, on cancellation or on save failure.
grep -Fq 'case .screenshot: return "Screen Shot"' main.swift
grep -Fq 'case .screenshot: model.captureStillImage()' main.swift
grep -Fq 'case .cancel: return nil' StillCapture.swift
grep -Fq 'ScreenshotOutput.saveOutputs(originalPNG: png, in: folder, stem: stem' StillCapture.swift
grep -Fq 'ScreenshotOutput.copyPNG(imageData, to: .general)' StillCapture.swift
grep -Fq 'saved.copiedToClipboard' main.swift
grep -Fq 'if saved.copyRequested {' main.swift
grep -Fq 'Clipboard unchanged.' main.swift
grep -Fq 'NSButton(checkboxWithTitle: "Automatically copy original screenshot to clipboard"' StillCapture.swift
grep -Fq 'copyTransparent.state = clipboardChoice == .transparent ? .on : .off' StillCapture.swift
grep -Fq 'ScreenshotOutput.rememberClipboardChoice(clipboardChoice)' StillCapture.swift
grep -Fq 'clipboardChoice: clipboardChoice,' StillCapture.swift
grep -Fq 'clipboardChoice: ClipboardChoice = .none' ScreenshotOutput.swift
grep -Fq 'case .original: copied = copy(originalPNG)' ScreenshotOutput.swift
grep -Fq 'if sender === copyOriginal { copyTransparent.state = .off }' StillCapture.swift
grep -Fq 'if !copyTransparent.isEnabled { copyTransparent.state = .off }' StillCapture.swift
grep -Fq 'if savedFormats.contains(.transparent)' ScreenshotOutput.swift
echo 'Screen Shot action and mutually exclusive opt-in clipboard wiring checks passed.'
# Native screenshot checkbox, preference and successful-result-only Finder wiring.
grep -Fq 'NSButton(checkboxWithTitle: "Open destination folder after capture"' StillCapture.swift
grep -Fq 'openFolder.state = ScreenshotOutput.shouldOpenFolder() ? .on : .off' StillCapture.swift
grep -Fq 'alert.accessoryView = accessory' StillCapture.swift
grep -Fq 'ScreenshotOutput.rememberOpenFolder(openFolderAfterCapture)' StillCapture.swift
grep -Fq 'saved.openDestinationIfRequested(using: { NSWorkspace.shared.open($0) })' main.swift
echo 'Screenshot folder checkbox and Finder wiring checks passed.'
grep -Fq 'NSButton(checkboxWithTitle: "PNG — Original Quality"' StillCapture.swift
grep -Fq 'NSButton(checkboxWithTitle: "JPG — Compressed Image"' StillCapture.swift
grep -Fq 'NSButton(checkboxWithTitle: "Intelligent Background Removal — Transparent PNG"' StillCapture.swift
grep -Fq 'guard !selectedFormats.isEmpty' StillCapture.swift
grep -Fq 'ScreenshotOutput.rememberFormats(selectedFormats)' StillCapture.swift
test "$(grep -c 'SCScreenshotManager.captureImage' StillCapture.swift)" = 1
grep -Fq 'VNGenerateForegroundInstanceMaskRequest()' ScreenshotImageCodec.swift
grep -Fq 'croppedToInstancesExtent: false' ScreenshotImageCodec.swift
grep -Fq 'copy(originalPNG)' ScreenshotOutput.swift
grep -Fq 'NSButton(radioButtonWithTitle: BackgroundRemovalMode.graphics.title' StillCapture.swift
grep -Fq 'NSButton(radioButtonWithTitle: BackgroundRemovalMode.photos.title' StillCapture.swift
grep -Fq 'graphics.isEnabled = sender.state == .on' StillCapture.swift
grep -Fq 'photos.isEnabled = sender.state == .on' StillCapture.swift
grep -Fq 'let backgroundMode = controls.selectedMode' StillCapture.swift
grep -Fq 'alert.beginSheetModal(for: previousWindow)' StillCapture.swift
grep -Fq 'previousWindow.makeKeyAndOrderFront(nil)' StillCapture.swift
test "$(grep -n 'defer {' StillCapture.swift | head -1 | cut -d: -f1)" -lt "$(grep -n 'let alert = NSAlert()' StillCapture.swift | cut -d: -f1)"
if grep -E 'NSPopUpButton|alert.runModal' StillCapture.swift; then
    echo 'Detached modal or popup mode selection remains.' >&2; exit 1
fi
grep -Fq 'if selectedFormats.contains(.transparent) { backgroundMode.remember() }' StillCapture.swift
grep -Fq 'removeBackground(fromPNG: png, mode: backgroundMode)' StillCapture.swift
grep -Fq 'BackgroundMatting.graphics(' ScreenshotImageCodec.swift
grep -Fq 'BackgroundMatting.photos(' ScreenshotImageCodec.swift
grep -Fq 'mode: BackgroundRemovalMode = .graphics' ScreenshotImageCodec.swift
if grep -E '\.automatic|requireGraphicPalette' BackgroundRemoval.swift ScreenshotImageCodec.swift StillCapture.swift; then
    echo 'Automatic mode routing remains.' >&2; exit 1
fi
grep -Fq '"$ROOT/Tests/BackgroundRemovalTests.swift"' build-mac.sh
echo 'Screenshot output-format and local intelligent background-mode wiring checks passed.'

# Explicit microphone access only in the opt-in recording path. OS/file-picker prompts remain a GUI test.
test "$(grep -l 'AVCaptureDevice.requestAccess(for: .audio)' ./*.swift | wc -l | tr -d ' ')" = 1
grep -Fq 'if options.includesMicrophone { try await authorizeMicrophone() }' Capture.swift

# Both the batch and per-video extraction APIs must declare the manual/automatic route.
grep -Fq 'automatic: Bool = false, supplied: LocalSourceAttribution = .init(),' VisualKnowledgeEngine.swift
grep -Fq 'automatic: automatic, supplied: attributions[file] ?? .init(),' VisualKnowledgeEngine.swift
grep -Fq 'copySourceVideo: copySourceVideo, progress: progress)' VisualKnowledgeEngine.swift

# Identical fresh defaults in UI and automatic/batch settings; optional copy is not persistent.
grep -Fq 'static let defaultMode: VisualMode = .hybrid' VisualKnowledgePolicy.swift
grep -Fq 'static let defaultSensitivity: VisualSensitivity = .detailed' VisualKnowledgePolicy.swift
grep -Fq 'static let defaultInterval = 5' VisualKnowledgePolicy.swift
grep -Fq 'private var mode: VisualMode = VisualOptions.defaultMode' VisualKnowledgeView.swift
grep -Fq 'private var sensitivity: VisualSensitivity = VisualOptions.defaultSensitivity' VisualKnowledgeView.swift
grep -Fq 'private var interval = VisualOptions.defaultInterval' VisualKnowledgeView.swift
grep -Fq '@Published var copySourceVideo = false' VisualKnowledgeView.swift
grep -Fq 'let copyVideo = !automatic && copySourceVideo' VisualKnowledgeView.swift
grep -Fq 'copySourceVideo = false' VisualKnowledgeView.swift
grep -Fq 'Toggle("Copy original source video into the destination folder", isOn: $model.copySourceVideo)' VisualKnowledgeView.swift
grep -Fq 'let shouldCopySourceVideo = !automatic && copySourceVideo' VisualKnowledgeEngine.swift
grep -Fq 'guard originalDigest == copiedDigest' VisualKnowledgeEngine.swift

# Global mode chooser is adjacent to Batch Mode and Settings, not attached to
# the colored execution buttons. Mode selection never starts an action.
header_controls=$(awk '/private var header: some View/{f=1} /private var modeChoices: some View/{f=0} f' main.swift)
batch_line=$(grep -nF 'Toggle("Batch Mode", isOn: $presentation.batchMode)' <<< "$header_controls" | cut -d: -f1)
change_line=$(grep -nF 'Label("Change Mode", systemImage:' <<< "$header_controls" | cut -d: -f1)
settings_line=$(grep -nF 'Label("Settings", systemImage:' <<< "$header_controls" | cut -d: -f1)
test "$batch_line" -lt "$change_line" && test "$change_line" -lt "$settings_line"
test "$(grep -Fc 'Label("Change Mode", systemImage:' main.swift)" = 1
grep -Fq 'if presentation.menuExpanded && !appBusy {' <<< "$header_controls"
grep -Fq 'modeChoices' <<< "$header_controls"
mode_choices=$(awk '/private var modeChoices: some View/{f=1} /private var automaticVisualToggle: some View/{f=0} f' main.swift)
grep -Fq 'ForEach(KnowledgeAction.allCases)' <<< "$mode_choices"
grep -Fq 'guard !appBusy else { return }' <<< "$mode_choices"
grep -Fq 'presentation.batchMode = false' <<< "$mode_choices"
grep -Fq 'presentation.choose(action)' <<< "$mode_choices"
grep -Fq '.disabled(appBusy)' <<< "$mode_choices"
! grep -Eq 'executeSelected|\.download\(|beginScreenCapture|beginSystemAudioCapture|transcriptOnly|captureStillImage' <<< "$mode_choices"
mode_action=$(awk '/private var actionControls: some View/{f=1} /private var urlVideoActionPanel: some View/{f=0} f' main.swift)
grep -Fq 'Button { executeSelected() } label:' <<< "$mode_action"
grep -Fq '}.frame(maxWidth: .infinity)' <<< "$mode_action"
grep -Fq 'Label("How It Works", systemImage: "info.circle")' <<< "$mode_action"
! grep -Eq 'menuExpanded|Change Mode|KnowledgeAction.allCases' <<< "$mode_action"
mode_panels=$(awk '/private var actions: some View/{f=1} /private var donation: some View/{f=0} f' main.swift)
! grep -Eq 'menuExpanded|modeChoices|KnowledgeAction.allCases' <<< "$mode_panels"
grep -Fq '@Published var batchMode = false {' main.swift
grep -Fq 'if batchMode != oldValue {' main.swift
grep -Fq 'pendingURLFieldFocus = false' main.swift
echo 'Global header Change Mode, six existing choices, selection-only route, disabled state, and full-width contextual actions passed.'

# URL mode has one shared lime color family across choice, active action, and both panels.
grep -Fq 'static let urlVideoRGB = (red: 0.70, green: 0.90, blue: 0.20)' InvitationBranding.swift
grep -Fq 'static let urlVideoTint = Color(red: urlVideoRGB.red, green: urlVideoRGB.green, blue: urlVideoRGB.blue)' InvitationBranding.swift
grep -Fq '.background(HarvesterBrand.urlVideoTint.opacity(0.21))' <<< "$url_action"
grep -Fq '.fill(HarvesterBrand.urlVideoTint.opacity(0.07))' <<< "$url_action"
! grep -Fq 'Color.green' <<< "$url_action"
grep -Fq 'tint: HarvesterBrand.urlVideoTint' IllustratedInstructions.swift
disabled_policy=$(awk '/private var activeDisabled: Bool/{f=1} /private func label\(/{f=0} f' main.swift)
grep -Fq 'return appBusy' <<< "$disabled_policy"
grep -Fq 'if model.isCapturing || model.isCapturingSystemAudio { return false }' <<< "$disabled_policy"
! grep -Fq 'validDownloadURL' <<< "$disabled_policy"
execution=$(awk '/private func executeSelected\(/{f=1} /private func platformName\(/{f=0} f' main.swift)
grep -Fq 'guard !appBusy else { return }' <<< "$execution"
grep -Fq 'guard validDownloadURL else {' <<< "$execution"
grep -Fq 'presentation.setupExpanded = true' <<< "$execution"
grep -Fq 'presentation.pendingURLFieldFocus = true' <<< "$execution"
grep -Fq 'model.download(onVideoReady: automaticHandler())' <<< "$execution"
grep -Fq '@FocusState private var urlFieldFocused: Bool' main.swift
grep -Fq '.focused($urlFieldFocused)' main.swift
grep -Fq '.onAppear { focusDownloadURLIfRequested() }' main.swift
grep -Fq 'DirectDownloadActionPolicy.validURL(model.url)' main.swift
grep -Fq '}.buttonStyle(style(activeAction)).disabled(activeDisabled)' main.swift
grep -Fq '}.buttonStyle(style(action))' main.swift
echo 'Shared URL lime palette, idle hover, guarded URL entry focus, real busy/stop state and separate Batch colors passed.'
