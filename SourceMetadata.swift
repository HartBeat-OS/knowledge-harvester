import Foundation

/// Source-provided metadata only. Never invent keywords or retain the raw extractor payload.
struct SourceMetadata {
    let description: String?
    let hashtags: [String]

    private static let hashtagPattern = #"(?<![\p{L}\p{M}\p{N}_#/])#[\p{L}\p{M}\p{N}_]+"#

    private static func key(_ tag: String) -> String {
        tag.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// A terminal hashtag immediately followed by a clipping marker is not evidence of a whole tag.
    /// An independent, complete occurrence (or a structured hashtag field) may still establish it.
    private static func scan(_ text: String) -> (complete: [String], clipped: [String]) {
        let clean = text.replacingOccurrences(of: #"(?i)https?://[^\s]+"#, with: " ", options: .regularExpression)
        let regex = try! NSRegularExpression(pattern: hashtagPattern)
        let clippingRegex = try! NSRegularExpression(pattern: hashtagPattern + #"(?=(?:\.{3,}|…)\s*$)"#)
        let bounds = NSRange(clean.startIndex..., in: clean)
        let clippedRange = clippingRegex.firstMatch(in: clean, range: bounds)?.range
        var complete: [String] = [], clipped: [String] = []
        for match in regex.matches(in: clean, range: bounds) {
            guard let range = Range(match.range, in: clean) else { continue }
            let tag = String(clean[range])
            if let clippedRange, match.range == clippedRange { clipped.append(tag) }
            else { complete.append(tag) }
        }
        return (complete, clipped)
    }

    static func extract(from fields: [String: Any]) -> SourceMetadata {
        let description = fields["description"] as? String
        let title = fields["title"] as? String
        let explicit = fields["hashtags"] as? [String] ?? []
        // Ordinary extractor tags are keywords, not necessarily published hashtags.
        let tags = (fields["tags"] as? [String] ?? []).filter {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#")
        }
        var result: [String] = [], seen = Set<String>()
        func append(_ tag: String) {
            if seen.insert(key(tag)).inserted { result.append(tag) }
        }
        for text in [description, title].compactMap({ $0 }) {
            // URL fragments are not social hashtags.
            for tag in scan(text).complete { append(tag) }
        }
        for raw in explicit + tags {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let tag = trimmed.hasPrefix("#") ? trimmed : "#" + trimmed
            if tag.range(of: #"^#[\p{L}\p{M}\p{N}_]+$"#, options: .regularExpression) != nil {
                append(tag)
            }
        }
        return SourceMetadata(description: description, hashtags: result)
    }

    /// Older sidecars have no per-tag provenance. Only remove a clipped occurrence if the
    /// available source text also establishes a longer matching tag and never the complete short tag.
    /// Keep all other lines unchanged; callers use the result only in a newly generated package.
    static func cleanLegacyHashtagText(_ body: String, description: String?, title: String?) -> String {
        let scans = [description, title].compactMap { $0 }.map { scan($0) }
        let complete = Set(scans.flatMap { $0.complete }.map { key($0) })
        let clipped = Set(scans.flatMap { $0.clipped }.map { key($0) })
        let removable = clipped.filter { candidate in
            !complete.contains(candidate) && complete.contains { $0.hasPrefix(candidate) }
        }
        guard !removable.isEmpty else { return body }
        return body.components(separatedBy: "\n").filter {
            !removable.contains(key($0.trimmingCharacters(in: .whitespacesAndNewlines)))
        }.joined(separator: "\n")
    }

    static func readExtractorFile(_ url: URL) -> SourceMetadata? {
        guard let data = try? Data(contentsOf: url),
              let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return extract(from: fields)
    }

    /// Missing source data produces no file. Preserve existing sidecars and user edits.
    func writeSidecars(to directory: URL) throws {
        func writeIfMissing(_ body: String, name: String) throws {
            let file = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: file.path) { return }
            try Data(body.utf8).write(to: file, options: .withoutOverwriting)
        }
        if let description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try writeIfMissing(description, name: "description.txt")
        }
        if !hashtags.isEmpty {
            try writeIfMissing(hashtags.joined(separator: "\n") + "\n", name: "hashtags.txt")
        }
    }
}
