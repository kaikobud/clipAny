import AppKit

/// The displays and the mouse, for placement (architecture §3.9).
@MainActor
public protocol ScreenProviding: AnyObject {
    func snapshot() -> [ScreenInfo]
    func mouseLocation() -> CGPoint
}

/// `NSScreen` and `NSEvent.mouseLocation`, both in Cocoa global coordinates.
@MainActor
public final class SystemScreenProvider: ScreenProviding {
    public init() {}

    public func snapshot() -> [ScreenInfo] {
        NSScreen.screens.map { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return ScreenInfo(id: number?.uint32Value ?? 0, frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
    }

    public func mouseLocation() -> CGPoint {
        NSEvent.mouseLocation
    }
}
