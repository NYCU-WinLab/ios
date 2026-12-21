import Foundation

/// The app group the app shares with its extensions (the share sheet): their common settings.
enum AppGroup {
    static let id = "group.tw.winlab.app"
}

#if DEBUG
/// UI tests start a debug build with `-portal <url>` and `-debugAccessToken <any>`. A launch from a tapped
/// notification carries no arguments, and an extension never gets any, so a debug build keeps the last values the app
/// was given in the app group, where its extensions read them too. An empty value clears one.
enum DebugLaunch {
    static func value(_ key: String) -> String? {
        let kept = UserDefaults(suiteName: AppGroup.id) ?? .standard
        let given = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[key] as? String
        if let given { kept.set(given, forKey: key) }
        guard let value = kept.string(forKey: key), !value.isEmpty else { return nil }
        return value
    }
}
#endif
