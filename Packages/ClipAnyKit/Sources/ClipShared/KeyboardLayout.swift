import Carbon.HIToolbox
import Foundation

/// A keyboard layout's `UCKeyboardLayout` data, and what its keys type (EC-16, EC-22).
///
/// Translation is pure (`UCKeyTranslate` over the bytes), so a layout loaded once
/// can be queried anywhere. Loading one goes through the Text Input Sources API,
/// which must run on the main thread.
public struct KeyboardLayout: Sendable, Equatable {
    /// Carbon modifier masks, as `UCKeyTranslate` expects them (shifted right by 8).
    public enum CarbonModifier {
        public static let command = UInt32(cmdKey)
        public static let shift = UInt32(shiftKey)
        public static let option = UInt32(optionKey)
        public static let control = UInt32(controlKey)
    }

    /// The raw `kTISPropertyUnicodeKeyLayoutData` bytes.
    public let data: Data
    /// The physical keyboard type (`LMGetKbdType()`).
    public let keyboardType: UInt32

    public init(data: Data, keyboardType: UInt32) {
        self.data = data
        self.keyboardType = keyboardType
    }

    /// The characters `keyCode` types with `carbonModifiers` held (dead keys off),
    /// or `nil` if it types nothing or the data isn't a valid layout.
    public func characters(forKeyCode keyCode: UInt16, carbonModifiers: UInt32) -> String? {
        var deadKeyState: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDown),
                (carbonModifiers >> 8) & 0xFF,
                keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                buffer.count,
                &length,
                &buffer
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: buffer, count: length)
    }

    // MARK: Loading (Text Input Sources, main thread)

    /// The current keyboard layout, or the current ASCII-capable one when the
    /// current input source has no layout data (e.g. some input methods).
    @MainActor
    public static func current() -> KeyboardLayout? {
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        for source in sources {
            if let source = source?.takeRetainedValue(), let layout = layout(of: source) {
                return layout
            }
        }
        return nil
    }

    /// An installed layout by input source ID, e.g. `com.apple.keylayout.US`.
    @MainActor
    public static func installed(inputSourceID: String) -> KeyboardLayout? {
        let filter = [kTISPropertyInputSourceID as String: inputSourceID] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] else {
            return nil
        }
        // A loop, not `lazy.compactMap(layout(of:))`: Swift 6.0 rejects that main-actor
        // method reference (T-116).
        for source in list {
            if let layout = layout(of: source) {
                return layout
            }
        }
        return nil
    }

    @MainActor
    private static func layout(of source: TISInputSource) -> KeyboardLayout? {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return KeyboardLayout(data: data, keyboardType: UInt32(LMGetKbdType()))
    }
}
