import SwiftUI
import WidgetKit

@main
struct WinLabWidgets: WidgetBundle {
    var body: some Widget {
        LabWidget()
        DoorControl()
    }
}

/// 開門 in Control Center, on the Lock Screen and on the Action button.
struct DoorControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "tw.winlab.app.door") {
            ControlWidgetButton(action: OpenDoorControlIntent()) {
                Label("開門", systemImage: "door.left.hand.open")
            }
        }
        .displayName("開實驗室的門")
        .description("打開 EC 4F 實驗室的門幾秒鐘。")
    }
}
