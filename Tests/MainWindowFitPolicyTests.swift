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
        func fit(_ natural: CGFloat, viewport: CGFloat = 427, footer: CGFloat = 45,
                 chrome: CGFloat = 28) -> CGRect? {
            MainWindowFitPolicy.targetFrame(current: current, visible: screen,
                                            geometry: MainWindowFitGeometry(bodyHeight: natural, viewportHeight: viewport, footerHeight: footer),
                                            chromeHeight: chrome, minimumFrameHeight: 348)
        }
        let grow = fit(543)!
        precondition(grow.size.width == current.size.width && grow.origin.x == current.origin.x)
        precondition(grow.size.height == 618 && top(grow) == top(current))
        let shrink = fit(100)!
        precondition(shrink.size.height == 348 && top(shrink) == top(current))
        let capped = fit(2400)!
        precondition(capped.size.height == screen.size.height && capped.origin.y == screen.origin.y && top(capped) == top(screen))
        precondition(capped.size.width == current.size.width && capped.origin.x == current.origin.x)
        precondition(fit(425) == nil)
        let withFooter = fit(500)!
        precondition(withFooter.size.height == 500 + 45 + 28 + 2)
        precondition(capped.size.height - 45 - 28 == 727)
        let tallFooter = fit(500, footer: 62.5)!
        precondition(tallFooter.size.height == 593)
        // Regression: footer + nominal native chrome underestimates actual
        // overhead by 35 points. Fit the full compact body, including support.
        precondition(fit(390, viewport: 392, chrome: 28) == nil)
        let needsGrowth = fit(427, viewport: 392)!
        precondition(needsGrowth.size.height == 537)
        precondition(needsGrowth.size.height - (500 - 392) >= 427)
        // Once the window is fitted, subsequent measured layout is a no-op.
        let settled = MainWindowFitPolicy.targetFrame(current: needsGrowth, visible: screen,
            geometry: MainWindowFitGeometry(bodyHeight: 427, viewportHeight: 429, footerHeight: 45),
            chromeHeight: 28, minimumFrameHeight: 348)
        precondition(settled == nil)
        precondition(fit(500, footer: 0) == nil && fit(500, footer: .infinity) == nil)
        precondition(fit(500, viewport: 0) == nil && fit(500, viewport: 501) == nil)
        precondition(fit(0) == nil && fit(.infinity) == nil)
        precondition(MainWindowFitPolicy.targetFrame(current: current, visible: rect(0, 0, 1000, 300),
            geometry: MainWindowFitGeometry(bodyHeight: 500, viewportHeight: 427, footerHeight: 45),
            chromeHeight: 28, minimumFrameHeight: 348) == nil)
        var snapshot = MainWindowFitGeometry(bodyHeight: 427)
        snapshot.merge(MainWindowFitGeometry(viewportHeight: 392))
        snapshot.merge(MainWindowFitGeometry(footerHeight: 45))
        precondition(snapshot.isValid && snapshot == MainWindowFitGeometry(bodyHeight: 427, viewportHeight: 392, footerHeight: 45))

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
        precondition(intent.update(enabled: true, suspended: false, layout: "verify"))
        intent.verifyAfterFit()
        precondition(intent.ready && intent.verifying)
        intent.verifyAfterFit() // no second correction
        precondition(!intent.ready && !intent.verifying)
        precondition(intent.update(enabled: true, suspended: false, layout: "manual"))
        intent.verifyAfterFit()
        intent.cancel()
        precondition(!intent.ready && !intent.verifying)
        precondition(intent.update(enabled: true, suspended: false, layout: "busy"))
        intent.verifyAfterFit()
        precondition(!intent.update(enabled: true, suspended: true, layout: "busy"))
        precondition(!intent.update(enabled: true, suspended: false, layout: "busy") && !intent.ready)
        precondition(intent.update(enabled: true, suspended: false, layout: "headerExpanded"))
        intent.cancel()
        precondition(intent.update(enabled: true, suspended: false, layout: "headerCollapsed"))
        intent.cancel()
        precondition(!intent.update(enabled: true, suspended: false, layout: "headerCollapsed"))
        precondition(!intent.update(enabled: false, suspended: false, layout: "headerExpanded"))
        print("Main window fit tests passed (default, persistence, grow/shrink, full body/viewport/footer reservation, actual overhead, bounded verification, width/top preservation, screen bounds, manual cancellation, busy/sheet suspension and no repeated fits).")
    }
}
