import Foundation

enum VisualMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case smart = "Intelligent", fixed = "Fixed Interval", hybrid = "Hybrid"
    var id: String { rawValue }
    var usesChanges: Bool { self != .fixed }
    var usesInterval: Bool { self != .smart }
}
enum VisualSensitivity: String, CaseIterable, Identifiable, Codable, Sendable {
    case major = "Major changes", balanced = "Balanced", detailed = "Detailed"
    var id: String { rawValue }
    var threshold: Double {
        switch self { case .major: return 0.115; case .balanced: return 0.065; case .detailed: return 0.035 }
    }
}
enum VisualImageFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case jpeg = "JPEG", png = "PNG"
    var id: String { rawValue }
    var ext: String { self == .jpeg ? "jpg" : "png" }
}
struct VisualOptions: Codable, Sendable {
    let mode: VisualMode
    let sensitivity: VisualSensitivity
    let interval: Int
    let format: VisualImageFormat
    let recognizeText: Bool
    let timestampTranscript: Bool
    let zip: Bool
    // Optional for decoding earlier local snapshot indexes. Off unless explicitly selected.
    var includeMedia: Bool? = nil
    var fullEvidence: Bool { includeMedia == true }

    static let defaultMode: VisualMode = .hybrid
    static let defaultSensitivity: VisualSensitivity = .detailed
    static let defaultInterval = 5

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        func enabled(_ key: String) -> Bool { defaults.object(forKey: key) == nil || defaults.bool(forKey: key) }
        let interval = defaults.object(forKey: "ivkeInterval") == nil ? defaultInterval : defaults.integer(forKey: "ivkeInterval")
        return Self(mode: VisualMode(rawValue: defaults.string(forKey: "ivkeMode") ?? "") ?? defaultMode,
                    sensitivity: VisualSensitivity(rawValue: defaults.string(forKey: "ivkeSensitivity") ?? "") ?? defaultSensitivity,
                    interval: min(600, max(1, interval)),
                    format: VisualImageFormat(rawValue: defaults.string(forKey: "ivkeFormat") ?? "") ?? .jpeg,
                    recognizeText: enabled("ivkeOCR"), timestampTranscript: enabled("ivkeTimestampTranscript"),
                    zip: enabled("ivkeZip"), includeMedia: defaults.bool(forKey: "ivkeFullEvidence"))
    }
}
// Finder behavior is a UI preference, deliberately excluded from the exported VisualOptions manifest.
enum VisualCompletionAction: Equatable {
    case open(URL)
    case reveal([URL])
}
enum VisualCompletionPolicy {
    static let openDestinationKey = "ivkeOpenDestinationAfterHarvest"
    static func openDestinationEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: openDestinationKey) == nil || defaults.bool(forKey: openDestinationKey)
    }
    static func singleAction(outputs: [URL], automatic: Bool, cancelled: Bool, enabled: Bool) -> VisualCompletionAction? {
        guard enabled, !cancelled, let first = outputs.first else { return nil }
        if outputs.count > 1 { return .reveal(outputs) }
        // A newly acquired video lives beside its package. For a standalone run, open the package itself.
        return .open(automatic ? first.deletingLastPathComponent() : first)
    }
    static func batchFolder(root: URL, finished: Bool, packagesSaved: Int, enabled: Bool) -> URL? {
        guard finished, packagesSaved > 0, enabled else { return nil }
        return root
    }
}
struct VisualFingerprint: Sendable {
    let pixels: [UInt8]
    let words: Set<String>
    // Grayscale distance includes spatially distributed, smaller changes.
    func difference(from other: Self) -> Double {
        guard pixels.count == other.pixels.count, !pixels.isEmpty else { return 1 }
        let total = zip(pixels, other.pixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return Double(total) / Double(pixels.count * 255)
    }
    func textDifference(from other: Self) -> Double {
        guard !words.isEmpty, !other.words.isEmpty else { return 0 }
        return 1 - Double(words.intersection(other.words).count) / Double(words.union(other.words).count)
    }
}
struct VisualDecision: Sendable {
    let reason: String
}
struct VisualSelector {
    let options: VisualOptions
    private var lastSaved: VisualFingerprint?
    private var previous: VisualFingerprint?
    private var lastSavedTime: Double = -.infinity
    private var nextInterval: Double = 0
    init(options: VisualOptions) { self.options = options }

    mutating func evaluate(time: Double, fingerprint: VisualFingerprint?) -> VisualDecision? {
        guard time.isFinite, time >= 0, time > lastSavedTime else { return nil }
        let scheduled = options.mode.usesInterval && time + 0.0001 >= nextInterval
        var reason: String?
        if lastSavedTime == -.infinity { reason = "initial" }
        else if scheduled { reason = "interval" }
        else if options.mode.usesChanges, let fingerprint, let saved = lastSaved, let previous {
            let change = fingerprint.difference(from: saved)
            let stability = fingerprint.difference(from: previous)
            let text = fingerprint.textDifference(from: saved)
            let threshold = options.sensitivity.threshold
            // Hold on a changed frame until two adjacent samples look similar.
            // Confirm text changes only if the underlying picture also changed.
            let stable = stability < max(0.012, threshold / 2)
            if stable && time - lastSavedTime >= 1 &&
                (change >= threshold || (options.recognizeText && text >= 0.35 && change >= threshold / 4)) {
                reason = change >= threshold ? "visual change" : "text change"
            }
        }
        previous = fingerprint
        guard let reason else { return nil }
        if scheduled {
            let interval = Double(max(1, options.interval))
            nextInterval = (floor(time / interval) + 1) * interval
        }
        lastSavedTime = time
        lastSaved = fingerprint
        return VisualDecision(reason: reason)
    }
}
enum VisualPolicy {
    static let maxDuration = 4.0 * 3600
    static let maxSnapshots = 2000
    static let maxInputs = 20
    static func valid(duration: Double, options: VisualOptions) -> Bool {
        guard duration.isFinite, duration > 0, duration <= maxDuration,
              (1...600).contains(options.interval) else { return false }
        return !options.mode.usesInterval || ceil(duration / Double(options.interval)) <= Double(maxSnapshots)
    }
    static func times(duration: Double, options: VisualOptions) -> [Double] {
        guard valid(duration: duration, options: options) else { return [] }
        let step = options.mode.usesChanges ? 1 : Double(options.interval)
        return Array(stride(from: 0.0, to: duration, by: step))
    }
    static func timecode(_ seconds: Double) -> String {
        let milliseconds = Int(max(0, seconds) * 1000)
        return String(format: "%02d-%02d-%02d-%03d", milliseconds / 3600000,
                      (milliseconds / 60000) % 60, (milliseconds / 1000) % 60, milliseconds % 1000)
    }
    static func filename(index: Int, time: Double, format: VisualImageFormat) -> String {
        String(format: "%04d", index) + "_" + timecode(time) + "." + format.ext
    }
}



// Export diagnostics are observations, never edits to the original evidence.
struct KnowledgeCueQuality: Codable, Sendable {
    let file: String
    var validCues = 0
    var malformedCues = 0
    var invalidRanges = 0
    var outOfOrderStarts = 0
    var overlappingCues = 0
    var roundingOverruns = 0
    var materialOverruns = 0
    var maximumOverrunSeconds = 0.0
    var repeatedAdjacentCues = 0
    var denseCues = 0
}
struct KnowledgePostIdentity: Codable, Sendable {
    let platform: String
    let id: String
}
enum KnowledgeEvidenceQuality {
    static let roundingTolerance = 0.1
    static func mediaStatus(hasVideo: Bool, hasAudio: Bool) -> String {
        switch (hasVideo, hasAudio) {
        case (true, true): return "VIDEO_AND_AUDIO_SAVED"
        case (true, false): return "VIDEO_SAVED_NO_AUDIO"
        case (false, true): return "AUDIO_SAVED"
        case (false, false): return "PROCESSING_FAILED"
        }
    }
    // Only recognize explicit platform post routes; never resolve shortlinks or
    // interpret an extractor asset ID as a post ID.
    static func postIdentity(_ raw: String) -> KnowledgePostIdentity? {
        guard let url = URLComponents(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil, let host = url.host?.lowercased(),
              url.port == nil else { return nil }
        let p = url.path.split(separator: "/").map(String.init)
        let v = url.queryItems?.filter { $0.name == "v" } ?? []
        func identity(_ platform: String, _ id: String, numeric: Bool = false) -> KnowledgePostIdentity? {
            let pattern = numeric ? #"^[0-9]{1,32}$"# : #"^[A-Za-z0-9_-]{1,128}$"#
            guard id.range(of: pattern, options: .regularExpression) != nil else { return nil }
            return KnowledgePostIdentity(platform: platform, id: id)
        }
        switch host {
        case "youtube.com", "www.youtube.com", "m.youtube.com":
            if p == ["watch"], v.count == 1, let id = v[0].value { return identity("youtube", id) }
            if p.count == 2, ["shorts", "live", "embed"].contains(p[0]) { return identity("youtube", p[1]) }
        case "youtu.be":
            if p.count == 1 { return identity("youtube", p[0]) }
        case "tiktok.com", "www.tiktok.com", "m.tiktok.com":
            if p.count == 3, p[0].hasPrefix("@"), p[1] == "video" { return identity("tiktok", p[2], numeric: true) }
        case "instagram.com", "www.instagram.com":
            if p.count == 2, ["reel", "reels", "p", "tv"].contains(p[0]) { return identity("instagram", p[1]) }
        case "x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com":
            if p.count >= 3, p[1] == "status" { return identity("x", p[2], numeric: true) }
            if p.count >= 3, p[0] == "i", p[1] == "status" { return identity("x", p[2], numeric: true) }
            if p.count >= 4, p[0] == "i", p[1] == "web", p[2] == "status" { return identity("x", p[3], numeric: true) }
        case "facebook.com", "www.facebook.com", "m.facebook.com":
            if p.count == 2, p[0] == "reel" { return identity("facebook", p[1], numeric: true) }
            if p == ["watch"], v.count == 1, let id = v[0].value { return identity("facebook", id, numeric: true) }
        default: break
        }
        return nil
    }
    static func analyzeCues(_ raw: String, duration: Double, file: String) -> KnowledgeCueQuality {
        var result = KnowledgeCueQuality(file: file)
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.replacingOccurrences(of: #"\n[ \t]*\n+"#, with: "\n\n", options: .regularExpression).components(separatedBy: "\n\n")
        let timing = try! NSRegularExpression(pattern: #"^\s*([0-9]{2,}):([0-9]{2}):([0-9]{2}),([0-9]{3})[ \t]+-->[ \t]+([0-9]{2,}):([0-9]{2}):([0-9]{2}),([0-9]{3})(?:[ \t]+.*)?\s*$"#)
        var previousStart: Double?
        var latestEnd: Double?
        var previousWords: [String] = []
        for block in blocks where !block.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = block.components(separatedBy: "\n")
            let timingLines = lines.indices.filter { lines[$0].contains("-->") }
            guard timingLines.count == 1, let index = timingLines.first,
                  let match = timing.firstMatch(in: lines[index], range: NSRange(location: 0, length: lines[index].utf16.count)) else {
                result.malformedCues += 1; previousWords = []; continue
            }
            let line = lines[index]
            func seconds(_ offset: Int) -> Double? {
                let values = (offset..<(offset + 4)).compactMap { n -> Double? in
                    guard let range = Range(match.range(at: n), in: line) else { return nil }
                    return Double(line[range])
                }
                guard values.count == 4, values[1] < 60, values[2] < 60 else { return nil }
                let seconds = values[0] * 3600 + values[1] * 60 + values[2] + values[3] / 1000
                return seconds.isFinite ? seconds : nil
            }
            guard let start = seconds(1), let end = seconds(5), end > start else {
                result.invalidRanges += 1; previousWords = []; continue
            }
            result.validCues += 1
            if let previousStart, start < previousStart { result.outOfOrderStarts += 1 }
            if let latestEnd, start < latestEnd { result.overlappingCues += 1 }
            previousStart = start
            latestEnd = max(latestEnd ?? end, end)
            if duration.isFinite, duration > 0, end > duration {
                let excess = end - duration
                result.maximumOverrunSeconds = max(result.maximumOverrunSeconds, excess)
                if excess <= roundingTolerance + 0.000001 { result.roundingOverruns += 1 }
                else { result.materialOverruns += 1 }
            }
            // Review hints only: exact adjacent normalized phrase repetition and
            // unusually high word rate. Neither establishes recognition error.
            let body = lines.dropFirst(index + 1).joined(separator: " ")
            let words = body.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if words.count >= 4, words == previousWords { result.repeatedAdjacentCues += 1 }
            if words.count >= 8, Double(words.count) / (end - start) > 8 { result.denseCues += 1 }
            previousWords = words
        }
        return result
    }
}
