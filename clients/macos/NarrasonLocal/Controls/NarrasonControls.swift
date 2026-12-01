import SwiftUI
import WidgetKit

@main
struct NarrasonMacControls: WidgetBundle {
    var body: some Widget {
        NarrateClipboardControl()
        SaveClipboardForLaterControl()
    }
}

struct SaveClipboardForLaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.narrason.macos.local.saveClipboardForLater") {
            ControlWidgetButton(action: SaveClipboardForLaterControlIntent()) {
                Label("稍后读", image: "NarrasonListenLater")
            }
        }
        .displayName("稍后读")
        .description("将剪贴板文字保存到 Narrason，不立即播放。")
    }
}

struct NarrateClipboardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.narrason.macos.local.narrateClipboard") {
            ControlWidgetButton(action: NarrateClipboardControlIntent()) {
                Label("现在读", image: "NarrasonNarrate")
            }
        }
        .displayName("现在读")
        .description("打开 Narrason 并朗读刚复制的文字。")
    }
}
