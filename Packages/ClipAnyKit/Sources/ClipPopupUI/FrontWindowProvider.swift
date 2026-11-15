import AppKit
import CoreGraphics

/// The frame of an app's front window, for "Window centre" placement (F-11 AC3).
@MainActor
public protocol FrontWindowProviding: AnyObject {
    func frontWindowFrame(processID: pid_t) -> CGRect?
}

/// Reads `kCGWindowBounds` of the app's frontmost normal window (layer 0) from
/// `CGWindowListCopyWindowInfo`. Bounds, owner and layer need no Screen Recording
/// permission (only window titles would). Converts CoreGraphics coordinates
/// (top-left origin) to Cocoa (bottom-left) with the primary display's height.
@MainActor
public final class FrontWindowProvider: FrontWindowProviding {
    private let windowList: @MainActor () -> [[String: Any]]
    private let primaryScreenHeight: @MainActor () -> CGFloat?

    public init(
        windowList: @escaping @MainActor () -> [[String: Any]] = {
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        },
        primaryScreenHeight: @escaping @MainActor () -> CGFloat? = { NSScreen.screens.first?.frame.height }
    ) {
        self.windowList = windowList
        self.primaryScreenHeight = primaryScreenHeight
    }

    public func frontWindowFrame(processID: pid_t) -> CGRect? {
        guard let height = primaryScreenHeight(), let bounds = Self.frontWindowBounds(in: windowList(), processID: processID) else {
            return nil
        }
        return Self.cocoaFrame(fromCGWindowBounds: bounds, primaryScreenHeight: height)
    }

    /// The first (frontmost) on-screen layer-0 window of `processID` with a non-empty size.
    static func frontWindowBounds(in windows: [[String: Any]], processID: pid_t) -> CGRect? {
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == processID,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  !bounds.isEmpty
            else { continue }
            return bounds
        }
        return nil
    }

    /// CoreGraphics global (origin top-left of the primary display, y down) →
    /// Cocoa global (origin bottom-left of the primary display, y up).
    static func cocoaFrame(fromCGWindowBounds bounds: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: bounds.minX, y: primaryScreenHeight - bounds.maxY, width: bounds.width, height: bounds.height)
    }
}
