import Foundation
import CoreGraphics

// Measurements from the actual SwiftUI layout, not the clipping-prone
// size of the embedded AppKit measurement view.
struct MainWindowFitGeometry: Equatable {
    var bodyHeight: CGFloat = 0
    var viewportHeight: CGFloat = 0
    var footerHeight: CGFloat = 0

    var isValid: Bool {
        bodyHeight.isFinite && bodyHeight > 0 &&
        viewportHeight.isFinite && viewportHeight > 0 &&
        footerHeight.isFinite && footerHeight > 0
    }

    mutating func merge(_ other: Self) {
        bodyHeight = max(bodyHeight, other.bodyHeight)
        viewportHeight = max(viewportHeight, other.viewportHeight)
        footerHeight = max(footerHeight, other.footerHeight)
    }
}

enum MainWindowFitPolicy {
    static let preferenceKey = "hartbeatAutomaticallyResizeWindowToFitContent"
    static let minimumContentHeight: CGFloat = 320
    static let fittingClearance: CGFloat = 2

    static func enabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: preferenceKey) as? Bool ?? true
    }

    // Height only. Preserve the current top edge whenever possible, with a
    // minimal upward/downward correction if the target would leave the display.
    static func targetFrame(current: CGRect, visible: CGRect, geometry: MainWindowFitGeometry,
                            chromeHeight: CGFloat, minimumFrameHeight: CGFloat) -> CGRect? {
        guard geometry.isValid, current.size.height.isFinite,
              geometry.viewportHeight <= current.size.height,
              chromeHeight.isFinite, chromeHeight >= 0, minimumFrameHeight.isFinite,
              minimumFrameHeight > 0, visible.size.height >= minimumFrameHeight else { return nil }
        // The window-minus-viewport measurement includes the actual title bar,
        // safe area, footer and any layout insets. Keep the explicit footer and
        // native chrome as a lower bound, especially on initial layout.
        let measuredOverhead = current.size.height - geometry.viewportHeight
        let reserved = max(measuredOverhead, geometry.footerHeight + chromeHeight)
        let naturalHeight = (geometry.bodyHeight + reserved + fittingClearance).rounded(.up)
        // Use C-imported rectangle fields and initializers, matching the existing
        // WhisperWindowLayout policy for standalone Command Line Tools SDKs.
        let height = min(visible.size.height, max(minimumFrameHeight, naturalHeight))
        let currentTop = current.origin.y + current.size.height
        let visibleTop = visible.origin.y + visible.size.height
        let top = min(visibleTop, max(visible.origin.y + height, currentTop))
        guard abs(height - current.size.height) >= 1 || abs(top - currentTop) >= 1 else { return nil }
        return CGRect(origin: CGPoint(x: current.origin.x, y: top - height),
                      size: CGSize(width: current.size.width, height: height))
    }
}

// A change of layout or explicitly enabling the preference requests one fit.
// Measurement/progress updates do not request fits. A user resize cancels
// pending work; switching mode or expanding/collapsing again can request it.
struct MainWindowFitIntent<Layout: Equatable> {
    private var lastLayout: Layout?
    private var enabled = false
    private var suspended = false
    private var pending = false
    private(set) var verifying = false

    var ready: Bool { enabled && !suspended && pending }

    mutating func update(enabled: Bool, suspended: Bool, layout: Layout) -> Bool {
        let changed = lastLayout != layout
        let enabling = enabled && !self.enabled
        let resuming = self.suspended && !suspended
        lastLayout = layout
        self.enabled = enabled
        self.suspended = suspended

        if !enabled {
            cancel()
            return false
        }
        if changed || enabling {
            pending = true
            verifying = false
        }
        // A verification request must never resume after unrelated processing.
        if suspended && verifying { cancel() }
        return ready && (changed || enabling || resuming)
    }

    // At most one follow-up check for the same layout, only after a primary fit.
    mutating func verifyAfterFit() {
        if ready && !verifying { verifying = true }
        else { cancel() }
    }

    mutating func cancel() {
        pending = false
        verifying = false
    }
}
