import Defaults
import SwiftUI

struct WidgetSettingsView: View {
    @Default(.enableFolderWidget) var enableFolderWidget
    @Default(.folderWidgetDefaultSortOrder) var folderWidgetDefaultSortOrder
    @Default(.folderWidgetDefaultSortReversed) var folderWidgetDefaultSortReversed
    @Default(.folderWidgetRememberSortPerFolder) var folderWidgetRememberSortPerFolder
    @Default(.folderWidgetShowHiddenFiles) var folderWidgetShowHiddenFiles

    var body: some View {
        SettingsFormView {
            folderWidgetSection
        }
    }

    private var folderWidgetSection: some View {
        SettingsSection("Folder Previews") {
            Toggle(isOn: $enableFolderWidget) { Text("Show folder contents on hover") }
                .settingsSearchTarget("widgets.folder")
                .settingsAnnotation("Preview a folder's contents when hovering it in the Dock.")

            if enableFolderWidget {
                Picker("Default sort:", selection: $folderWidgetDefaultSortOrder) {
                    ForEach(FolderWidgetSortOrder.allCases, id: \.self) { order in
                        Text(order.localizedName).tag(order)
                    }
                }
                .settingsSearchTarget("widgets.folderSort")

                Toggle(isOn: $folderWidgetDefaultSortReversed) { Text("Sort descending by default") }
                    .settingsSearchTarget("widgets.folderSortDirection")

                Toggle(isOn: $folderWidgetRememberSortPerFolder) { Text("Remember sorting per folder") }
                    .settingsSearchTarget("widgets.folderRememberSort")

                Toggle(isOn: $folderWidgetShowHiddenFiles) { Text("Show hidden files") }
                    .settingsSearchTarget("widgets.folderHiddenFiles")
            }
        }
    }
}
