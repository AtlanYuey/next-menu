import AppIntents
import SwiftUI
import WidgetKit

/// A Control Center and Lock Screen button that opens the scanner.
struct ScanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.scanControl) {
            ControlWidgetButton(action: ScanMenuIntent()) {
                Label("拍菜单", systemImage: "camera.viewfinder")
            }
        }
        .displayName("拍菜单")
        .description("直接打开相机拍这周的菜单。")
    }
}

@main
struct MenuWidgets: WidgetBundle {
    var body: some Widget {
        MealWidget()
        ScanControl()
        MenuActivityWidget()
        MealAlarmActivityWidget()
    }
}
