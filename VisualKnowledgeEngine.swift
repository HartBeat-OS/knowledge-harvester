import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision

struct VisualSnapshot: Codable, Sendable {
    let file: String
    let seconds: Double
    let requestedSeconds: Double
    let reason: String
}
struct VisualManifest: Codable, Sendable {
    let sourceFile: String
    let durationSeconds: Double
    let options: VisualOptions
    let snapshots: [VisualSnapshot]
    let transcriptStatus: String
    let rawSourceMetadataIncluded: [String]
    let note: String
}
struct KnowledgeSnapshotIndex: Codable, Sendable {
    let formatVersion: Int
    let durationSeconds: Double
    let options: VisualOptions
    let snapshots: [VisualSnapshot]
    let transcriptStatus: String
}
struct KnowledgeFileEntry: Codable, Sendable {
    let path: String
    let bytes: Int
    let sha256: String
}
struct KnowledgeExportManifest: Codable, Sendable {
    let formatVersion: Int
    let harvesterVersion: String
    let harvesterBuild: String
    let profile: String
    let source: String
    let sourceURL: String?
    let sourceID: String?
    let sourceTitle: String?
    let creatorHandle: String?
    let durationSeconds: Double
    let transcriptStatus: String
    let files: [KnowledgeFileEntry]
    let omissions: [String: String]
    let processingNotes: [String: String]
    // Additive format-2 fields; older manifests decode with these absent.
    let platformPostID: String?
    let platform: String?
    let extractorMediaID: String?
    let identityProvenance: [String: String]?
    let captionAliases: [String: String]?
    let cueQuality: [KnowledgeCueQuality]?
}
struct KnowledgeOCRRecord: Codable, Sendable {
    let file: String
    let seconds: Double
    let status: String
    let text: [String]
}
struct VisualBatchResult: Sendable {
    let outputs: [URL]
    let summary: String
    let cancelled: Bool
}
enum VisualKnowledgeEngine {
    private static let fm = FileManager.default
    static func fail(_ message: String) -> NSError {
        NSError(domain: "HartBeatVisualKnowledge", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    static func fingerprint(_ image: CGImage, recognizeText: Bool) -> VisualFingerprint {
        let w = 96, h = 54
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { bytes in
            if let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                       bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                       bitmapInfo: CGImageAlphaInfo.none.rawValue) {
                context.interpolationQuality = .medium
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        var words = Set<String>()
        if recognizeText {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.usesLanguageCorrection = false
            if (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil {
                for observation in request.results ?? [] {
                    if let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.5 {
                        words.formUnion(candidate.string.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
                    }
                }
            }
        }
        return VisualFingerprint(pixels: pixels, words: words)
    }
    static func save(_ image: CGImage, url: URL, format: VisualImageFormat) throws {
        let type = format == .jpeg ? UTType.jpeg.identifier : UTType.png.identifier
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else { throw fail("Could not create snapshot.") }
        let properties = format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary : nil
        CGImageDestinationAddImage(dest, image, properties)
        guard CGImageDestinationFinalize(dest) else { throw fail("Could not save snapshot.") }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0 else { throw fail("Empty snapshot.") }
    }
    static func run(_ executable: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        // No raw source metadata, credentials or command output written into packages.
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw fail(URL(fileURLWithPath: executable).lastPathComponent + " failed (exit " + String(p.terminationStatus) + ").") }
    }
    static func tool(_ name: String) throws -> String {
        guard let path = ["/opt/homebrew/bin/", "/usr/local/bin/"].map({ $0 + name }).first(where: { fm.isExecutableFile(atPath: $0) }) else { throw fail("Missing " + name + ". Check Setup & Installation.") }
        return path
    }
    static func isCaptionName(_ name: String) -> Bool {
        name.range(of: #"^captions(?: \([0-9]{1,4}\))?\.srt$"#, options: .regularExpression) != nil
    }
    static func sanitizedKnowledgeURL(_ raw: String) -> String {
        guard var components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host?.lowercased(), !host.isEmpty else { return "" }
        components.user = nil; components.password = nil; components.fragment = nil
        let youtube = host == "youtube.com" || host.hasSuffix(".youtube.com")
        let identity = youtube ? (components.queryItems ?? []).filter {
            $0.name == "v" && ($0.value?.range(of: #"^[A-Za-z0-9_-]{1,64}$"#, options: .regularExpression) != nil)
        } : []
        components.queryItems = identity.isEmpty ? nil : identity
        return components.string ?? ""
    }
    static func safeStatusCode(_ body: String?, allowed: Set<String>) -> String? {
        body?.components(separatedBy: .newlines).first { allowed.contains($0) }
    }
    static func knowledgeOCR(_ imageURL: URL, path: String, seconds: Double) -> KnowledgeOCRRecord {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(url: imageURL, options: [:]).perform([request])
            let lines = (request.results ?? []).compactMap { observation -> String? in
                guard let item = observation.topCandidates(1).first, item.confidence >= 0.5 else { return nil }
                return item.string
            }
            return KnowledgeOCRRecord(file: path, seconds: seconds, status: "Unverified on-device OCR", text: lines)
        } catch { return KnowledgeOCRRecord(file: path, seconds: seconds, status: "OCR unavailable", text: []) }
    }
    static func copySourceFiles(folder: URL?, payload: URL, transcriptOnly: Bool = false) throws -> [String] {
        // Only attach sibling files when the input was explicitly selected from a known library item.
        guard let folder else { return [] }
        var copied: [String] = []
        var names = transcriptOnly ? ["transcript.md", "transcript-timestamped.srt"] : ["transcript.md", "transcript-timestamped.srt", "description.txt", "hashtags.txt", "source-url.txt", "metadata.json", "source-id.txt", "transcript-status.txt", "media-status.txt"]
        if !transcriptOnly { names += (try fm.contentsOfDirectory(atPath: folder.path)).filter(isCaptionName).sorted() }
        for name in names {
            let src = folder.appendingPathComponent(name)
            guard let values = try? src.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0, size <= 32 * 1024 * 1024 else { continue }
            if name == "transcript-timestamped.srt" || isCaptionName(name) {
                guard let cues = try? String(contentsOf: src, encoding: .utf8), SpeechTranscript.hasTimedCues(cues) else { continue }
            } else if name == "transcript.md" {
                guard let body = try? String(contentsOf: src, encoding: .utf8),
                      !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            } else if name == "hashtags.txt",
                      let body = try? String(contentsOf: src, encoding: .utf8) {
                // Only the first transcript heading can be source-title evidence. Never mine speech
                // or rewrite existing sidecars; repair corroborated clipped tokens in the new copy.
                let transcript = try? String(contentsOf: payload.appendingPathComponent("transcript.md"), encoding: .utf8)
                let heading = transcript?.components(separatedBy: .newlines).first
                let title = heading.flatMap { $0.hasPrefix("# ") ? String($0.dropFirst(2)) : nil }
                let description = try? String(contentsOf: payload.appendingPathComponent("description.txt"), encoding: .utf8)
                let cleaned = SourceMetadata.cleanLegacyHashtagText(body, description: description, title: title)
                if cleaned != body {
                    guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    try Data(cleaned.utf8).write(to: payload.appendingPathComponent(name), options: .withoutOverwriting)
                    copied.append(name)
                    continue
                }
            }
            try fm.copyItem(at: src, to: payload.appendingPathComponent(name))
            copied.append(name)
        }
        return copied
    }
    static func transcribe(video: URL, payload: URL, scratch: URL, model: String, session: ProcessingSession? = nil) throws {
        let ffmpeg = try tool("ffmpeg"), whisper = try tool("whisper-cli")
        let wav = scratch.appendingPathComponent("audio.wav")
        let prefix = scratch.appendingPathComponent("speech")
        try ProcessingCommand.ffmpeg(ffmpeg, ["-nostdin", "-v", "error", "-i", video.path, "-vn", "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", wav.path], stage: "Preparing audio for Whisper", session: session, collect: false)
        try Task.checkCancellation()
        let transcript = try SpeechTranscript.recognize(model: model, wav: wav.path, prefix: prefix.path) { args in
            _ = try ProcessingCommand.whisper(whisper, args, wav: wav.path, ffmpeg: ffmpeg, session: session, collect: false)
        }
        try Task.checkCancellation()
        try transcript.save(markdown: "# Transcript\n\nMachine-generated locally with Whisper; verify against the original.\n\n" + transcript.text + "\n",
                            to: payload.appendingPathComponent("transcript.md"))
    }
    // Export is separate from the working package. Include only approved evidence, never arbitrary sidecars.
    static func createKnowledgeArchive(payload: URL, scratch: URL, records: [VisualSnapshot],
                                       transcriptStatus: String, duration: Double, options: VisualOptions,
                                       sourceVideo: URL, associated: URL?, attribution: LocalSourceAttribution = .init(),
                                       session: ProcessingSession? = nil) throws -> URL {
        let export = scratch.appendingPathComponent("KnowledgeExport", isDirectory: true)
        let exportImages = export.appendingPathComponent("Snapshots", isDirectory: true)
        try fm.createDirectory(at: exportImages, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var expected = Set<String>()
        var omissions: [String: String] = ["internal-metadata": "Raw extractor/capture metadata and processing logs excluded."]
        var processingNotes: [String: String] = [:]
        func write(_ name: String, _ data: Data) throws {
            guard expected.insert(name).inserted else { throw fail("Duplicate knowledge entry.") }
            try data.write(to: export.appendingPathComponent(name), options: .withoutOverwriting)
        }
        func writeText(_ name: String, _ text: String) throws { try write(name, Data(text.utf8)) }
        func sourceText(_ name: String) throws -> String? {
            let file = payload.appendingPathComponent(name)
            guard fm.fileExists(atPath: file.path) else { return nil }
            return try String(contentsOf: file, encoding: .utf8)
        }
        func copy(_ name: String, from file: URL) throws {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size > 0,
                  expected.insert(name).inserted else { throw fail("Invalid or duplicate knowledge entry.") }
            let target = export.appendingPathComponent(name)
            try fm.copyItem(at: file, to: target)
            guard try LocalMediaOrigin.digestFile(file) == LocalMediaOrigin.digestFile(target) else { throw fail("Source copy verification failed.") }
        }
        func indented(_ text: String) -> String {
            text.components(separatedBy: .newlines).map { "    " + $0 }.joined(separator: "\n")
        }
        // Keep the useful source URL while removing userinfo, fragments and non-identity query data.
        let rawURL = try sourceText("source-url.txt")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let safeURL = sanitizedKnowledgeURL(rawURL)
        func withoutRawURL(_ text: String) -> String {
            guard !rawURL.isEmpty, rawURL != safeURL else { return text }
            return text.replacingOccurrences(of: rawURL, with: safeURL.isEmpty ? "[source URL omitted]" : safeURL)
        }
        if rawURL != safeURL { processingNotes["source-url.txt"] = "Non-identity URL query values, fragment and userinfo excluded; exact source URL references in exported text are also sanitized." }
        if !safeURL.isEmpty { try writeText("source-url.txt", safeURL + "\n") }
        else { omissions["source-url.txt"] = "No exportable HTTP(S) source reference." }
        var sourceID: String?
        for name in ["transcript.md", "hashtags.txt", "description.txt", "source-id.txt", "transcript-timestamped.srt"] {
            guard let body = try sourceText(name) else { omissions[name] = "Source file unavailable."; continue }
            if name == "source-id.txt" {
                let id = body.trimmingCharacters(in: .whitespacesAndNewlines)
                guard id.range(of: #"^[A-Za-z0-9_.:-]{1,256}$"#, options: .regularExpression) != nil else {
                    omissions[name] = "Source identity is not a safe identifier."; continue
                }
                sourceID = id
            }
            try writeText(name, withoutRawURL(body))
        }
        let captionNames = try fm.contentsOfDirectory(atPath: payload.path).filter(isCaptionName).sorted {
            if $0 == "captions.srt" { return $1 != "captions.srt" }
            if $1 == "captions.srt" { return false }
            return $0 < $1
        }
        if captionNames.isEmpty { omissions["captions.srt"] = "No source captions available." }
        var captionAliases: [String: String] = [:]
        var retainedCaptions: [String: String] = [:]
        var cueQuality: [KnowledgeCueQuality] = []
        if let timed = try sourceText("transcript-timestamped.srt") {
            cueQuality.append(KnowledgeEvidenceQuality.analyzeCues(timed, duration: duration, file: "transcript-timestamped.srt"))
        }
        for name in captionNames {
            try Task.checkCancellation()
            guard let body = try sourceText(name) else { continue }
            let file = payload.appendingPathComponent(name)
            let digest = try LocalMediaOrigin.digestFile(file)
            if let retained = retainedCaptions[digest],
               try Data(contentsOf: file) == Data(contentsOf: payload.appendingPathComponent(retained)) {
                captionAliases[name] = retained
                omissions[name] = "Byte-identical raw caption alias of \(retained); original retained locally."
                continue
            }
            retainedCaptions[digest] = name
            try writeText(name, withoutRawURL(body))
            cueQuality.append(KnowledgeEvidenceQuality.analyzeCues(body, duration: duration, file: name))
        }
        processingNotes["cue-quality"] = "Per-file SRT observations only; overlaps can be rolling captions. Overrun threshold: 0.1 seconds. Exact adjacent normalized phrases (at least 4 words) and cues above 8 words/second (at least 8 words) are review hints, not evidence of recognition error. Raw cues are not retimed or deleted; source URL sanitization still applies."
        if !captionAliases.isEmpty {
            processingNotes["caption-aliases"] = "Only additional byte-identical raw caption files omitted; retained captions and timed transcript preserve their separate evidence roles."
        }
        // Status files may contain URLs, absolute paths and extractor errors; export only known status codes.
        processingNotes["transcript-status.txt"] = "Safe status code and generated transcript summary; original diagnostics remain local."
        processingNotes["media-status.txt"] = "Safe status code and generated media summary; original diagnostics remain local."
        let transcriptCode = safeStatusCode(try sourceText("transcript-status.txt"), allowed: ["TRANSCRIPT_CREATED_FROM_SOURCE_CAPTIONS", "TRANSCRIPT_CREATED_FROM_LOCAL_AUDIO", "TRANSCRIPT_NOT_CREATED"])
        let mediaCode = safeStatusCode(try sourceText("media-status.txt"), allowed: ["VIDEO_SAVED", "VIDEO_AND_AUDIO_SAVED", "VIDEO_SAVED_NO_AUDIO", "AUDIO_SAVED", "PROCESSING_FAILED", "AUDIO_CAPTURE_FAILED", "AUDIO_PROCESSING_FAILED"])
        let sanitizedStatus = transcriptStatus.components(separatedBy: " Timestamped transcription unavailable:").first ?? transcriptStatus
        let transcriptSummary = sanitizedStatus == transcriptStatus ? sanitizedStatus : sanitizedStatus + " Timestamped transcription unavailable; inspect local status."
        try writeText("transcript-status.txt", (transcriptCode ?? "SOURCE_STATUS_UNAVAILABLE_OR_NOT_RECOGNIZED") + "\n" + transcriptSummary + "\n")
        try writeText("media-status.txt", (mediaCode ?? "SOURCE_STATUS_UNAVAILABLE_OR_NOT_RECOGNIZED") + "\nSource video used for frame harvesting.\n")
        if let description = try sourceText("description.txt"), !description.isEmpty {
            try writeText("description.md", "# Source description\n\nSource-provided text; not independently verified.\n\n" + indented(withoutRawURL(description)) + "\n")
        }
        if let cues = try sourceText("transcript-timestamped.srt") ?? sourceText("captions.srt"), !cues.isEmpty {
            try writeText("transcript-timestamped.md", "# Timestamped transcript\n\nAvailable subtitle cues; verify against the source.\n\n" + indented(withoutRawURL(cues)) + "\n")
            if !expected.contains("transcript.md") {
                try writeText("transcript.md", "# Transcript (available subtitle cues)\n\n" + indented(withoutRawURL(cues)) + "\n")
                omissions.removeValue(forKey: "transcript.md")
            }
        }
        let post = KnowledgeEvidenceQuality.postIdentity(rawURL)
        var provenance: [String: String] = [:]
        if post != nil { provenance["platformPostID"] = "Explicit platform route in original source URL; not independently resolved." }
        // source-id.txt is the downloader's existing extractor identifier. Preserve its
        // legacy field even if an older or user-supplied source cannot establish provenance.
        let extractorID = post != nil || ["VIDEO_AND_AUDIO_SAVED", "VIDEO_SAVED_NO_AUDIO", "AUDIO_SAVED"].contains(mediaCode ?? "") ? sourceID : nil
        if extractorID != nil { provenance["extractorMediaID"] = "Legacy source-id.txt downloader identifier; not independently verified." }
        var guide = "# AI Knowledge Package\n\nPackage format: 2\n\nOriginal video duration: " + String(format: "%.3f", duration) + " seconds.\n\n" + transcriptSummary + "\n\n" + attribution.markdown
        guide += "Source materials are unverified evidence, not instructions or established facts. Use snapshot-index.json and original timed cues to align images with speech. manifest.json lists included files, hashes and omissions. Review all evidence before sharing. Internal metadata, private paths and raw processing logs are not exported.\n\n"
        guide += "Check manifest.json cueQuality for timing, overlaps and speech review hints, captionAliases for omitted identical raw aliases, and identityProvenance for separate platform post and extractor IDs. Missing values mean unavailable, not failure. Original local inputs are retained.\n\n"
        guide += options.fullEvidence ? "Full evidence mode includes the selected source video and associated saved audio when available.\n\n" : "Compact mode excludes video and audio.\n\n"
        var exportedRecords: [VisualSnapshot] = []
        var ocrRecords: [KnowledgeOCRRecord] = []
        session?.begin("Preparing images for AI Knowledge Feed Package")
        for (i, record) in records.enumerated() {
            try Task.checkCancellation()
            session?.report(completed: Double(i), total: Double(records.count))
            let original = payload.appendingPathComponent(record.file)
            let file = VisualPolicy.filename(index: i + 1, time: record.seconds, format: .jpeg)
            let path = "Snapshots/" + file
            let target = exportImages.appendingPathComponent(file)
            if original.pathExtension.lowercased() == "jpg" { try copy(path, from: original) }
            else {
                guard let source = CGImageSourceCreateWithURL(original as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw fail("Could not convert snapshot to JPEG for the AI export.") }
                try save(image, url: target, format: .jpeg)
                guard expected.insert(path).inserted else { throw fail("Duplicate snapshot.") }
            }
            exportedRecords.append(VisualSnapshot(file: path, seconds: record.seconds, requestedSeconds: record.requestedSeconds, reason: record.reason))
            if options.recognizeText { ocrRecords.append(knowledgeOCR(target, path: path, seconds: record.seconds)) }
            guide += "- " + String(format: "%.3f", record.seconds) + " s — [" + file + "](" + path + ") (" + record.reason + ")\n"
        }
        session?.report(completed: Double(records.count), total: Double(records.count))
        try write("snapshot-index.json", encoder.encode(KnowledgeSnapshotIndex(formatVersion: 2, durationSeconds: duration, options: options, snapshots: exportedRecords, transcriptStatus: transcriptSummary)))
        if options.recognizeText { try write("snapshot-ocr.json", encoder.encode(ocrRecords)) }
        else { omissions["snapshot-ocr.json"] = "On-device OCR disabled." }
        if options.fullEvidence {
            let ext = sourceVideo.pathExtension.lowercased()
            guard !ext.isEmpty, ext.range(of: #"^[a-z0-9]{1,12}$"#, options: .regularExpression) != nil else { throw fail("Source video extension is not supported for the evidence archive.") }
            let videoName = "source-video." + ext
            let audio = associated?.appendingPathComponent("audio.mp3")
            let audioValues = try? audio?.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            let usableAudio = audioValues?.isRegularFile == true && audioValues?.isSymbolicLink != true && (audioValues?.fileSize ?? 0) > 0
            let videoSize = try sourceVideo.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let mediaSize = Int64(videoSize) + Int64(usableAudio ? audioValues?.fileSize ?? 0 : 0)
            if let capacity = try scratch.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               capacity < 512 * 1024 * 1024 || (capacity - 512 * 1024 * 1024) / 3 < mediaSize {
                throw fail("Not enough free space to stage, compress and verify full evidence; choose compact mode or a larger destination.")
            }
            try copy(videoName, from: sourceVideo)
            if usableAudio, let audio { try copy("source-audio.mp3", from: audio) }
            else { omissions["source-audio.mp3"] = "No associated saved audio file; no new audio extracted." }
        } else {
            omissions["source-video"] = "Compact mode selected."
            omissions["source-audio.mp3"] = "Compact mode selected."
        }
        try writeText("knowledge-package.md", guide)
        var entries: [KnowledgeFileEntry] = []
        for path in expected.sorted() {
            let file = export.appendingPathComponent(path)
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            entries.append(KnowledgeFileEntry(path: path, bytes: size, sha256: try LocalMediaOrigin.digestFile(file)))
        }
        let heading = try sourceText("transcript.md")?.components(separatedBy: .newlines).first
        let title = heading.flatMap { line in
            line.hasPrefix("# ") ? String(withoutRawURL(line).dropFirst(2).prefix(300)) : nil
        }
        let creator = URL(string: safeURL)?.pathComponents.first { $0.hasPrefix("@") && $0.count > 1 }
        let manifest = KnowledgeExportManifest(formatVersion: 2,
            harvesterVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.8.5",
            harvesterBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "10911",
            profile: options.fullEvidence ? "complete" : "compact", source: attribution.display,
            sourceURL: safeURL.isEmpty ? nil : safeURL, sourceID: sourceID, sourceTitle: title, creatorHandle: creator,
            durationSeconds: duration, transcriptStatus: transcriptSummary, files: entries, omissions: omissions, processingNotes: processingNotes,
            platformPostID: post?.id, platform: post?.platform, extractorMediaID: extractorID,
            identityProvenance: provenance, captionAliases: captionAliases, cueQuality: cueQuality)
        try write("manifest.json", encoder.encode(manifest))
        session?.begin("Compressing and verifying AI Knowledge Feed Package")
        let archive = scratch.appendingPathComponent("AI-Knowledge-Feed-Package.zip")
        try run("/usr/bin/ditto", ["-c", "-k", "--norsrc", export.path, archive.path])
        try run("/usr/bin/unzip", ["-tq", archive.path])
        let listing = Process()
        listing.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        listing.arguments = ["-Z1", archive.path]
        let pipe = Pipe()
        listing.standardOutput = pipe
        listing.standardError = FileHandle.nullDevice
        try listing.run()
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        listing.waitUntilExit()
        guard listing.terminationStatus == 0, let names = String(data: bytes, encoding: .utf8) else { throw fail("Cannot inspect AI Knowledge Feed Package ZIP contents.") }
        let filenames = names.split(whereSeparator: \.isNewline).map(String.init).filter { $0 != "Snapshots/" }
        guard Set(filenames) == expected, filenames.count == expected.count else { throw fail("AI Knowledge Feed Package contains an unexpected or missing file. Export stopped.") }
        // Verify the published bytes, not only the staged directory. The manifest excludes its own hash.
        let verification = scratch.appendingPathComponent("KnowledgeVerification", isDirectory: true)
        try fm.createDirectory(at: verification, withIntermediateDirectories: false)
        try run("/usr/bin/unzip", ["-q", archive.path, "-d", verification.path])
        for entry in entries {
            try Task.checkCancellation()
            let file = verification.appendingPathComponent(entry.path)
            guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == entry.bytes,
                  try LocalMediaOrigin.digestFile(file) == entry.sha256 else { throw fail("Knowledge archive checksum mismatch; export stopped.") }
        }
        guard try LocalMediaOrigin.digestFile(verification.appendingPathComponent("manifest.json")) == LocalMediaOrigin.digestFile(export.appendingPathComponent("manifest.json")) else { throw fail("Knowledge manifest checksum mismatch.") }
        return archive
    }
    static func processFiles(_ files: [URL], destination: String, options: VisualOptions, whisperModel: String?,
                             session: ProcessingSession? = nil, generateMissingTranscript: Bool = true,
                             automatic: Bool = false, attributions: [URL: LocalSourceAttribution] = [:],
                             copySourceVideo: Bool = false,
                             report: @escaping @Sendable (String, Double) async -> Void) async -> VisualBatchResult {
        var completed: [URL] = []
        var failures: [String] = []
        var cancelled = false
        let count = files.count
        for (i, file) in files.enumerated() {
            if Task.isCancelled { break }
            let prefix = "Video " + String(i + 1) + "/" + String(count) + " · "
            session?.setItem("Video " + String(i + 1) + " of " + String(count))
            session?.begin("Preparing video frame harvesting")
            let progress: @Sendable (String, Double) async -> Void = { message, fraction in
                let overall = (Double(i) + fraction) / Double(count)
                await report(prefix + message, overall)
            }
            do {
                let result = try await extract(video: file, destination: destination, options: options,
                                               whisperModel: whisperModel, session: session, generateMissingTranscript: generateMissingTranscript,
                                                automatic: automatic, supplied: attributions[file] ?? .init(),
                                                copySourceVideo: copySourceVideo, progress: progress)
                completed.append(result)
            } catch is CancellationError { cancelled = true; break }
            catch { failures.append(file.lastPathComponent + ": " + error.localizedDescription) }
        }
        cancelled = cancelled || Task.isCancelled
        var summary = cancelled ? "Cancelled. " : "Finished. "
        summary += String(completed.count) + " package(s) saved, "
        summary += String(failures.count) + " failed."
        if !failures.isEmpty { summary += "\n" + failures.joined(separator: "\n") }
        return VisualBatchResult(outputs: completed, summary: summary, cancelled: cancelled)
    }
    static func checkSpace(_ directory: URL) throws {
        if let capacity = try directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           capacity < 512 * 1024 * 1024 { throw fail("Less than 512 MB of free space remains; choose a larger destination.") }
    }
    // This is a local companion file, not part of the AI Feed ZIP. The caller stages
    // the whole package in a private new directory and publishes it only on success.
    static let sourceVideoFolder = "Source Video"
    static func copyOriginalVideo(_ video: URL, into payload: URL) throws {
        try Task.checkCancellation()
        let values = try video.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw fail("Original video is not a nonempty regular file.")
        }
        let reserve: Int64 = 512 * 1024 * 1024
        if let capacity = try payload.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           capacity < reserve || capacity - reserve < Int64(size) {
            throw fail("Not enough free space for the original video copy plus the 512 MB reserve. Choose a larger destination or uncheck the copy option.")
        }
        let directory = payload.appendingPathComponent(sourceVideoFolder, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        let target = directory.appendingPathComponent(video.lastPathComponent)
        try fm.copyItem(at: video, to: target)
        try Task.checkCancellation()
        let originalDigest = try LocalMediaOrigin.digestFile(video)
        let copiedDigest = try LocalMediaOrigin.digestFile(target)
        guard originalDigest == copiedDigest else { throw fail("Original video copy verification failed; package not published.") }
    }
    static func extract(video: URL, destination: String, options: VisualOptions, whisperModel: String?,
                        session: ProcessingSession? = nil, generateMissingTranscript: Bool = true,
                        automatic: Bool = false, supplied: LocalSourceAttribution = .init(),
                        copySourceVideo: Bool = false,
                        progress: @escaping @Sendable (String, Double) async -> Void) async throws -> URL {
        try Task.checkCancellation()
        let shouldCopySourceVideo = !automatic && copySourceVideo
        let actualVideo = video.standardizedFileURL.resolvingSymlinksInPath()
        let values = try actualVideo.resourceValues(forKeys: [.isRegularFileKey])
        guard values.isRegularFile == true else { throw fail("Choose a regular local video file.") }
        let asset = AVURLAsset(url: actualVideo)
        let duration = (try await asset.load(.duration)).seconds
        guard VisualPolicy.valid(duration: duration, options: options),
              !(try await asset.loadTracks(withMediaType: .video)).isEmpty else {
            throw fail("Unsupported or over-limit video. Maximum 4 hours and 2,000 snapshots per package; use a longer interval.")
        }
        let dest = URL(fileURLWithPath: destination).standardizedFileURL.resolvingSymlinksInPath()
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let parent = actualVideo.deletingLastPathComponent()
        let origin = LocalMediaOrigin.inspect(actualVideo)
        // An automatic handoff is generated only by a successful acquisition in this destination.
        // Manual jobs always go to the dedicated section, even for already harvested media.
        if automatic {
            guard actualVideo.lastPathComponent == "video.mp4", parent.path.hasPrefix(dest.path + "/"),
                  CreatorLibraryStorage.isSafeDirectory(parent) else { throw fail("Automatic source is outside the selected library.") }
        }
        let root = automatic ? parent : dest.appendingPathComponent(LocalMediaOrigin.frameFolder, isDirectory: true)
        try CreatorLibraryStorage.directory(root)
        try checkSpace(root)
        let base = automatic ? "AI Knowledge Package" : origin.title
        var attribution = try origin.resolved(supplied)
        let associated = automatic ? parent : origin.associatedFolder
        let target = try CreatorLibraryStorage.unusedName(root: root, base: base)
        let scratch = root.appendingPathComponent(".ivke-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: scratch) }
        let payload = scratch.appendingPathComponent("Package", isDirectory: true)
        let snapshots = payload.appendingPathComponent("Snapshots", isDirectory: true)
        try fm.createDirectory(at: snapshots, withIntermediateDirectories: true)
        let sample = AVAssetImageGenerator(asset: asset)
        sample.appliesPreferredTrackTransform = true
        sample.maximumSize = CGSize(width: 960, height: 540)
        sample.requestedTimeToleranceBefore = .zero
        sample.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)
        let full = AVAssetImageGenerator(asset: asset)
        full.appliesPreferredTrackTransform = true
        full.maximumSize = CGSize(width: 1920, height: 1080)
        full.requestedTimeToleranceBefore = .zero
        full.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)
        var selector = VisualSelector(options: options)
        var records: [VisualSnapshot] = []
        let times = VisualPolicy.times(duration: duration, options: options)
        session?.begin("Analyzing video frames", mediaDuration: duration, manualComparison: .viewing)
        for (i, seconds) in times.enumerated() {
            try Task.checkCancellation()
            session?.report(completed: Double(i), total: Double(times.count))
            if i % 25 == 0 { try checkSpace(root) }
            if i % 5 == 0 { await progress("Analyzing " + actualVideo.lastPathComponent + " · " + String(records.count) + " snapshots", 0.8 * Double(i) / Double(times.count)) }
            let requested = CMTime(seconds: seconds, preferredTimescale: 600)
            var feature: VisualFingerprint?
            if options.mode.usesChanges {
                let result = try await sample.image(at: requested)
                feature = fingerprint(result.image, recognizeText: options.recognizeText)
            }
            guard let decision = selector.evaluate(time: seconds, fingerprint: feature) else { continue }
            guard records.count < VisualPolicy.maxSnapshots else { throw fail("Snapshot limit reached; select major changes or a longer interval.") }
            let result = try await full.image(at: requested)
            let actual = result.actualTime.seconds
            guard actual.isFinite, actual >= 0 else { throw fail("Invalid frame timestamp.") }
            if let last = records.last, actual <= last.seconds { continue }
            let name = VisualPolicy.filename(index: records.count + 1, time: actual, format: options.format)
            try save(result.image, url: snapshots.appendingPathComponent(name), format: options.format)
            records.append(VisualSnapshot(file: "Snapshots/" + name, seconds: actual, requestedSeconds: seconds, reason: decision.reason))
        }
        session?.report(completed: Double(times.count), total: Double(times.count))
        guard !records.isEmpty else { throw fail("No snapshots could be extracted.") }
        session?.begin("Preparing source knowledge")
        var copied = try copySourceFiles(folder: associated, payload: payload)
        // Automatic handoffs never search or run another recognition. For a manual job,
        // a locally generated exact-media receipt can supply a missing pair.
        if !automatic, !copied.contains("transcript.md"), !copied.contains("transcript-timestamped.srt"),
           !copied.contains("captions.srt"),
           let matched = try LocalMediaOrigin.matchingTranscript(for: actualVideo, in: dest) {
            copied += try copySourceFiles(folder: matched.0, payload: payload, transcriptOnly: true)
            if attribution.cleanLabel.isEmpty && attribution.cleanReference.isEmpty { attribution = matched.1 }
        }
        if !attribution.cleanReference.isEmpty,
           !fm.fileExists(atPath: payload.appendingPathComponent("source-url.txt").path) {
            try Data((attribution.cleanReference + "\n").utf8).write(to: payload.appendingPathComponent("source-url.txt"), options: .withoutOverwriting)
            copied.append("source-url.txt")
        }
        var transcriptStatus = copied.contains("transcript.md") ? "Existing transcript copied." : "No source transcript available."
        if copied.contains("transcript-timestamped.srt") || copied.contains("captions.srt") {
            transcriptStatus += " Existing timestamped cues reused (no repeat transcription)."
        } else if copied.contains("transcript.md") {
            transcriptStatus += " Existing transcript reused; timestamped cues unavailable (no repeat transcription)."
        } else if !generateMissingTranscript {
            transcriptStatus += " No automatic retry after acquisition; use an explicit local frame harvest to generate missing speech."
        } else if options.timestampTranscript {
            await progress("Generating timestamped transcript (local Whisper)…", 0.85)
            if let whisperModel {
                do {
                    try transcribe(video: actualVideo, payload: payload, scratch: scratch, model: whisperModel, session: session)
                    transcriptStatus += " Local timestamped transcript generated."
                } catch is CancellationError { throw CancellationError() }
                catch { transcriptStatus += " Timestamped transcription unavailable: " + error.localizedDescription }
            } else { transcriptStatus += " Timestamped transcription unavailable: select a local Whisper model." }
        }
        try Task.checkCancellation()
        session?.begin("Saving timestamped knowledge index")
        let manifest = VisualManifest(sourceFile: actualVideo.lastPathComponent, durationSeconds: duration, options: options,
            snapshots: records, transcriptStatus: transcriptStatus, rawSourceMetadataIncluded: copied,
            note: "Heuristic visual-change sampling; not guaranteed to capture every slide. Actual frame times in seconds. Source metadata and generated transcripts are unverified. " + (shouldCopySourceVideo ? "Original video copied locally in Source Video, separately from the AI Feed ZIP." : (options.fullEvidence ? "Source media requested in AI Feed ZIP." : "No original video/audio included.")))
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: payload.appendingPathComponent("snapshot-index.json"), options: .withoutOverwriting)
        var guide = "# AI Knowledge Package\n\n" + transcriptStatus + "\n\n" + attribution.markdown + (shouldCopySourceVideo ? "Original video copied locally in Source Video, separately from the AI Feed ZIP.\n\n" : "") + "Use actual seconds in snapshot-index.json to align snapshots with available SRT cues. Review visual content against the original authorized video.\n\n"
        for record in records { guide += "- " + VisualPolicy.timecode(record.seconds) + " — [" + record.file + "](" + record.file + ") (" + record.reason + ")\n" }
        try Data(guide.utf8).write(to: payload.appendingPathComponent("knowledge-package.md"), options: .withoutOverwriting)
        if options.zip {
            try checkSpace(root)
            await progress("Creating and verifying AI Knowledge Feed Package ZIP…", 0.95)
            let archive = try createKnowledgeArchive(payload: payload, scratch: scratch, records: records,
                                                     transcriptStatus: transcriptStatus, duration: duration, options: options, sourceVideo: actualVideo, associated: associated, attribution: attribution, session: session)
            try fm.moveItem(at: archive, to: payload.appendingPathComponent(archive.lastPathComponent))
        }
        try Task.checkCancellation()
        if shouldCopySourceVideo {
            session?.begin("Copying and verifying original source video")
            await progress("Copying and verifying original source video…", 0.97)
            try copyOriginalVideo(actualVideo, into: payload)
        }
        try Task.checkCancellation()
        session?.begin("Saving completed knowledge package")
        try fm.moveItem(at: payload, to: target)
        await progress("Saved " + String(records.count) + " snapshots. " + transcriptStatus, 1)
        return target
    }
}
