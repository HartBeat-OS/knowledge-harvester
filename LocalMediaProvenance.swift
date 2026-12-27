import Foundation
import CryptoKit

/// User-entered references are provenance only. Never contact these URLs or use them as paths.
struct LocalSourceAttribution: Codable, Sendable, Equatable {
    var label = ""
    var reference = ""
    var cleanLabel: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanReference: String { reference.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool {
        guard CaptureSource.validLabel(cleanLabel), cleanReference.utf8.count <= 8192,
              CaptureSource.validReference(cleanReference) else { return false }
        if let selected = CaptureSource.knownPlatform(named: cleanLabel),
           let host = URL(string: cleanReference)?.host,
           let detected = CaptureSource.detectedPlatform(for: host), selected != detected { return false }
        return true
    }
    var display: String {
        if !cleanLabel.isEmpty { return cleanLabel }
        if let host = URL(string: cleanReference)?.host { return CaptureSource.detectedPlatform(for: host) ?? host }
        return "Local / Unknown"
    }
    var markdown: String {
        let escaped = CaptureSource(name: display, platform: "", attribution: "").markdownName
        return "Source: " + escaped + "\n\nSource attribution: supplied or retained source information; not independently verified.\n\n"
    }
}

struct LocalMediaOrigin: Sendable {
    let title: String
    let associatedFolder: URL?
    let attribution: LocalSourceAttribution
    static let transcriptFolder = "Local Media"
    static let frameFolder = "Intelligent Video Frame Harvester"
    static let receiptName = "local-media-receipt.json"

    private static func boundedData(_ url: URL, limit: Int = 128 * 1024) -> Data? {
        guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              v.isRegularFile == true, v.isSymbolicLink != true, let size = v.fileSize, size <= limit else { return nil }
        return try? Data(contentsOf: url)
    }
    private static func text(_ url: URL, limit: Int = 128 * 1024) -> String? {
        boundedData(url, limit: limit).flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func inspect(_ input: URL) -> LocalMediaOrigin {
        let media = input.standardizedFileURL.resolvingSymlinksInPath()
        let parent = media.deletingLastPathComponent()
        let external = LocalMediaOrigin(title: CreatorLibraryStorage.safeName(media.deletingPathExtension().lastPathComponent, fallback: "Local media"), associatedFolder: nil, attribution: .init())
        guard ["video.mp4", "audio.mp3", "audio-original.caf"].contains(media.lastPathComponent) else { return external }
        // Require a branded library ancestor and evidence of an actual acquisition, not just a filename.
        let parts = parent.pathComponents
        guard let index = parts.lastIndex(of: LibraryDestination.name), index + 2 < parts.count else { return external }
        let category = parts[index + 1]
        let depth = parts.count - index - 1
        let source = text(parent.appendingPathComponent("source-url.txt")) ?? ""
        guard CaptureSource.validReference(source) else { return external }
        let detected = (URL(string: source)?.host).flatMap { CaptureSource.detectedPlatform(for: $0) }
        let label: String
        if depth == 2, let platform = CaptureSource.knownPlatform(named: category), detected == platform,
           boundedData(parent.appendingPathComponent("media-status.txt")) != nil || !(text(parent.appendingPathComponent("source-id.txt")) ?? "").isEmpty {
            label = platform
        } else if depth == 2, ["Screen Capture", "Audio Captures"].contains(category),
                  boundedData(parent.appendingPathComponent("media-status.txt")) != nil,
                  let data = boundedData(parent.appendingPathComponent("capture-metadata.json")),
                  let meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  (meta["source_url"] as? String ?? "") == source {
            label = (meta["source_name"] as? String) ?? detected ?? ""
        } else if depth == 3, let platform = CaptureSource.knownPlatform(named: category), detected == platform,
                  let receipt = CreatorLibraryStorage.readReceipt(parent), !receipt.item.local,
                  receipt.item.source == source, CreatorLibraryStorage.validReceipt(parent, saved: receipt),
                  (receipt.output == .video || (receipt.output == .audio && media.lastPathComponent == "audio.mp3")) {
            label = platform
        } else { return external }
        let a = LocalSourceAttribution(label: label, reference: source)
        guard a.valid else { return external }
        return LocalMediaOrigin(title: CreatorLibraryStorage.safeName(parent.lastPathComponent, fallback: external.title, video: true), associatedFolder: parent, attribution: a)
    }
    func resolved(_ supplied: LocalSourceAttribution) throws -> LocalSourceAttribution {
        if associatedFolder != nil { return attribution }
        guard supplied.valid else { throw CreatorLibraryStorage.fail("Enter a valid source name and HTTP(S) URL; platform and URL must agree.") }
        return supplied
    }
    static func digestFile(_ file: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = SHA256()
        while let bytes = try input.read(upToCount: 1024 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data: bytes)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    struct Receipt: Codable, Sendable {
        let sourceSHA256: String
        let attribution: LocalSourceAttribution
    }
    static func writeReceipt(in output: URL, digest: String, attribution: LocalSourceAttribution) throws {
        try JSONEncoder().encode(Receipt(sourceSHA256: digest, attribution: attribution))
            .write(to: output.appendingPathComponent(receiptName), options: .withoutOverwriting)
    }
    // Search only dedicated explicit transcription outputs in the selected library. No filename matching.
    static func matchingTranscript(for input: URL, in library: URL) throws -> (URL, LocalSourceAttribution)? {
        let root = library.appendingPathComponent(transcriptFolder, isDirectory: true)
        let receipts = CreatorLibraryStorage.childDirectories(root).compactMap { folder -> (URL, Receipt)? in
            guard let data = boundedData(folder.appendingPathComponent(receiptName)),
                  let receipt = try? JSONDecoder().decode(Receipt.self, from: data), receipt.attribution.valid else { return nil }
            return (folder, receipt)
        }
        guard !receipts.isEmpty else { return nil }
        let digest = try digestFile(input)
        // Deterministic order: preserve the first valid exact association rather than silently choosing a later re-transcription.
        for (folder, receipt) in receipts where receipt.sourceSHA256 == digest {
            guard let md = text(folder.appendingPathComponent("transcript.md"), limit: 32 * 1024 * 1024), !md.isEmpty,
                  let cues = text(folder.appendingPathComponent("transcript-timestamped.srt"), limit: 32 * 1024 * 1024), SpeechTranscript.hasTimedCues(cues) else { continue }
            return (folder, receipt.attribution)
        }
        return nil
    }
}
