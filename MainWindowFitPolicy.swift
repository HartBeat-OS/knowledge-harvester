import Foundation
import CoreGraphics

enum MainWindowFitPolicy {
    static let preferenceKey = "hartbeatAutomaticallyResizeWindowToFitContent"
    static let minimumContentHeight: CGFloat = 320

    static func enabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: preferenceKey) as? Bool ?? true
    }

    // Height only. Preserve the current top edge whenever possible, with a
    // minimal upward/downward correction if the target would leave the display.
    static func targetFrame(current: CGRect, visible: CGRect, contentHeight: CGFloat,
                            footerHeight: CGFloat, chromeHeight: CGFloat,
                            minimumFrameHeight: CGFloat) -> CGRect? {
        guard contentHeight.isFinite, contentHeight > 0, footerHeight.isFinite, footerHeight > 0,
              chromeHeight.isFinite,
              chromeHeight >= 0, minimumFrameHeight.isFinite,
              minimumFrameHeight > 0, visible.size.height >= minimumFrameHeight else { return nil }
        // Use C-imported rectangle fields and initializers, matching the existing
        // WhisperWindowLayout policy for standalone Command Line Tools SDKs.
        let height = min(visible.size.height, max(minimumFrameHeight, (contentHeight + footerHeight + chromeHeight).rounded(.up)))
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

    var ready: Bool { enabled && !suspended && pending }

    mutating func update(enabled: Bool, suspended: Bool, layout: Layout) -> Bool {
        let changed = lastLayout != layout
        let enabling = enabled && !self.enabled
        let resuming = self.suspended && !suspended
        lastLayout = layout
        self.enabled = enabled
        self.suspended = suspended

        if !enabled {
            pending = false
            return false
        }
        if changed || enabling { pending = true }
        return ready && (changed || enabling || resuming)
    }

    mutating func cancel() { pending = false }
}
