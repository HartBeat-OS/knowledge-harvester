import Foundation
import CoreGraphics

@main
struct MainWindowFitPolicyTests {
    static func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
    }

    static func top(_ rect: CGRect) -> CGFloat { rect.origin.y + rect.size.height }

    static func main() {
        let suite = "com.hartbeatos.window-fit-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(MainWindowFitPolicy.enabled(in: defaults))
        defaults.set(false, forKey: MainWindowFitPolicy.preferenceKey)
        precondition(!MainWindowFitPolicy.enabled(in: defaults))
        defaults.set(true, forKey: MainWindowFitPolicy.preferenceKey)
        precondition(MainWindowFitPolicy.enabled(in: defaults))

        let screen = rect(-1200, 40, 1200, 800)
        let current = rect(-1100, 200, 620, 500)
        func fit(_ natural: CGFloat) -> CGRect? {
            MainWindowFitPolicy.targetFrame(current: current, visible: screen, contentHeight: natural,
                                            chromeHeight: 28, minimumFrameHeight: 348)
        }
        let grow = fit(590)!
        precondition(grow.size.width == current.size.width && grow.origin.x == current.origin.x)
        precondition(grow.size.height == 618 && top(grow) == top(current))
        let shrink = fit(100)!
        precondition(shrink.size.height == 348 && top(shrink) == top(current))
        let capped = fit(2400)!
        precondition(capped.size.height == screen.size.height && capped.origin.y == screen.origin.y && top(capped) == top(screen))
        precondition(capped.size.width == current.size.width && capped.origin.x == current.origin.x)
        precondition(fit(472) == nil)
        precondition(fit(0) == nil && fit(.infinity) == nil)
        precondition(MainWindowFitPolicy.targetFrame(current: current, visible: rect(0, 0, 1000, 300),
                                                     contentHeight: 500, chromeHeight: 28, minimumFrameHeight: 348) == nil)

        var intent = MainWindowFitIntent<String>()
        precondition(intent.update(enabled: true, suspended: false, layout: "initial"))
        precondition(intent.ready)
        intent.cancel()
        precondition(!intent.update(enabled: true, suspended: false, layout: "initial") && !intent.ready)
        precondition(intent.update(enabled: true, suspended: false, layout: "expanded"))
        intent.cancel() // manual drag wins
        precondition(!intent.update(enabled: true, suspended: false, layout: "expanded") && !intent.ready)
        precondition(intent.update(enabled: true, suspended: false, layout: "collapsed"))
        precondition(!intent.update(enabled: false, suspended: false, layout: "collapsed") && !intent.ready)
        precondition(!intent.update(enabled: false, suspended: false, layout: "modeChanged"))
        precondition(!intent.update(enabled: true, suspended: true, layout: "modeChanged") && !intent.ready)
        precondition(intent.update(enabled: true, suspended: false, layout: "modeChanged") && intent.ready)
        intent.cancel()
        precondition(!intent.update(enabled: true, suspended: true, layout: "recording") && !intent.ready)
        precondition(!intent.update(enabled: true, suspended: true, layout: "progress"))
        precondition(intent.update(enabled: true, suspended: false, layout: "finished") && intent.ready)
        intent.cancel()
        precondition(!intent.update(enabled: true, suspended: true, layout: "finished"))
        precondition(!intent.update(enabled: true, suspended: false, layout: "finished") && !intent.ready)
        print("Main window fit tests passed (default, persistence, grow/shrink, width/top preservation, screen bounds, manual cancellation, busy/sheet suspension and no repeated fits).")
    }
}
