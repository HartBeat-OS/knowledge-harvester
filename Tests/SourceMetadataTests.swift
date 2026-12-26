import Foundation

@main
enum SourceMetadataTests {
    static func main() throws {
        let raw = "First line\n#Tech #AI #AI #日本語 #café\nC# https://example.com/#anchor"
        let metadata = SourceMetadata.extract(from: [
            "title": "Example #ai #Research",
            "description": raw,
            "hashtags": ["#TECH", "NewTag", "not a hashtag", "Café"],
            "tags": ["plain keyword", "#RealTag"]
        ])
        precondition(metadata.description == raw)
        precondition(metadata.hashtags == ["#Tech", "#AI", "#日本語", "#café", "#Research", "#NewTag", "#RealTag"])
        let feedDescription = "AI agents #HermesDesktop #AIagents #FreeAI #AItools #fyp #viral"
        let feedTags = ["#HermesDesktop", "#AIagents", "#FreeAI", "#AItools", "#fyp", "#viral"]
        let clippedTitle = "AI agents #Herme..."
        let feed = SourceMetadata.extract(from: ["description": feedDescription, "title": clippedTitle])
        precondition(feed.description == feedDescription && feed.hashtags == feedTags)
        precondition(SourceMetadata.extract(from: ["title": "Preview #Par…  "]).hashtags.isEmpty)
        precondition(SourceMetadata.extract(from: ["description": "Preview #Par..."]).hashtags.isEmpty)
        precondition(SourceMetadata.extract(from: ["description": "#AI #AItools", "title": "Example #AI..."]).hashtags == ["#AI", "#AItools"])
        precondition(SourceMetadata.extract(from: ["title": "#AI #AItools"]).hashtags == ["#AI", "#AItools"])
        precondition(SourceMetadata.extract(from: ["title": "Clip #Herme...", "hashtags": ["Herme"]]).hashtags == ["#Herme"])
        precondition(SourceMetadata.extract(from: ["title": "Example #AI, #Tools."]).hashtags == ["#AI", "#Tools"])
        let oldTags = (feedTags + ["#Herme"]).joined(separator: "\n") + "\n"
        let cleanTags = feedTags.joined(separator: "\n") + "\n"
        precondition(SourceMetadata.cleanLegacyHashtagText(oldTags, description: feedDescription, title: clippedTitle) == cleanTags)
        precondition(SourceMetadata.cleanLegacyHashtagText(oldTags, description: feedDescription, title: "No clipping marker #Herme") == oldTags)
        precondition(SourceMetadata.cleanLegacyHashtagText(oldTags, description: nil, title: clippedTitle) == oldTags)
        precondition(SourceMetadata.cleanLegacyHashtagText(oldTags, description: feedDescription + " #Herme", title: clippedTitle) == oldTags)
        precondition(SourceMetadata.cleanLegacyHashtagText("#AI\n#AItools\n", description: "#AI #AItools", title: "#AI…") == "#AI\n#AItools\n")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let description = folder.appendingPathComponent("description.txt")
        let hashtags = folder.appendingPathComponent("hashtags.txt")
        try SourceMetadata.extract(from: ["description": "  ", "tags": ["keyword"]]).writeSidecars(to: folder)
        precondition(!FileManager.default.fileExists(atPath: description.path))
        precondition(!FileManager.default.fileExists(atPath: hashtags.path))
        try metadata.writeSidecars(to: folder)
        let savedDescription = try String(contentsOf: description, encoding: .utf8)
        let savedHashtags = try String(contentsOf: hashtags, encoding: .utf8)
        precondition(savedDescription == raw)
        precondition(savedHashtags == metadata.hashtags.joined(separator: "\n") + "\n")
        try "User edit".write(to: description, atomically: true, encoding: .utf8)
        try metadata.writeSidecars(to: folder)
        let preserved = try String(contentsOf: description, encoding: .utf8)
        precondition(preserved == "User edit")
        let json = folder.appendingPathComponent("source.info.json")
        try JSONSerialization.data(withJSONObject: ["description": "One #Two", "title": "Example"]).write(to: json)
        precondition(SourceMetadata.readExtractorFile(json)?.hashtags == ["#Two"])
        precondition(SourceMetadata.readExtractorFile(folder.appendingPathComponent("missing.json")) == nil)
        print("Source metadata tests passed (verbatim description, explicit hashtags, Unicode, duplicates, clipped previews, conservative legacy cleanup, absent metadata, existing sidecars).")
    }
}
