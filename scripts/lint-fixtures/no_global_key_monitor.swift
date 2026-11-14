// Fixture: exactly one `no_global_key_monitor` violation.
import AppKit

func watchKeys() {
    _ = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in }
}
