import Foundation

@main
struct SpeechTranscriptTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("speech-transcript-test-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let prefix = root.appendingPathComponent("recognition").path
        let cues = "1\n00:00:00,000 --> 00:00:01,500\nOriginal test speech.\n"
        var calls = 0
        let transcript = try SpeechTranscript.recognize(model: "/test/model.en.bin", wav: "/test/audio.wav", prefix: prefix) { args in
            calls += 1
            precondition(args == ["-m", "/test/model.en.bin", "-f", "/test/audio.wav", "-l", "en", "-otxt", "-osrt", "-of", prefix])
            try Data(" Original test speech.\n".utf8).write(to: URL(fileURLWithPath: prefix + ".txt"))
            try Data(cues.utf8).write(to: URL(fileURLWithPath: prefix + ".srt"))
        }
        precondition(calls == 1 && transcript.text == "Original test speech." && transcript.cues == cues)
        let output = root.appendingPathComponent("transcript.md")
        let markdown = "# Test\n\n" + transcript.text
        try transcript.save(markdown: markdown, to: output)
        let timing = SpeechTranscript.timingURL(for: output)
        precondition(timing.lastPathComponent == "transcript-timestamped.srt")
        precondition(try! String(contentsOf: output, encoding: .utf8) == markdown)
        precondition(try! String(contentsOf: timing, encoding: .utf8) == cues)
        do { try transcript.save(markdown: "overwrite", to: output); preconditionFailure("Overwrote existing pair") } catch {}
        precondition(try! String(contentsOf: output, encoding: .utf8) == markdown)
        precondition(try! String(contentsOf: timing, encoding: .utf8) == cues)
        let existing = root.appendingPathComponent("transcript (2).md")
        let paired = SpeechTranscript.timingURL(for: existing)
        precondition(paired.lastPathComponent == "transcript-timestamped (2).srt")
        try Data("existing".utf8).write(to: existing)
        do { try transcript.save(markdown: "overwrite", to: existing); preconditionFailure("Overwrote prior text") } catch {}
        precondition(!fm.fileExists(atPath: paired.path))
        precondition(try! String(contentsOf: existing, encoding: .utf8) == "existing")
        let next = root.appendingPathComponent("transcript (3).md")
        try transcript.save(markdown: markdown, to: next)
        precondition(fm.fileExists(atPath: SpeechTranscript.timingURL(for: next).path))
        do { _ = try SpeechTranscript(text: " ", cues: cues); preconditionFailure("Accepted empty text") } catch {}
        do { _ = try SpeechTranscript(text: "speech", cues: "not a timed cue"); preconditionFailure("Accepted invalid SRT") } catch {}
        try fm.removeItem(atPath: prefix + ".srt")
        do {
            _ = try SpeechTranscript.recognize(model: "/test/model.bin", wav: "/test/audio.wav", prefix: prefix) { args in
                calls += 1
                precondition(args.contains("auto"))
            }
            preconditionFailure("Accepted missing SRT")
        } catch {}
        precondition(calls == 2)
        print("Single-pass Whisper pair, timing validation and no-overwrite tests passed.")
    }
}
