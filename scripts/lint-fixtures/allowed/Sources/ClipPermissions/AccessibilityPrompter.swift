// Allowed-site fixture: this path is excluded from the rule, so it must not fire.
import ApplicationServices

func askForTrust() -> Bool {
    AXIsProcessTrustedWithOptions(nil)
}
