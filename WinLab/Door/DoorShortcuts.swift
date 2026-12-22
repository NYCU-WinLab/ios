import AppIntents

/// What Siri and Spotlight offer without the member building a shortcut.
struct DoorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenDoorIntent(),
                    phrases: ["用 \(.applicationName) 開門", "\(.applicationName) 開實驗室的門"],
                    shortTitle: "開實驗室的門",
                    systemImageName: "door.left.hand.open")
    }
}
