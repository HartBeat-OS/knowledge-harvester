import Foundation

@main
struct MainWindowFitPolicyTests {
    static func main() {
        let suite = "com.hartbeatos.window-fit-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(MainWindowFitPolicy.enabled(in: defaults))
        defaults.set(false, forKey: MainWindowFitPolicy.preferenceKey)
        precondition(!MainWindowFitPolicy.enabled(in: defaults))
        defaults.set(true, forKey: MainWindowFitPolicy.preferenceKey)
        precondition(MainWindowFitPolicy.enabled(in: defaults))

        let screen = CGRect(x: -1200, y: 40, width: 1200, height: 800)
        let current = CGRect(x: -1100, y: 200, width: 620, height: 500)
        func fit(_ natural: CGFloat) -> CGRect? {
            MainWindowFitPolicy.targetFrame(current: current, visible: screen, contentHeight: natural,
                                            chromeHeight: 28, minimumFrameHeight: 348)
        }
        let grow = fit(590)!
        precondition(grow.width == current.width && grow.minX == current.minX)
        precondition(grow.height == 618 && grow.maxY == current.maxY)
        let shrink = fit(100)!
        precondition(shrink.height == 348 && shrink.maxY == current.maxY)
        let capped = fit(2400)!
        precondition(capped.height == screen.height && capped.minY == screen.minY && capped.maxY == screen.maxY)
        precondition(capped.width == current.width && capped.minX == current.minX)
        precondition(fit(472) == nil)
        precondition(fit(0) == nil && fit(.infinity) == nil)
        precondition(MainWindowFitPolicy.targetFrame(current: current, visible: CGRect(x: 0, y: 0, width: 1000, height: 300),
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
