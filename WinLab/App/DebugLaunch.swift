import Foundation

#if DEBUG
/// UI tests start a debug build with `-portal <url>` and `-debugAccessToken <any>`. A launch from a tapped
/// notification carries no arguments, so a debug build keeps the last values it was given. An empty value clears one.
enum DebugLaunch {
    static func value(_ key: String) -> String? {
        let defaults = UserDefaults.standard
        if let given = defaults.volatileDomain(forName: UserDefaults.argumentDomain)[key] as? String {
            defaults.set(given, forKey: key)
        }
        guard let value = defaults.string(forKey: key), !value.isEmpty else { return nil }
        return value
    }
}
#endif
