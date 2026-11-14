// Allowed-site fixture: this path is excluded from the rule, so it must not fire.
import Foundation

func readFlag() -> Bool {
    UserDefaults.standard.bool(forKey: "flag")
}
