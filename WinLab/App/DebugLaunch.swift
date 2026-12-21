import Foundation

#if DEBUG
/// UI tests start a debug build with `-portal <url>` and `-debugAccessToken <any>`. A launch from a tapped
/// notification carries no arguments, and an extension (the share sheet) never gets any, so a debug build keeps the
/// last values the app was given in the keychain it shares with its extensions. An empty value clears one.
enum DebugLaunch {
    static func value(_ key: String) -> String? {
        let given = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[key] as? String
        if let given { Keychain.write(given, "debug-" + key) }
        guard let value = Keychain.read("debug-" + key), !value.isEmpty else { return nil }
        return value
    }
}
#endif
