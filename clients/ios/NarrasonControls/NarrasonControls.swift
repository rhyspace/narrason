import SwiftUI
import WidgetKit

@main
struct NarrasonControls: WidgetBundle {
    var body: some Widget {
        NarrateClipboardControl()
    }
}

struct NarrateClipboardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.narrason.ios.narrateClipboard") {
            ControlWidgetButton(action: NarrateClipboardIntent()) {
                Label("朗读剪贴板", systemImage: "waveform")
            }
        }
        .displayName("朗读剪贴板")
        .description("打开 Narrason 并朗读刚复制的文字。")
    }
}
