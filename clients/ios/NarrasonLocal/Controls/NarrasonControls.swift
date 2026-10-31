import SwiftUI
import WidgetKit

@main
struct NarrasonControls: WidgetBundle {
    var body: some Widget {
        NarrateClipboardControl()
        SaveClipboardForLaterControl()
    }
}

struct NarrateClipboardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.narrason.ios.local.narrateClipboard") {
            ControlWidgetButton(action: NarrateClipboardIntent()) {
                Label("现在听", image: "NarrasonNarrate")
            }
        }
        .displayName("现在听")
        .description("打开 Narrason 并朗读刚复制的文字。")
    }
}

struct SaveClipboardForLaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.narrason.ios.local.saveClipboardForLater") {
            ControlWidgetButton(action: SaveClipboardForLaterIntent()) {
                Label("稍后听", image: "NarrasonListenLater")
            }
        }
        .displayName("稍后听")
        .description("将剪贴板文字保存到 Narrason，不立即播放。")
    }
}
