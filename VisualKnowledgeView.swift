import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
final class VisualKnowledgeModel: ObservableObject {
    @Published var inputs: [URL] = []
    @Published var attributions: [URL: LocalSourceAttribution] = [:]
    @Published var externalInputs: [URL] = []
    @Published var attributionExpanded = false
    // Explicit consent for this manual run only; never persisted or used by automatic workflows.
    @Published var copySourceVideo = false
    @Published var busy = false { didSet { if !busy { processing = nil } } }
    @Published private(set) var processing: ProcessingSession?
    @Published var status = "Choose existing video files to begin."
    @Published var results: [URL] = []
    private var task: Task<Void, Never>?

    func choose() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.movie, .video]
        panel.message = "Choose authorized existing video files (up to 20 per run)."
        guard panel.runModal() == .OK else { return }
        guard panel.urls.count <= VisualPolicy.maxInputs else { status = "Select at most 20 videos per run."; return }
        inputs = panel.urls
        externalInputs = inputs.filter { LocalMediaOrigin.inspect($0).associatedFolder == nil }
        attributions = [:]
        results = []
        status = ""
    }
    func startAutomatic(video: URL, destination: String, options: VisualOptions, openDestination: Bool, session: ProcessingSession) {
        guard !busy else { return }
        inputs = [video]
        externalInputs = []
        attributions = [:]
        results = []
        start(destination: destination, options: options, openDestination: openDestination, existingSession: session, automatic: true)
    }

    func start(destination: String, options: VisualOptions, openDestination: Bool, existingSession: ProcessingSession? = nil, automatic: Bool = false) {
        guard !busy, !inputs.isEmpty, inputs.count <= VisualPolicy.maxInputs else { return }
        let library: String
        do { library = try LibraryDestination.prepare(path: destination).path }
        catch { status = "Library unavailable: " + error.localizedDescription; return }
        let files = inputs
        let copyVideo = !automatic && copySourceVideo
        let references = automatic ? [:] : attributions
        guard references.values.allSatisfy(\.valid) else { status = "Enter valid source names and HTTP(S) URLs, or leave them blank."; return }
        let model = options.timestampTranscript ? VideoModel.localWhisperModel() : nil
        busy = true; results = []
        status = "Preparing video frame harvesting…"
        let session = existingSession ?? ProcessingSession("Preparing video frame harvesting")
        processing = session
        let reporter: @Sendable (String, Double) async -> Void = { [weak self] message, fraction in
            await self?.update(status: message, progress: fraction)
        }
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let result = await VisualKnowledgeEngine.processFiles(files, destination: library, options: options,
                                                                  whisperModel: model, session: session, generateMissingTranscript: !automatic, automatic: automatic, attributions: references, copySourceVideo: copyVideo, report: reporter)
            await self?.finish(result: result, automatic: automatic, openDestination: openDestination)
        }
    }
    private func update(status: String, progress: Double) {
        self.status = status
    }
    private func finish(result: VisualBatchResult, automatic: Bool, openDestination: Bool) {
        results = result.outputs
        status = result.summary
        let action = VisualCompletionPolicy.singleAction(outputs: result.outputs, automatic: automatic,
            cancelled: result.cancelled || Task.isCancelled, enabled: openDestination)
        busy = false
        copySourceVideo = false
        task = nil
        switch action {
        case .some(.open(let folder)):
            if !NSWorkspace.shared.open(folder) {
                status += "\nPackages saved; Finder could not open the destination folder. Use Show Packages."
            }
        case .some(.reveal(let packages)):
            NSWorkspace.shared.activateFileViewerSelecting(packages)
        case .none:
            break
        }
    }
    func cancel() {
        task?.cancel()
        status = "Cancelling after the current frame harvesting or transcription step…"
    }
    func reveal() { if !results.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(results) } }
}

struct VisualKnowledgeView: View {
    @ObservedObject var model: VisualKnowledgeModel
    let stepNumber: Int
    let destination: String
    let otherBusy: Bool
    @Binding var expanded: Bool
    let allowsManualSelection: Bool
    let showHowItWorks: Bool
    let onHowItWorks: () -> Void
    @AppStorage("ivkeMode") private var mode: VisualMode = VisualOptions.defaultMode
    @AppStorage("ivkeSensitivity") private var sensitivity: VisualSensitivity = VisualOptions.defaultSensitivity
    @AppStorage("ivkeInterval") private var interval = VisualOptions.defaultInterval
    @AppStorage("ivkeFormat") private var format: VisualImageFormat = .jpeg
    @AppStorage("ivkeOCR") private var recognizeText = true
    @AppStorage("ivkeTimestampTranscript") private var timestampTranscript = true
    @AppStorage("ivkeZip") private var zip = true
    @AppStorage("ivkeFullEvidence") private var fullEvidence = false
    @AppStorage(VisualCompletionPolicy.openDestinationKey) private var openDestination = true
    private var options: VisualOptions {
        VisualOptions(mode: mode, sensitivity: sensitivity, interval: min(600, max(1, interval)),
                      format: format, recognizeText: recognizeText, timestampTranscript: timestampTranscript, zip: zip, includeMedia: fullEvidence)
    }

    var body: some View {
        PanelDisclosure(number: stepNumber, tint: .purple, isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            if allowsManualSelection || model.busy {
                                Text(model.inputs.count == 1 ? "1 video selected" : "\(model.inputs.count) videos selected")
                                    .font(.headline)
                                if !model.inputs.isEmpty {
                                    Text(model.inputs.map(\.lastPathComponent).joined(separator: ", "))
                                        .font(.callout).lineLimit(3)
                                        .help(model.inputs.map(\.path).joined(separator: "\n"))
                                        .textSelection(.enabled)
                                }
                            } else {
                                Text("Video will be selected automatically").font(.headline)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .trailing, spacing: 4) {
                            if allowsManualSelection {
                                Button("Choose Videos…") { model.choose() }
                            }
                            if showHowItWorks {
                                Button(action: onHowItWorks) {
                                    Label("How It Works", systemImage: "info.circle").font(.caption)
                                }.buttonStyle(.link)
                                .help("Learn how the Intelligent Video Frame Harvester works")
                            }
                        }
                    }
                    if allowsManualSelection && !model.externalInputs.isEmpty {
                        Button {
                            model.attributionExpanded.toggle()
                        } label: {
                            Label("Source attribution (optional)", systemImage: model.attributionExpanded ? "chevron.down" : "chevron.right")
                        }.buttonStyle(.plain)
                        if model.attributionExpanded {
                            ForEach(model.externalInputs, id: \.self) { file in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(file.lastPathComponent).font(.caption).lineLimit(1)
                                    TextField("Source Platform or name (Local / Unknown)", text: Binding(
                                        get: { model.attributions[file]?.label ?? "" },
                                        set: { value in
                                            var source = model.attributions[file] ?? .init()
                                            source.label = value
                                            model.attributions[file] = source
                                        }))
                                    TextField("Original Source URL (optional)", text: Binding(
                                        get: { model.attributions[file]?.reference ?? "" },
                                        set: { value in
                                            var source = model.attributions[file] ?? .init()
                                            source.reference = value
                                            model.attributions[file] = source
                                        }))
                                }.padding(.vertical, 3)
                            }
                            Text("Blank fields mean Local / Unknown. A recognized URL host identifies the platform; no URL is downloaded.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Picker("Mode", selection: $mode) {
                        ForEach(VisualMode.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                    if mode.usesChanges {
                        Picker("Sensitivity", selection: $sensitivity) {
                            ForEach(VisualSensitivity.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                        Text("Samples visual changes every second. Stable changes are preferred. No cloud or vision LLM required.").font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Use on-device text recognition (OCR) and include snapshot text in ZIP", isOn: $recognizeText)
                    Text("Accuracy notice: Frame extraction is selective and approximate. Some frames, slides or important details may be missed; 100% capture is not guaranteed. Verify important information against the original video before relying on the extracted results.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if mode.usesInterval {
                        Stepper("Snapshot interval: " + String(options.interval) + " seconds", value: $interval, in: 1...600)
                    }
                    Picker("Image format", selection: $format) {
                        ForEach(VisualImageFormat.allCases) { item in Text(item.rawValue).tag(item) }
                    }.pickerStyle(.segmented)
                    Toggle("Generate transcript if missing (Whisper)", isOn: $timestampTranscript)
                    Text("Existing library transcripts and timed cues are reused. Older plain-only transcripts stay plain. A manual harvest can generate missing speech; automatic frame harvesting never retries transcription.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Create AI Knowledge Feed Package ZIP", isOn: $zip)
                    if zip {
                        Toggle("Complete Knowledge Package — include source video and available audio", isOn: $fullEvidence)
                        Text(fullEvidence ? "Full evidence: includes the selected video and available associated audio. Expect roughly the source media size in extra ZIP bytes, plus temporary verification space. Review before sharing." : "Compact AI package: transcripts, raw captions, descriptions, status/identity, image index, all snapshots, optional OCR and verified file manifest.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Manual harvests use the Intelligent Video Frame Harvester folder. Automatic harvests stay beside the acquired video. Originals are never altered. Nothing is uploaded automatically.").font(.caption).foregroundStyle(.secondary)
                    if allowsManualSelection {
                        Toggle("Copy original source video into the destination folder", isOn: $model.copySourceVideo)
                            .help("Optional for this manual run only. Copies each original into its own package’s Source Video folder, outside the AI Feed ZIP. Requires additional storage; originals are never altered.")
                    }
                    Toggle("Open destination folder after Step \(stepNumber)", isOn: $openDestination)
                        .help("Open the completed media folder or knowledge package in Finder after harvesting; Batch Mode opens its library only when finished.")
                }.disabled(otherBusy || model.busy)
                if model.busy {
                    Button("Cancel") { model.cancel() }
                } else {
                    HStack {
                        if allowsManualSelection {
                            Button("Harvest Video Frames") { model.start(destination: destination, options: options, openDestination: openDestination) }
                                .buttonStyle(.borderedProminent).tint(.purple)
                                .disabled(otherBusy || model.inputs.isEmpty)
                        }
                        Spacer()
                        if !model.results.isEmpty {
                            Button("Show Packages") { model.reveal() }
                        }
                    }
                }
                if !model.status.isEmpty && (allowsManualSelection || model.busy || !model.results.isEmpty) {
                    Text(model.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }.padding(.top, 6)
        } label: {
            HStack {
                Label("Intelligent Video Frame Harvester", systemImage: "photo.on.rectangle.angled").font(.headline)
                Spacer()
                Text(model.busy ? "Processing…" : mode.rawValue).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }

    }
}
