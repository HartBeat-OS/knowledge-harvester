import SwiftUI
import AppKit

// Measure the non-scrolling footer separately so height fitting reserves all
// of its actual layout, even if the main scroll contents overflow the screen.
struct MainWindowFooterHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// Only the main scroll content owns this probe. Its background receives the
// natural content size; the outer scroll view/window retain flexible sizing.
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
    let footerHeight: CGFloat
    let reduceMotion: Bool

    func makeNSView(context: Context) -> MainWindowFitMeasurement {
        MainWindowFitMeasurement(frame: .zero)
    }

    func updateNSView(_ view: MainWindowFitMeasurement, context: Context) {
        view.configure(enabled: enabled, suspended: suspended, layout: layout,
                       footerHeight: footerHeight, reduceMotion: reduceMotion)
    }

    static func dismantleNSView(_ view: MainWindowFitMeasurement, coordinator: ()) {
        view.cancelFit()
    }
}

@MainActor
final class MainWindowFitMeasurement: NSView {
    private var intent = MainWindowFitIntent<MainWindowFitLayout>()
    private var reduceMotion = false
    private var footerHeight: CGFloat = 0

    func configure(enabled: Bool, suspended: Bool, layout: MainWindowFitLayout,
                   footerHeight: CGFloat, reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        let footerChanged = self.footerHeight != footerHeight
        self.footerHeight = footerHeight
        let shouldSchedule = intent.update(enabled: enabled, suspended: suspended, layout: layout)
        if !intent.ready { cancelScheduledFit() }
        if shouldSchedule || (intent.ready && footerChanged) { scheduleFit() }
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
        perform(#selector(applyFit), with: nil, afterDelay: 0.15)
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
              window.isVisible, window.attachedSheet == nil, bounds.size.height > 0,
              footerHeight.isFinite, footerHeight > 0 else { return }
        // Never fight user resizing, minimization, or native full-screen controls.
        guard !window.inLiveResize, !window.isMiniaturized,
              !window.styleMask.contains(.fullScreen) else { cancelFit(); return }
        cancelFit() // consume the request before changing the frame
        let current = window.frame
        let chrome = max(0, current.size.height - window.contentRect(forFrameRect: current).size.height)
        let minimumHeight = max(window.minSize.height,
                                max(window.contentMinSize.height, MainWindowFitPolicy.minimumContentHeight) + chrome)
        guard let target = MainWindowFitPolicy.targetFrame(current: current, visible: screen.visibleFrame,
                                                           contentHeight: bounds.size.height, footerHeight: footerHeight,
                                                           chromeHeight: chrome,
                                                           minimumFrameHeight: minimumHeight) else { return }
        window.setFrame(target, display: true, animate: !reduceMotion)
    }
}
