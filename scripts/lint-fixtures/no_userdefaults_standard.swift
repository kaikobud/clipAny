// Fixture: exactly one `no_userdefaults_standard` violation.
import Foundation

func readFlag() -> Bool {
    UserDefaults.standard.bool(forKey: "flag")
}
