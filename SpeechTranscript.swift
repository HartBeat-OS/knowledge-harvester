import Foundation

// One recognition invocation produces both representations. The outputs are
// read before the caller's private temporary workspace is removed.
struct SpeechTranscript: Sendable {
    let text: String
    let cues: String

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "HartBeatSpeechTranscript", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    static func hasTimedCues(_ value: String) -> Bool {
        let pattern = #"(?m)^\d{2,}:\d{2}:\d{2},\d{3}[ \t]+-->[ \t]+\d{2,}:\d{2}:\d{2},\d{3}[^\r\n]*\r?\n[ \t]*\S"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    init(text: String, cues: String) throws {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, Self.hasTimedCues(cues) else {
            throw Self.failure("Whisper did not produce both nonempty text and timestamped cues.")
        }
        self.text = body
        self.cues = cues
    }

    static func recognize(model: String, wav: String, prefix: String,
                          invoke: ([String]) throws -> Void) throws -> Self {
        let language = URL(fileURLWithPath: model).lastPathComponent.contains(".en") ? "en" : "auto"
        try invoke(["-m", model, "-f", wav, "-l", language, "-otxt", "-osrt", "-of", prefix])
        return try Self(text: String(contentsOfFile: prefix + ".txt", encoding: .utf8),
                        cues: String(contentsOfFile: prefix + ".srt", encoding: .utf8))
    }

    // Write the matched pair without replacing any prior artifact. If Markdown
    // cannot be saved, remove only the SRT created by this invocation.
    func save(markdown: String, to output: URL) throws {
        let timing = Self.timingURL(for: output)
        try Data(cues.utf8).write(to: timing, options: .withoutOverwriting)
        do {
            try Data(markdown.utf8).write(to: output, options: .withoutOverwriting)
        } catch {
            try? FileManager.default.removeItem(at: timing)
            throw error
        }
    }

    static func timingURL(for markdown: URL) -> URL {
        let stem = markdown.deletingPathExtension().lastPathComponent
        let suffix = String(stem.dropFirst("transcript".count))
        return markdown.deletingLastPathComponent().appendingPathComponent("transcript-timestamped" + suffix + ".srt")
    }
}
