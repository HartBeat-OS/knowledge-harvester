import Foundation

@main
struct AutomationPolicyTests {
    static func main() throws {
        let id = "12345678-1234-1234-1234-123456789abc"
        let prefix = ["harvest", "--job-id", id, "--output-parent", "/private/test", "--authorized-source"]
        func reject(_ args: [String], _ expected: AutomationFailure) {
            do {
                _ = try AutomationRequest.parse(args)
                fatalError("Expected rejection: \(expected.rawValue)")
            } catch {
                guard let actual = error as? AutomationFailure, actual.rawValue == expected.rawValue else {
                    fatalError("Unexpected policy error")
                }
            }
        }
        let links = [
            ("https://www.instagram.com/reel/abc123/?igsh=sample", "Instagram"),
            ("https://www.tiktok.com/@example.xyz/video/123456", "TikTok"),
            ("https://vm.tiktok.com/abc123/", "TikTok"),
            ("https://www.facebook.com/share/r/abc123/", "Facebook"),
            ("https://fb.watch/Abc-123/", "Facebook"),
            ("https://x.com/example/status/123456/video/1", "X"),
            ("https://www.youtube.com/watch?v=abc123&list=ignored", "YouTube"),
            ("https://youtu.be/abc123", "YouTube")
        ]
        for (url, platform) in links {
            precondition(AutomationRequest.platform(for: url) == platform)
            reject(prefix + ["--url", url, "--allow-network"], .networkDisabled)
        }
        for url in [
            "http://instagram.com/reel/abc", "file:///tmp/source.mp4",
            "https://instagram.com.evil.example/reel/abc", "https://evil.example/instagram.com/reel/abc",
            "https://user:pw@instagram.com/reel/abc", "https://instagram.com:8443/reel/abc",
            "https://instagram.com/reels/", "https://www.tiktok.com/@user", "https://x.com/example",
            "https://www.youtube.com/playlist?list=abc", "https://www.youtube.com/watch?v=abc&v=def",
            "https://instagram.com/reel/%2Fabc", "https://instagram.com/reel/abc#fragment",
            "https://localhost/reel/abc", "https://127.0.0.1/reel/abc"
        ] {
            reject(prefix + ["--url", url, "--allow-network"], .unsupportedURL)
        }
        let local = try AutomationRequest.parse(prefix + ["--source-file", "/private/fixture.mp4", "--profile", "complete"])
        precondition(local.source == .local("/private/fixture.mp4") && local.includeMedia && !local.transcribeLocal)
        let speech = try AutomationRequest.parse(prefix + ["--source-file", "/private/fixture.mp4", "--transcribe-local"])
        precondition(speech.transcribeLocal && !speech.includeMedia)
        reject(prefix + ["--url", links[0].0, "--allow-network", "--transcribe-local"], .invalidRequest)
        reject(prefix + ["--source-file", "/private/fixture.mp4", "--transcribe-local", "--transcribe-local"], .invalidRequest)
        reject(prefix + ["--url", links[0].0], .networkConsentRequired)
        reject(prefix.filter { $0 != "--authorized-source" } + ["--source-file", "/private/fixture.mp4"], .unauthorizedSource)
        reject(prefix + ["--source-file", "/private/fixture.mp4", "--allow-network"], .invalidRequest)
        reject(prefix + ["--source-file", "/private/fixture.mp4", "--url", links[0].0], .invalidRequest)
        reject(prefix + ["--source-file", "/private/fixture.mov"], .invalidRequest)
        reject(prefix + ["--source-file", "relative.mp4"], .invalidRequest)
        reject(prefix + ["--source-file", "/private/fixture.mp4", "--profile", "other"], .invalidRequest)
        reject(prefix + ["--source-file", "/private/fixture.mp4", "--job-id", id], .invalidRequest)
        reject(prefix + ["--source-file", "/private/fixture.mp4", "--cookies-from-browser", "chrome"], .invalidRequest)
        print("Automation request policy tests passed.")
    }
}
