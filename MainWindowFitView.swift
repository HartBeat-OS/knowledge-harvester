import SwiftUI
import AppKit

// Report the natural body, actual scroll viewport and fixed footer together
// in one layout snapshot. The AppKit probe uses these measurements only to
// adjust the native main window, not to constrain the SwiftUI layout.
struct MainWindowFitGeometryKey: PreferenceKey {
    static let defaultValue = MainWindowFitGeometry()
    static func reduce(value: inout MainWindowFitGeometry, nextValue: () -> MainWindowFitGeometry) {
        value.merge(nextValue())
    }
}

// Only the main window owns this probe.
struct MainWindowFitLayout: Equatable {
    let action: KnowledgeAction
    let sections: [Bool]
    let visualMode: VisualMode
    let batchPlatform: CreatorPlatform
    let batchOutput: CreatorOutput
    let hasBatchPreview: Bool
    let selectedVideos: Int
}

@MainActor
struct MainWindowFitProbe: NSViewRepresentable {
    let enabled: Bool
    let suspended: Bool
    let layout: MainWindowFitLayout
    let geometry: MainWindowFitGeometry
    let reduceMotion: Bool

    func makeNSView(context: Context) -> MainWindowFitMeasurement {
        MainWindowFitMeasurement(frame: .zero)
    }

    func updateNSView(_ view: MainWindowFitMeasurement, context: Context) {
        view.configure(enabled: enabled, suspended: suspended, layout: layout,
                       geometry: geometry, reduceMotion: reduceMotion)
    }

    static func dismantleNSView(_ view: MainWindowFitMeasurement, coordinator: ()) {
        view.cancelFit()
    }
}

@MainActor
final class MainWindowFitMeasurement: NSView {
    private var intent = MainWindowFitIntent<MainWindowFitLayout>()
    private var reduceMotion = false
    private var geometry = MainWindowFitGeometry()

    func configure(enabled: Bool, suspended: Bool, layout: MainWindowFitLayout,
                   geometry: MainWindowFitGeometry, reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        let geometryChanged = self.geometry != geometry
        self.geometry = geometry
        let shouldSchedule = intent.update(enabled: enabled, suspended: suspended, layout: layout)
        if !intent.ready { cancelScheduledFit() }
        if shouldSchedule || (intent.ready && geometryChanged) { scheduleFit() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        cancelScheduledFit()
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowReady(_:)),
                                               name: NSWindow.didEndSheetNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(windowReady(_:)),
                                               name: NSWindow.didBecomeKeyNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(manualResizeStarted(_:)),
                                               name: NSWindow.willStartLiveResizeNotification, object: window)
        if intent.ready { scheduleFit() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size.width != newSize.width || frame.size.height != newSize.height
        super.setFrameSize(newSize)
        if changed && intent.ready { scheduleFit() }
    }

    // The transparent measurement view cannot intercept the controls.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func scheduleFit() {
        guard intent.ready, window != nil else { return }
        cancelScheduledFit()
        // Coalesce SwiftUI layout, mode selection and panel toggles. A run-loop
        // delay also lets the settings sheet finish dismissing.
        perform(#selector(applyFit), with: nil, afterDelay: intent.verifying ? 0.40 : 0.15)
    }

    private func cancelScheduledFit() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(applyFit), object: nil)
    }

    func cancelFit() {
        intent.cancel()
        cancelScheduledFit()
    }

    @objc private func windowReady(_ notification: Notification) {
        if intent.ready { scheduleFit() }
    }

    @objc private func manualResizeStarted(_ notification: Notification) {
        cancelFit()
    }

    @objc private func applyFit() {
        guard intent.ready, let window, let screen = window.screen,
              window.isVisible, window.attachedSheet == nil, geometry.isValid else { return }
        // Never fight user resizing, minimization, or native full-screen controls.
        guard !window.inLiveResize, !window.isMiniaturized,
              !window.styleMask.contains(.fullScreen) else { cancelFit(); return }
        let checking = intent.verifying
        let current = window.frame
        // A single settled verification can grow an under-fit window, but
        // never fight scrolling at the display cap, shrink it, or loop.
        if checking && geometry.bodyHeight <= geometry.viewportHeight {
            cancelFit()
            return
        }
        let chrome = max(0, current.size.height - window.contentRect(forFrameRect: current).size.height)
        let minimumHeight = max(window.minSize.height,
                                max(window.contentMinSize.height, MainWindowFitPolicy.minimumContentHeight) + chrome)
        guard let target = MainWindowFitPolicy.targetFrame(current: current, visible: screen.visibleFrame,
                                                           geometry: geometry, chromeHeight: chrome,
                                                           minimumFrameHeight: minimumHeight) else {
            cancelFit()
            return
        }
        if checking && target.size.height <= current.size.height {
            cancelFit()
            return
        }
        if checking { cancelFit() }
        else { intent.verifyAfterFit(); cancelScheduledFit() }
        window.setFrame(target, display: true, animate: !reduceMotion)
        if intent.ready { scheduleFit() }
    }
}
