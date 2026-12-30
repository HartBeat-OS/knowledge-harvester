import Foundation

// v1 developer preview: one explicit local invocation, one private job, one JSON response.
// No network listener, GUI automation, browser credentials or automatic upload.
enum AutomationFailure: String, Error {
    case invalidRequest = "invalid_request"
    case unauthorizedSource = "authorized_source_required"
    case networkConsentRequired = "network_consent_required"
    case unsupportedURL = "unsupported_or_non_single_video_url"
    case invalidOutput = "output_parent_must_be_private_existing_directory"
    case invalidLocalFile = "local_fixture_must_be_regular_mp4"
    case jobExists = "job_exists_reconcile_before_retry"
    case jobCreationFailed = "job_creation_failed"
    case networkDisabled = "network_disabled_pending_isolation"
    case invalidSpeechFixture = "local_speech_fixture_requires_audio_max_30_seconds"
    case speechModelUnavailable = "verified_local_speech_model_required"
    case speechTranscriptionFailed = "local_speech_transcription_failed"
    case videoUnavailable = "video_unavailable"
    case packageFailed = "package_failed"
    case receiptFailed = "receipt_failed"
}

enum AutomationSource: Equatable {
    case local(String)
    case url(String, platform: String)
}

struct AutomationRequest {
    let id: UUID
    let parent: String
    let source: AutomationSource
    let includeMedia: Bool
    let transcribeLocal: Bool

    // Explicitly support individual posts, not feeds, arbitrary hosts or generic URL extraction.
    // This checks the initial URL ONLY; actual network isolation must be enforced outside yt-dlp.
    static func platform(for raw: String) -> String? {
        guard raw.utf8.count <= 2048, raw.hasPrefix("https://"),
              raw.rangeOfCharacter(from: .controlCharacters) == nil,
              let c = URLComponents(string: raw), c.scheme == "https",
              let host = c.host?.lowercased(), c.user == nil, c.password == nil,
              c.port == nil || c.port == 443, c.fragment == nil,
              !c.percentEncodedPath.contains("%"), !c.path.contains("//") else { return nil }
        let p = c.path.split(separator: "/").map(String.init)
        func token(_ s: String) -> Bool {
            s.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil
        }
        func numeric(_ s: String) -> Bool {
            s.range(of: #"^[0-9]{1,32}$"#, options: .regularExpression) != nil
        }
        func queryID(_ name: String, numericOnly: Bool = false) -> Bool {
            let items = (c.queryItems ?? []).filter { $0.name == name }
            guard items.count == 1, let value = items[0].value else { return false }
            return numericOnly ? numeric(value) : token(value)
        }
        switch host {
        case "youtube.com", "www.youtube.com", "m.youtube.com":
            if p == ["watch"] && queryID("v") { return "YouTube" }
            if p.count == 2 && p[0] == "shorts" && token(p[1]) { return "YouTube" }
        case "youtu.be":
            if p.count == 1 && token(p[0]) { return "YouTube" }
        case "instagram.com", "www.instagram.com":
            if p.count == 2 && ["reel", "p", "tv"].contains(p[0]) && token(p[1]) { return "Instagram" }
        case "x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com":
            if (p.count == 3 || (p.count == 5 && p[3] == "video" && numeric(p[4]))) &&
                token(p[0]) && p[1] == "status" && numeric(p[2]) { return "X" }
        case "tiktok.com", "www.tiktok.com", "m.tiktok.com":
            if p.count == 3 && p[0].hasPrefix("@") && p[0].dropFirst().range(of: #"^[A-Za-z0-9_.-]{1,128}$"#, options: .regularExpression) != nil &&
                p[1] == "video" && numeric(p[2]) { return "TikTok" }
            if p.count == 2 && p[0] == "t" && token(p[1]) { return "TikTok" }
        case "vm.tiktok.com", "vt.tiktok.com":
            if p.count == 1 && token(p[0]) { return "TikTok" }
        case "facebook.com", "www.facebook.com", "m.facebook.com":
            if p.count == 2 && p[0] == "reel" && numeric(p[1]) { return "Facebook" }
            if p == ["watch"] && queryID("v", numericOnly: true) { return "Facebook" }
            if p.count == 3 && p[0] == "share" && ["r", "v"].contains(p[1]) && token(p[2]) { return "Facebook" }
        case "fb.watch":
            if p.count == 1 && token(p[0]) { return "Facebook" }
        default: break
        }
        return nil
    }

    static func parse(_ args: [String]) throws -> Self {
        guard args.first == "harvest" else { throw AutomationFailure.invalidRequest }
        let valueKeys: Set<String> = ["--job-id", "--output-parent", "--source-file", "--url", "--profile"]
        let switchKeys: Set<String> = ["--authorized-source", "--allow-network", "--transcribe-local"]
        var values: [String: String] = [:]
        var switches: Set<String> = []
        var i = 1
        while i < args.count {
            let key = args[i]
            i += 1
            if switchKeys.contains(key) {
                guard switches.insert(key).inserted else { throw AutomationFailure.invalidRequest }
            } else if valueKeys.contains(key), i < args.count, values[key] == nil {
                let value = args[i]
                guard !value.isEmpty, !value.hasPrefix("--") else { throw AutomationFailure.invalidRequest }
                values[key] = value
                i += 1
            } else { throw AutomationFailure.invalidRequest }
        }
        guard switches.contains("--authorized-source") else { throw AutomationFailure.unauthorizedSource }
        guard let rawID = values["--job-id"], let id = UUID(uuidString: rawID),
              let parent = values["--output-parent"], parent.hasPrefix("/"),
              parent.rangeOfCharacter(from: .controlCharacters) == nil,
              ["compact", "complete"].contains(values["--profile"] ?? "compact") else {
            throw AutomationFailure.invalidRequest
        }
        let source: AutomationSource
        if let raw = values["--url"], values["--source-file"] == nil {
            guard !switches.contains("--transcribe-local") else { throw AutomationFailure.invalidRequest }
            guard switches.contains("--allow-network") else { throw AutomationFailure.networkConsentRequired }
            guard platform(for: raw) != nil else { throw AutomationFailure.unsupportedURL }
            throw AutomationFailure.networkDisabled
        } else if let file = values["--source-file"], values["--url"] == nil,
                  !switches.contains("--allow-network"), file.hasPrefix("/"),
                  file.rangeOfCharacter(from: .controlCharacters) == nil,
                  URL(fileURLWithPath: file).pathExtension.lowercased() == "mp4" {
            source = .local(file)
        } else { throw AutomationFailure.invalidRequest }
        return Self(id: id, parent: parent, source: source, includeMedia: values["--profile"] == "complete", transcribeLocal: switches.contains("--transcribe-local"))
    }
}

#if HARVESTER_AUTOMATION
import Darwin
import AVFoundation

struct AutomationReceipt: Encodable {
    let schemaVersion = 1
    let status: String
    let code: String
    let jobId: String?
    let archivePath: String?
    let archiveSha256: String?
    let missingEvidence: [String]
    let omissions: [String]
}

@main
struct HarvesterAutomationCLI {
    private static let fm = FileManager.default
    private static let maxLocalBytes = 256 * 1024 * 1024

    private static func encode(_ receipt: AutomationReceipt) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(receipt)
    }

    private static func printJSON(_ bytes: Data) {
        FileHandle.standardOutput.write(bytes + Data([10]))
    }

    private static func makeJob(_ r: AutomationRequest) throws -> URL {
        let root = URL(fileURLWithPath: r.parent, isDirectory: true).standardizedFileURL
        guard geteuid() != 0, root.path == root.resolvingSymlinksInPath().path,
              let attrs = try? fm.attributesOfItem(atPath: root.path),
              attrs[.type] as? FileAttributeType == .typeDirectory,
              let owner = attrs[.ownerAccountID] as? NSNumber, owner.uint32Value == geteuid(),
              let mode = attrs[.posixPermissions] as? NSNumber, mode.uint32Value & 0o077 == 0 else {
            throw AutomationFailure.invalidOutput
        }
        let job = root.appendingPathComponent("job-" + r.id.uuidString.lowercased(), isDirectory: true)
        // mkdir is a single exclusive operation, including on already-existing directories.
        guard mkdir(job.path, 0o700) == 0 else {
            throw errno == EEXIST ? AutomationFailure.jobExists : AutomationFailure.jobCreationFailed
        }
        return job
    }

    private static func stageLocalFixture(_ path: String, library: URL) throws -> URL {
        let file = URL(fileURLWithPath: path).standardizedFileURL
        guard file.path == file.resolvingSymlinksInPath().path,
              let attrs = try? fm.attributesOfItem(atPath: file.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.int64Value > 0,
              size.int64Value <= Int64(maxLocalBytes) else { throw AutomationFailure.invalidLocalFile }
        // Copy only the explicitly selected fixture, not neighboring sidecars or personal files.
        let dir = library.appendingPathComponent("Local Fixture", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let staged = dir.appendingPathComponent("video.mp4")
        let digest = try LocalMediaOrigin.digestFile(file)
        try fm.copyItem(at: file, to: staged)
        guard try LocalMediaOrigin.digestFile(staged) == digest else { throw AutomationFailure.invalidLocalFile }
        return staged
    }

    private static func verifiedSpeechModel() throws -> String {
        guard let path = ProcessInfo.processInfo.environment["HARTBEAT_WHISPER_MODEL"],
              path.hasPrefix("/"),
              let spec = WhisperModelSpec.catalog.first(where: { $0.id == "large-v3-turbo" }) else {
            throw AutomationFailure.speechModelUnavailable
        }
        let file = URL(fileURLWithPath: path).standardizedFileURL
        guard file.path == file.resolvingSymlinksInPath().path,
              file.lastPathComponent == spec.fileName,
              let attrs = try? fm.attributesOfItem(atPath: file.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let owner = attrs[.ownerAccountID] as? NSNumber, owner.uint32Value == 0,
              fm.isReadableFile(atPath: file.path), !fm.isWritableFile(atPath: file.path),
              !fm.isWritableFile(atPath: file.deletingLastPathComponent().path) else {
            throw AutomationFailure.speechModelUnavailable
        }
        do { try WhisperModelStore.verify(file, spec: spec) }
        catch { throw AutomationFailure.speechModelUnavailable }
        return file.path
    }

    private static func prepareSpeech(video: URL, job: URL) async throws {
        let asset = AVURLAsset(url: video)
        do {
            let duration = (try await asset.load(.duration)).seconds
            guard duration.isFinite, duration > 0, duration <= 30,
                  !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else {
                throw AutomationFailure.invalidSpeechFixture
            }
        } catch { throw AutomationFailure.invalidSpeechFixture }
        let model = try verifiedSpeechModel()
        let payload = video.deletingLastPathComponent()
        let scratch = job.appendingPathComponent("Speech Work", isDirectory: true)
        do {
            try fm.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try VisualKnowledgeEngine.transcribe(video: video, payload: payload, scratch: scratch, model: model)
            try "TRANSCRIPT_CREATED_FROM_LOCAL_AUDIO\n".write(to: payload.appendingPathComponent("transcript-status.txt"), atomically: true, encoding: .utf8)
            try "VIDEO_SAVED\n".write(to: payload.appendingPathComponent("media-status.txt"), atomically: true, encoding: .utf8)
        } catch { throw AutomationFailure.speechTranscriptionFailed }
    }

    private static func harvest(_ r: AutomationRequest, job: URL) async throws -> AutomationReceipt {
        let library = try LibraryDestination.prepare(LibraryDestination.library(in: job.path))
        let video: URL
        switch r.source {
        case .local(let file):
            video = try stageLocalFixture(file, library: library)
        case .url:
            throw AutomationFailure.networkDisabled
        }
        if r.transcribeLocal { try await prepareSpeech(video: video, job: job) }
        guard let attrs = try? fm.attributesOfItem(atPath: video.path),
              attrs[.type] as? FileAttributeType == .typeRegular else { throw AutomationFailure.videoUnavailable }
        let options = VisualOptions(mode: .hybrid, sensitivity: .detailed, interval: 5, format: .jpeg,
                                    recognizeText: true, timestampTranscript: true, zip: true,
                                    includeMedia: r.includeMedia)
        let package: URL
        do {
            // Speech, when explicitly requested, was prepared once in the private fixture.
            // No implicit transcription, model download, or URL acquisition.
            package = try await VisualKnowledgeEngine.extract(video: video, destination: library.path,
                options: options, whisperModel: nil, generateMissingTranscript: false,
                automatic: true, progress: { _, _ in })
        } catch { throw AutomationFailure.packageFailed }
        let archive = package.appendingPathComponent("AI-Knowledge-Feed-Package.zip")
        guard LibraryDestination.contains(archive, in: job),
              let archiveAttributes = try? fm.attributesOfItem(atPath: archive.path),
              archiveAttributes[.type] as? FileAttributeType == .typeRegular else { throw AutomationFailure.packageFailed }
        // The engine already checked membership, CRC, extracted-file hashes and manifest bytes.
        // Decode the actual produced manifest; do not report success merely because a file exists.
        let manifest: KnowledgeExportManifest
        let digest: String
        do {
            let raw = try ProcessingCommand.checked("/usr/bin/unzip", ["-p", archive.path, "manifest.json"])
            manifest = try JSONDecoder().decode(KnowledgeExportManifest.self, from: Data(raw.utf8))
            digest = try LocalMediaOrigin.digestFile(archive)
        } catch { throw AutomationFailure.packageFailed }
        guard manifest.formatVersion == 2, manifest.harvesterVersion == "1.8.5", manifest.harvesterBuild == "10911", manifest.profile == (r.includeMedia ? "complete" : "compact") else {
            throw AutomationFailure.packageFailed
        }
        let files = Set(manifest.files.map(\.path))
        guard files.contains("knowledge-package.md"), files.contains("snapshot-index.json"),
              files.contains("snapshot-ocr.json"), files.contains(where: { $0.hasPrefix("Snapshots/") }) else {
            throw AutomationFailure.packageFailed
        }
        var missing: [String] = []
        if !files.contains("transcript.md") { missing.append("transcript.md") }
        if !files.contains("transcript-timestamped.srt") && !files.contains("captions.srt") {
            missing.append("timed_transcript_or_captions")
        }
        if r.transcribeLocal {
            guard missing.isEmpty, files.contains("transcript-timestamped.srt"),
                  files.contains("transcript-status.txt"),
                  let quality = manifest.cueQuality, !quality.isEmpty else {
                throw AutomationFailure.speechTranscriptionFailed
            }
        }
        if r.includeMedia && !files.contains(where: { $0.hasPrefix("source-video.") }) {
            throw AutomationFailure.packageFailed
        }
        return AutomationReceipt(status: missing.isEmpty ? "complete" : "partial",
                                 code: missing.isEmpty ? "verified_archive" : "verified_archive_missing_evidence",
                                 jobId: r.id.uuidString.lowercased(), archivePath: archive.path,
                                 archiveSha256: digest, missingEvidence: missing.sorted(),
                                 omissions: manifest.omissions.keys.sorted())
    }

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["capabilities"] {
            let capabilities: [String: Any] = [
                "schema_version": 1, "status": "developer_preview",
                "modes": ["local_mp4_fixture", "local_mp4_speech_fixture"],
                "harvester_version": "1.8.5", "harvester_build": "10911",
                "automation_revision": "rc2_offline_speech_preview", "network_enabled": false,
                "profiles": ["compact", "complete"], "unattended_ready": false,
                "browser_authentication": false, "network_listener": false
            ]
            if let data = try? JSONSerialization.data(withJSONObject: capabilities, options: [.sortedKeys]) {
                printJSON(data)
                exit(0)
            }
            exit(1)
        }
        var acceptedID: String?
        do {
            let r = try AutomationRequest.parse(args)
            acceptedID = r.id.uuidString.lowercased()
            let job = try makeJob(r)
            let receipt = try await harvest(r, job: job)
            let bytes = try encode(receipt)
            do { try bytes.write(to: job.appendingPathComponent("result.json"), options: .atomic) }
            catch { throw AutomationFailure.receiptFailed }
            printJSON(bytes)
            exit(receipt.status == "complete" ? 0 : 3)
        } catch {
            let code = (error as? AutomationFailure ?? .packageFailed).rawValue
            let receipt = AutomationReceipt(status: "failed", code: code, jobId: acceptedID,
                archivePath: nil, archiveSha256: nil, missingEvidence: [], omissions: [])
            // Failure JSON contains no third-party exception text, URL, cookies or raw logs.
            if let bytes = try? encode(receipt) { printJSON(bytes) }
            exit(1)
        }
    }
}
#endif
