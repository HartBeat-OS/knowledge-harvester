import Foundation
import AVFoundation
import CoreVideo

@main
enum VisualKnowledgeTests {
    static func options(_ mode: VisualMode, interval: Int = 4, zip: Bool = true) -> VisualOptions {
        VisualOptions(mode: mode, sensitivity: .balanced, interval: interval, format: .jpeg,
                      recognizeText: false, timestampTranscript: false, zip: zip)
    }
    static func makeVideo(_ file: URL) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180
        ])
        guard writer.canAdd(input) else { throw VisualKnowledgeEngine.fail("Cannot add fixture video input.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? VisualKnowledgeEngine.fail("Fixture writer failed.") }
        writer.startSession(atSourceTime: .zero)
        for n in 0..<24 {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? VisualKnowledgeEngine.fail("Fixture writer stopped.") }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess,
                  let buffer else { throw VisualKnowledgeEngine.fail("Cannot make fixture pixels.") }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, n < 8 ? 0 : 255, CVPixelBufferGetBytesPerRow(buffer) * 180)
                // Opaque black/white frames.
                let bytes = base.assumingMemoryBound(to: UInt8.self)
                for row in 0..<180 { for col in 0..<320 { bytes[row * CVPixelBufferGetBytesPerRow(buffer) + col * 4 + 3] = 255 } }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(n), timescale: 4)) else {
                throw writer.error ?? VisualKnowledgeEngine.fail("Fixture append failed.")
            }
        }
        writer.endSession(atSourceTime: CMTime(seconds: 6, preferredTimescale: 600))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? VisualKnowledgeEngine.fail("Fixture finalize failed.") }
    }
    static func main() async throws {
        precondition(KnowledgeEvidenceQuality.mediaStatus(hasVideo: true, hasAudio: true) == "VIDEO_AND_AUDIO_SAVED")
        precondition(KnowledgeEvidenceQuality.mediaStatus(hasVideo: true, hasAudio: false) == "VIDEO_SAVED_NO_AUDIO")
        precondition(KnowledgeEvidenceQuality.mediaStatus(hasVideo: false, hasAudio: true) == "AUDIO_SAVED")
        precondition(KnowledgeEvidenceQuality.mediaStatus(hasVideo: false, hasAudio: false) == "PROCESSING_FAILED")
        precondition(KnowledgeEvidenceQuality.postIdentity("https://x.com/user/status/123456/video/1?token=discard")?.id == "123456")
        precondition(KnowledgeEvidenceQuality.postIdentity("https://www.facebook.com/watch?v=456&ref=discard")?.id == "456")
        precondition(KnowledgeEvidenceQuality.postIdentity("https://youtu.be/abc123")?.platform == "youtube")
        precondition(KnowledgeEvidenceQuality.postIdentity("https://www.instagram.com/reel/ABC_123/")?.id == "ABC_123")
        precondition(KnowledgeEvidenceQuality.postIdentity("https://vm.tiktok.com/ABC/") == nil)
        precondition(KnowledgeEvidenceQuality.postIdentity("https://x.com.evil.example/user/status/123") == nil)
        precondition(KnowledgeEvidenceQuality.postIdentity("https://user:pass@x.com/user/status/123") == nil)
        let cues = """
        1
        00:00:00,000 --> 00:00:01,000
        This is a repeated phrase.

        2
        00:00:00,500 --> 00:00:01,500
        This is a repeated phrase.

        3
        00:00:00,400 --> 00:00:00,600
        one two three four five six seven eight nine

        4
        00:00:05,000 --> 00:00:06,025
        Small rounding overrun.

        5
        00:00:05,500 --> 00:00:07,600
        Material timing overrun.

        6
        00:00:03,000 --> 00:00:02,000
        Invalid range.

        7
        bad --> timestamp
        Malformed timing.
        """
        let quality = KnowledgeEvidenceQuality.analyzeCues(cues, duration: 6, file: "fixture.srt")
        precondition(quality.validCues == 5 && quality.invalidRanges == 1 && quality.malformedCues == 1)
        precondition(quality.roundingOverruns == 1 && quality.materialOverruns == 1)
        precondition(abs(quality.maximumOverrunSeconds - 1.6) < 0.001)
        precondition(quality.outOfOrderStarts == 1 && quality.overlappingCues == 3)
        precondition(quality.repeatedAdjacentCues == 1 && quality.denseCues == 1)
        precondition(KnowledgeEvidenceQuality.analyzeCues("", duration: 6, file: "empty.srt").validCues == 0)
        print("Knowledge evidence quality policy tests passed (media status, post identity, timing, speech review).")
        let suite = "com.hartbeatos.visual-tests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Cannot create fixture preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(VisualCompletionPolicy.openDestinationEnabled(in: defaults))
        defaults.set(false, forKey: VisualCompletionPolicy.openDestinationKey)
        precondition(!VisualCompletionPolicy.openDestinationEnabled(in: defaults))
        defaults.set(true, forKey: VisualCompletionPolicy.openDestinationKey)
        precondition(VisualCompletionPolicy.openDestinationEnabled(in: defaults))
        let media = URL(fileURLWithPath: "/test/library/clip", isDirectory: true)
        let package = media.appendingPathComponent("AI Knowledge Package", isDirectory: true)
        let second = URL(fileURLWithPath: "/test/library/other/package", isDirectory: true)
        precondition(VisualCompletionPolicy.singleAction(outputs: [package], automatic: true, cancelled: false, enabled: true) == .open(media))
        precondition(VisualCompletionPolicy.singleAction(outputs: [package], automatic: false, cancelled: false, enabled: true) == .open(package))
        precondition(VisualCompletionPolicy.singleAction(outputs: [package, second], automatic: false, cancelled: false, enabled: true) == .reveal([package, second]))
        precondition(VisualCompletionPolicy.singleAction(outputs: [], automatic: true, cancelled: false, enabled: true) == nil)
        precondition(VisualCompletionPolicy.singleAction(outputs: [package], automatic: true, cancelled: false, enabled: false) == nil)
        precondition(VisualCompletionPolicy.singleAction(outputs: [package], automatic: true, cancelled: true, enabled: true) == nil)
        precondition(VisualCompletionPolicy.batchFolder(root: media, finished: true, packagesSaved: 2, enabled: true) == media)
        precondition(VisualCompletionPolicy.batchFolder(root: media, finished: false, packagesSaved: 2, enabled: true) == nil)
        precondition(VisualCompletionPolicy.batchFolder(root: media, finished: true, packagesSaved: 0, enabled: true) == nil)
        precondition(VisualCompletionPolicy.batchFolder(root: media, finished: true, packagesSaved: 2, enabled: false) == nil)
        let initial = VisualOptions.saved(in: defaults)
        precondition(initial.mode == .hybrid && initial.sensitivity == .detailed && initial.interval == 5 && initial.format == .jpeg)
        precondition(initial.recognizeText && initial.timestampTranscript && initial.zip && !initial.fullEvidence)
        defaults.set(true, forKey: "ivkeFullEvidence")
        precondition(VisualOptions.saved(in: defaults).fullEvidence)
        defaults.set(VisualMode.smart.rawValue, forKey: "ivkeMode")
        defaults.set(VisualSensitivity.balanced.rawValue, forKey: "ivkeSensitivity")
        defaults.set(false, forKey: "ivkeOCR")
        defaults.set(false, forKey: "ivkeTimestampTranscript")
        defaults.set(VisualImageFormat.png.rawValue, forKey: "ivkeFormat")
        defaults.set(999, forKey: "ivkeInterval")
        defaults.set(false, forKey: "ivkeZip")
        let custom = VisualOptions.saved(in: defaults)
        precondition(custom.mode == .smart && custom.sensitivity == .balanced && custom.format == .png && custom.interval == 600 && !custom.recognizeText && !custom.timestampTranscript && !custom.zip)
        let black = VisualFingerprint(pixels: Array(repeating: 0, count: 64), words: ["intro"])
        let white = VisualFingerprint(pixels: Array(repeating: 255, count: 64), words: ["results"])
        var smart = VisualSelector(options: options(.smart))
        precondition(smart.evaluate(time: 0, fingerprint: black)?.reason == "initial")
        precondition(smart.evaluate(time: 1, fingerprint: black) == nil)
        precondition(smart.evaluate(time: 2, fingerprint: white) == nil)
        precondition(smart.evaluate(time: 3, fingerprint: white)?.reason == "visual change")
        precondition(smart.evaluate(time: 4, fingerprint: white) == nil)
        var hybrid = VisualSelector(options: options(.hybrid))
        let decisions = (0...5).compactMap { t in hybrid.evaluate(time: Double(t), fingerprint: t < 2 ? black : white)?.reason }
        precondition(decisions == ["initial", "visual change", "interval"])
        precondition(VisualPolicy.times(duration: 6, options: options(.fixed, interval: 2)) == [0, 2, 4])
        precondition(VisualPolicy.times(duration: 0, options: options(.smart)).isEmpty)
        precondition(!VisualPolicy.valid(duration: 4000, options: options(.fixed, interval: 1)))
        precondition(VisualPolicy.filename(index: 1, time: 10.5, format: .jpeg) == "0001_00-00-10-500.jpg")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ivke-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let src = root.appendingPathComponent("test.mp4")
        try await makeVideo(src)
        let original = try Data(contentsOf: src)
        let dest = root.appendingPathComponent(LibraryDestination.name)
        let missing = root.appendingPathComponent("missing.mp4")
        let partial = await VisualKnowledgeEngine.processFiles([src, missing], destination: dest.path,
            options: options(.fixed, interval: 4, zip: false), whisperModel: nil) { _, _ in }
        precondition(partial.outputs.count == 1 && !partial.cancelled && partial.summary.contains("1 failed"))
        precondition(!FileManager.default.fileExists(atPath: partial.outputs[0].appendingPathComponent(VisualKnowledgeEngine.sourceVideoFolder).path))
        let copiedBatch = await VisualKnowledgeEngine.processFiles([src, missing], destination: dest.path,
            options: options(.fixed, interval: 4, zip: false), whisperModel: nil, copySourceVideo: true) { _, _ in }
        precondition(copiedBatch.outputs.count == 1 && copiedBatch.summary.contains("1 failed"))
        let batchVideo = copiedBatch.outputs[0].appendingPathComponent("Source Video").appendingPathComponent(src.lastPathComponent)
        let batchBytes = try Data(contentsOf: batchVideo)
        precondition(batchBytes == original)
        precondition(copiedBatch.outputs[0] != partial.outputs[0])
        precondition(!FileManager.default.fileExists(atPath: copiedBatch.outputs[0].appendingPathComponent("AI-Knowledge-Feed-Package.zip").path))
        let failed = await VisualKnowledgeEngine.processFiles([missing], destination: dest.path,
            options: options(.fixed, interval: 4, zip: false), whisperModel: nil) { _, _ in }
        precondition(failed.outputs.isEmpty && !failed.cancelled && failed.summary.contains("1 failed"))
        for (mode, interval, expected) in [(VisualMode.smart, 4, 2), (.fixed, 2, 3), (.hybrid, 4, 3)] {
            let output = try await VisualKnowledgeEngine.extract(video: src, destination: dest.path, options: options(mode, interval: interval), whisperModel: nil) { _, _ in }
            let index = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: output.appendingPathComponent("snapshot-index.json")))
            precondition(index.snapshots.count == expected, "Unexpected \(mode) snapshot count: \(index.snapshots.count)")
            precondition(index.snapshots.map(\.seconds) == index.snapshots.map(\.seconds).sorted())
            precondition(index.transcriptStatus.contains("No source transcript"))
            precondition(FileManager.default.fileExists(atPath: output.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path))
            precondition(!FileManager.default.fileExists(atPath: output.appendingPathComponent("video.mp4").path))
            let unpacked = root.appendingPathComponent("unpacked-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: false)
            try VisualKnowledgeEngine.run("/usr/bin/unzip", ["-q", output.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path, "-d", unpacked.path])
            let exportedIndex = try JSONDecoder().decode(KnowledgeSnapshotIndex.self, from: Data(contentsOf: unpacked.appendingPathComponent("snapshot-index.json")))
            precondition(exportedIndex.formatVersion == 2 && exportedIndex.snapshots.count == index.snapshots.count)
            let exportManifest = try JSONDecoder().decode(KnowledgeExportManifest.self, from: Data(contentsOf: unpacked.appendingPathComponent("manifest.json")))
            precondition(exportManifest.profile == "compact" && exportManifest.omissions["source-video"] != nil)
            precondition(exportManifest.omissions["transcript.md"] != nil)
            for entry in exportManifest.files {
                let file = unpacked.appendingPathComponent(entry.path)
                let digest = try LocalMediaOrigin.digestFile(file)
                precondition(digest == entry.sha256)
            }
            precondition(FileManager.default.fileExists(atPath: unpacked.appendingPathComponent("knowledge-package.md").path))
            for frame in index.snapshots { precondition(FileManager.default.fileExists(atPath: unpacked.appendingPathComponent(frame.file).path)) }
            precondition(!FileManager.default.fileExists(atPath: unpacked.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path))
            for frame in index.snapshots { precondition(FileManager.default.fileExists(atPath: output.appendingPathComponent(frame.file).path)) }
        }
        // Exercise the complete export contract with legacy/local sidecars and PNG selection.
        let item = dest.appendingPathComponent("TikTok/Example", isDirectory: true)
        try FileManager.default.createDirectory(at: item, withIntermediateDirectories: true)
        let managed = item.appendingPathComponent("video.mp4")
        try FileManager.default.copyItem(at: src, to: managed)
        let fixture: [String: String] = [
            "transcript.md": "# Example transcript #Herme...\n\nAuthentic fixture text.",
            "hashtags.txt": "#Example\n#HermesDesktop\n#AI\n#AItools\n#Herme\n",
            "source-url.txt": "https://www.tiktok.com/@example/video/123\n",
            "media-status.txt": "VIDEO_SAVED\n",
            "source-id.txt": "extractor-456\n",
            "transcript-status.txt": "TRANSCRIPT_CREATED_FROM_SOURCE_CAPTIONS\nPrivate diagnostic: /private/fixture\n",
            "transcript-timestamped.srt": "1\n00:00:00,000 --> 00:00:02,000\nAuthentic fixture cue.\n",
            "captions (2).srt": "1\n00:00:00,000 --> 00:00:02,000\nAlternative caption.\n",
            "captions (3).srt": "1\n00:00:00,000 --> 00:00:02,000\nAuthentic fixture cue.\n",
            "description.txt": "Slide description from the source. #HermesDesktop #AI #AItools",
            "metadata.json": "{\"internal\":true}",
            "captions.srt": "1\n00:00:00,000 --> 00:00:02,000\nAuthentic fixture cue.\n",
            "audio.mp3": "Fixture: not media to export.",
            "unrelated.txt": "Do not export."
        ]
        for (name, content) in fixture {
            try Data(content.utf8).write(to: item.appendingPathComponent(name))
        }
        // A previous package must stay byte-for-byte intact when a new export is produced.
        let legacyFolder = item.appendingPathComponent("AI Knowledge Package", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyFolder, withIntermediateDirectories: false)
        let legacyArchive = legacyFolder.appendingPathComponent("AI-Knowledge-Package.zip")
        try VisualKnowledgeEngine.run("/usr/bin/zip", ["-j", "-q", legacyArchive.path, item.appendingPathComponent("transcript.md").path])
        let legacyBytes = try Data(contentsOf: legacyArchive)
        let pngOptions = VisualOptions(mode: .fixed, sensitivity: .balanced, interval: 2, format: .png,
                                       recognizeText: false, timestampTranscript: false, zip: true)
        let output = try await VisualKnowledgeEngine.extract(video: managed, destination: dest.path, options: pngOptions, whisperModel: nil) { _, _ in }
        precondition(output.standardizedFileURL.path != legacyFolder.standardizedFileURL.path)
        precondition(output.deletingLastPathComponent().lastPathComponent == LocalMediaOrigin.frameFolder)
        precondition(LocalMediaOrigin.inspect(managed).associatedFolder?.standardizedFileURL.resolvingSymlinksInPath() == item.standardizedFileURL.resolvingSymlinksInPath())
        let retainedLegacyBytes = try Data(contentsOf: legacyArchive)
        precondition(retainedLegacyBytes == legacyBytes)
        precondition(!FileManager.default.fileExists(atPath: output.appendingPathComponent("AI-Knowledge-Package.zip").path))
        let manifest = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: output.appendingPathComponent("snapshot-index.json")))
        precondition(manifest.snapshots.count == 3)
        let exported = root.appendingPathComponent("knowledge-only")
        try FileManager.default.createDirectory(at: exported, withIntermediateDirectories: false)
        try VisualKnowledgeEngine.run("/usr/bin/unzip", ["-q", output.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path, "-d", exported.path])
        let expectedTop = Set(["transcript.md", "transcript-timestamped.md", "transcript-timestamped.srt", "captions.srt", "captions (2).srt", "description.md", "description.txt", "hashtags.txt", "source-url.txt", "source-id.txt", "media-status.txt", "transcript-status.txt", "snapshot-index.json", "manifest.json", "knowledge-package.md", "Snapshots"])
        let top = try FileManager.default.contentsOfDirectory(atPath: exported.path)
        precondition(Set(top) == expectedTop)
        let qualityManifest = try JSONDecoder().decode(KnowledgeExportManifest.self, from: Data(contentsOf: exported.appendingPathComponent("manifest.json")))
        precondition(qualityManifest.captionAliases?["captions (3).srt"] == "captions.srt")
        precondition(qualityManifest.omissions["captions (3).srt"] != nil)
        precondition(qualityManifest.platformPostID == "123" && qualityManifest.platform == "tiktok")
        precondition(qualityManifest.sourceID == "extractor-456" && qualityManifest.extractorMediaID == "extractor-456")
        precondition(qualityManifest.cueQuality?.count == 3)
        let originalAlias = try Data(contentsOf: item.appendingPathComponent("captions (3).srt"))
        precondition(originalAlias == Data(fixture["captions (3).srt"]!.utf8))
        for name in ["transcript.md", "source-url.txt", "transcript-timestamped.srt", "captions.srt", "captions (2).srt", "source-id.txt", "description.txt"] {
            let bytes = try Data(contentsOf: exported.appendingPathComponent(name))
            precondition(bytes == Data(fixture[name]!.utf8))
        }
        let cleanTagBytes = Data("#Example\n#HermesDesktop\n#AI\n#AItools\n".utf8)
        let exportedTags = try Data(contentsOf: exported.appendingPathComponent("hashtags.txt"))
        let localTags = try Data(contentsOf: output.appendingPathComponent("hashtags.txt"))
        let originalTags = try Data(contentsOf: item.appendingPathComponent("hashtags.txt"))
        precondition(exportedTags == cleanTagBytes && localTags == cleanTagBytes)
        precondition(originalTags == Data(fixture["hashtags.txt"]!.utf8))
        let markdown = try String(contentsOf: exported.appendingPathComponent("transcript-timestamped.md"), encoding: .utf8)
        precondition(markdown.contains("00:00:00,000 --> 00:00:02,000") && markdown.contains("Authentic fixture cue."))
        let description = try String(contentsOf: exported.appendingPathComponent("description.md"), encoding: .utf8)
        precondition(description.contains(fixture["description.txt"]!))
        let guide = try String(contentsOf: exported.appendingPathComponent("knowledge-package.md"), encoding: .utf8)
        let expectedImages = manifest.snapshots.enumerated().map { VisualPolicy.filename(index: $0.offset + 1, time: $0.element.seconds, format: .jpeg) }
        let images = try FileManager.default.contentsOfDirectory(atPath: exported.appendingPathComponent("Snapshots").path)
        precondition(Set(images) == Set(expectedImages))
        for (i, frame) in manifest.snapshots.enumerated() {
            let local = output.appendingPathComponent(frame.file)
            precondition(local.pathExtension == "png" && FileManager.default.fileExists(atPath: local.path))
            let jpeg = try Data(contentsOf: exported.appendingPathComponent("Snapshots").appendingPathComponent(expectedImages[i]))
            precondition(Array(jpeg.prefix(2)) == [0xff, 0xd8])
            precondition(guide.contains("Snapshots/" + expectedImages[i]))
        }
        for name in ["metadata.json", "captions.srt", "description.txt", "snapshot-index.json"] {
            precondition(FileManager.default.fileExists(atPath: output.appendingPathComponent(name).path))
        }
        let exportedIndex = try JSONDecoder().decode(KnowledgeSnapshotIndex.self, from: Data(contentsOf: exported.appendingPathComponent("snapshot-index.json")))
        precondition(exportedIndex.snapshots.map(\.file) == expectedImages.map { "Snapshots/" + $0 })
        let status = try String(contentsOf: exported.appendingPathComponent("transcript-status.txt"), encoding: .utf8)
        precondition(status.contains("TRANSCRIPT_CREATED_FROM_SOURCE_CAPTIONS") && !status.contains("/private/"))
        precondition(!FileManager.default.fileExists(atPath: exported.appendingPathComponent("metadata.json").path))
        precondition(VisualKnowledgeEngine.sanitizedKnowledgeURL("https://www.youtube.com/watch?v=abc123&token=secret#fragment") == "https://www.youtube.com/watch?v=abc123")
        precondition(VisualKnowledgeEngine.sanitizedKnowledgeURL("https://user:pass@example.com/video?sig=secret") == "https://example.com/video")
        let fullOptions = VisualOptions(mode: .fixed, sensitivity: .balanced, interval: 2, format: .jpeg, recognizeText: true, timestampTranscript: false, zip: true, includeMedia: true)
        let full = try await VisualKnowledgeEngine.extract(video: managed, destination: dest.path, options: fullOptions, whisperModel: nil) { _, _ in }
        let fullExport = root.appendingPathComponent("full-export")
        try FileManager.default.createDirectory(at: fullExport, withIntermediateDirectories: false)
        try VisualKnowledgeEngine.run("/usr/bin/unzip", ["-q", full.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path, "-d", fullExport.path])
        let fullManifest = try JSONDecoder().decode(KnowledgeExportManifest.self, from: Data(contentsOf: fullExport.appendingPathComponent("manifest.json")))
        precondition(fullManifest.profile == "complete" && fullManifest.files.contains(where: { $0.path == "source-video.mp4" }) && fullManifest.files.contains(where: { $0.path == "source-audio.mp3" }))
        let fullVideo = try Data(contentsOf: fullExport.appendingPathComponent("source-video.mp4"))
        precondition(fullVideo == original)
        let fullAudio = try Data(contentsOf: fullExport.appendingPathComponent("source-audio.mp3"))
        precondition(fullAudio == Data(fixture["audio.mp3"]!.utf8))
        let ocr = try JSONDecoder().decode([KnowledgeOCRRecord].self, from: Data(contentsOf: fullExport.appendingPathComponent("snapshot-ocr.json")))
        precondition(!ocr.isEmpty && ocr.allSatisfy { $0.file.hasPrefix("Snapshots/") })
        // Manual and automatic extraction share the same reuse policy for legacy plain transcripts.
        let autoItem = dest.appendingPathComponent("AutomaticReuse")
        try FileManager.default.createDirectory(at: autoItem, withIntermediateDirectories: false)
        let autoVideo = autoItem.appendingPathComponent("video.mp4")
        try FileManager.default.copyItem(at: src, to: autoVideo)
        try Data("Existing plain transcript".utf8).write(to: autoItem.appendingPathComponent("transcript.md"))
        let autoOptions = VisualOptions(mode: .fixed, sensitivity: .balanced, interval: 2, format: .jpeg,
            recognizeText: false, timestampTranscript: true, zip: true)
        let auto = try await VisualKnowledgeEngine.extract(video: autoVideo, destination: dest.path,
            options: autoOptions, whisperModel: nil, generateMissingTranscript: false, automatic: true, copySourceVideo: true) { _, _ in }
        precondition(auto.deletingLastPathComponent().resolvingSymlinksInPath() == autoItem.resolvingSymlinksInPath())
        let autoManifest = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: auto.appendingPathComponent("snapshot-index.json")))
        precondition(autoManifest.transcriptStatus.contains("no repeat transcription"))
        precondition(FileManager.default.fileExists(atPath: auto.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path))
        let autoBytes = try Data(contentsOf: auto.appendingPathComponent("transcript.md"))
        precondition(autoBytes == Data("Existing plain transcript".utf8))
        precondition(FileManager.default.fileExists(atPath: autoVideo.path))
        precondition(!FileManager.default.fileExists(atPath: auto.appendingPathComponent("Source Video").path))
        // A valid new pair is reused with no model installed; the exact stored cues enter the ZIP as Markdown.
        let pairedItem = dest.appendingPathComponent("YouTube/PairedReuse")
        try FileManager.default.createDirectory(at: pairedItem, withIntermediateDirectories: true)
        try Data("https://www.youtube.com/watch?v=example\n".utf8).write(to: pairedItem.appendingPathComponent("source-url.txt"))
        try Data("VIDEO_SAVED\n".utf8).write(to: pairedItem.appendingPathComponent("media-status.txt"))
        let pairedVideo = pairedItem.appendingPathComponent("video.mp4")
        try FileManager.default.copyItem(at: src, to: pairedVideo)
        let pairCues = "1\n00:00:00,000 --> 00:00:02,000\nFixture speech.\n"
        let pair = try SpeechTranscript(text: "Fixture speech.", cues: pairCues)
        try pair.save(markdown: "# Transcript\n\nFixture speech.", to: pairedItem.appendingPathComponent("transcript.md"))
        let paired = try await VisualKnowledgeEngine.extract(video: pairedVideo, destination: dest.path,
            options: autoOptions, whisperModel: nil) { _, _ in }
        let pairedManifest = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: paired.appendingPathComponent("snapshot-index.json")))
        precondition(pairedManifest.transcriptStatus.contains("Existing timestamped cues reused (no repeat transcription)"))
        let pairedCues = try String(contentsOf: paired.appendingPathComponent("transcript-timestamped.srt"), encoding: .utf8)
        precondition(pairedCues == pairCues)
        let pairedExport = root.appendingPathComponent("paired-export")
        try FileManager.default.createDirectory(at: pairedExport, withIntermediateDirectories: false)
        try VisualKnowledgeEngine.run("/usr/bin/unzip", ["-q", paired.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path, "-d", pairedExport.path])
        let pairedMarkdown = try String(contentsOf: pairedExport.appendingPathComponent("transcript-timestamped.md"), encoding: .utf8)
        precondition(pairedMarkdown.contains("Fixture speech.") && pairedMarkdown.contains("00:00:00,000 --> 00:00:02,000"))
        let missingItem = dest.appendingPathComponent("NoAutomaticRetry")
        try FileManager.default.createDirectory(at: missingItem, withIntermediateDirectories: false)
        let missingVideo = missingItem.appendingPathComponent("video.mp4")
        try FileManager.default.copyItem(at: src, to: missingVideo)
        let noRetry = try await VisualKnowledgeEngine.extract(video: missingVideo, destination: dest.path,
            options: autoOptions, whisperModel: "/must-not-run", generateMissingTranscript: false, automatic: true) { _, _ in }
        let noRetryManifest = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: noRetry.appendingPathComponent("snapshot-index.json")))
        precondition(noRetryManifest.transcriptStatus.contains("No automatic retry after acquisition"))
        precondition(!FileManager.default.fileExists(atPath: noRetry.appendingPathComponent("transcript.md").path))
        // External Documents media: unknown by default even beside unrelated sidecars.
        let docs = root.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: false)
        let external = docs.appendingPathComponent("video.mp4")
        try FileManager.default.copyItem(at: src, to: external)
        try Data("unrelated transcript".utf8).write(to: docs.appendingPathComponent("transcript.md"))
        try Data("https://www.instagram.com/reel/example/".utf8).write(to: docs.appendingPathComponent("source-url.txt"))
        precondition(LocalMediaOrigin.inspect(external).associatedFolder == nil)
        precondition(LocalMediaOrigin.inspect(external).attribution.display == "Local / Unknown")
        precondition(!LocalSourceAttribution(label: "Instagram", reference: "https://youtube.com/watch?v=example").valid)
        precondition(!LocalSourceAttribution(label: "", reference: "file:///private").valid)
        let attributed = LocalSourceAttribution(label: "", reference: "https://www.instagram.com/reel/example/")
        let manual = try await VisualKnowledgeEngine.extract(video: external, destination: dest.path,
            options: options(.fixed), whisperModel: nil, supplied: attributed) { _, _ in }
        precondition(manual.deletingLastPathComponent().lastPathComponent == LocalMediaOrigin.frameFolder)
        precondition(!FileManager.default.fileExists(atPath: manual.appendingPathComponent("transcript.md").path))
        let attributedURL = try String(contentsOf: manual.appendingPathComponent("source-url.txt"), encoding: .utf8)
        precondition(attributedURL.trimmingCharacters(in: .whitespacesAndNewlines) == attributed.reference)
        // Explicit local copy preserves bytes, keeps the ZIP knowledge-only, and creates a new result.
        let copied = try await VisualKnowledgeEngine.extract(video: external, destination: dest.path,
            options: options(.fixed), whisperModel: nil, supplied: attributed, copySourceVideo: true) { _, _ in }
        precondition(copied != manual)
        let originalCopy = copied.appendingPathComponent("Source Video").appendingPathComponent(external.lastPathComponent)
        let originalCopyBytes = try Data(contentsOf: originalCopy)
        let externalBytes = try Data(contentsOf: external)
        precondition(originalCopyBytes == original && externalBytes == original)
        let copyManifest = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: copied.appendingPathComponent("snapshot-index.json")))
        precondition(copyManifest.note.contains("Original video copied locally"))
        precondition(!FileManager.default.fileExists(atPath: manual.appendingPathComponent("Source Video").path))
        let copiedExport = root.appendingPathComponent("copy-export")
        try FileManager.default.createDirectory(at: copiedExport, withIntermediateDirectories: false)
        try VisualKnowledgeEngine.run("/usr/bin/unzip", ["-q", copied.appendingPathComponent("AI-Knowledge-Feed-Package.zip").path, "-d", copiedExport.path])
        precondition(!FileManager.default.fileExists(atPath: copiedExport.appendingPathComponent("Source Video").path))
        precondition(!FileManager.default.fileExists(atPath: copiedExport.appendingPathComponent(external.lastPathComponent).path))
        let secondLibrary = root.appendingPathComponent("second").appendingPathComponent(LibraryDestination.name)
        let cross = try await VisualKnowledgeEngine.extract(video: pairedVideo, destination: secondLibrary.path,
            options: autoOptions, whisperModel: nil) { _, _ in }
        precondition(cross.path.contains(LocalMediaOrigin.frameFolder))
        let crossCues = try String(contentsOf: cross.appendingPathComponent("transcript-timestamped.srt"), encoding: .utf8)
        precondition(crossCues == pairCues)
        // Exact byte identity, not the name or location, establishes reuse of separate local transcript exports.
        let localRoot = dest.appendingPathComponent(LocalMediaOrigin.transcriptFolder)
        try CreatorLibraryStorage.directory(localRoot)
        let localJob = try LibraryDestination.createNumberedDirectory(in: localRoot, base: "video")
        try pair.save(markdown: "# Transcript\n\nFixture speech.", to: localJob.appendingPathComponent("transcript.md"))
        let digest = try LocalMediaOrigin.digestFile(external)
        try LocalMediaOrigin.writeReceipt(in: localJob, digest: digest, attribution: attributed)
        let reused = try await VisualKnowledgeEngine.extract(video: external, destination: dest.path,
            options: autoOptions, whisperModel: nil) { _, _ in }
        let reusedManifest = try JSONDecoder().decode(VisualManifest.self, from: Data(contentsOf: reused.appendingPathComponent("snapshot-index.json")))
        precondition(reusedManifest.transcriptStatus.contains("no repeat transcription"))
        let unrelated = docs.appendingPathComponent("another.mp4")
        try Data("different bytes".utf8).write(to: unrelated)
        let noMatch = try LocalMediaOrigin.matchingTranscript(for: unrelated, in: dest)
        precondition(noMatch == nil)
        let distinct = try LibraryDestination.createNumberedDirectory(in: localRoot, base: "video")
        precondition(distinct.lastPathComponent == "video (2)")
        let managedAfter = try Data(contentsOf: managed)
        precondition(managedAfter == original)
        for (name, content) in fixture {
            let retained = try Data(contentsOf: item.appendingPathComponent(name))
            precondition(retained == Data(content.utf8))
        }
        let after = try Data(contentsOf: src)
        precondition(original == after)
        print("Visual Knowledge tests passed (smart/fixed/hybrid, real synthetic video, chronological images, compact/full evidence ZIP allowlist and hashes, PNG-to-JPEG index, raw/Markdown cues and descriptions, sanitized status, OCR, input preservation, fresh coverage defaults and saved preferences, verified opt-in copies outside knowledge ZIP, automatic copy suppression, bounds).")
    }
}
