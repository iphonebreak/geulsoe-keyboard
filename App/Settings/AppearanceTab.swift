import SwiftUI
import TadakDomain

/// 화면 탭 — 모드(시스템/라이트/다크) + 테마 목록.
struct AppearanceTab: View {

    @Binding var settings: KeyboardSettings

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("모드", selection: $settings.appearance) {
                        Text("시스템").tag(Appearance.system)
                        Text("라이트").tag(Appearance.light)
                        Text("다크").tag(Appearance.dark)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("모드")
                } footer: {
                    Text("모든 테마는 라이트/다크 팔레트 쌍을 갖고 시스템 모드를 따라가요. 여기서 고정할 수 있어요.")
                }

                // 테마 목록보다 위 — 카드가 커서 아래에 두면 화면 밖이고, 켜는 순간 아래 카드가 바뀌는 것이 보여야 한다
                Section {
                    Toggle("키만 테마 색", isOn: $settings.themeColorsKeysOnly)
                } footer: {
                    Text("키보드 배경은 iOS 기본 배경으로 두고 키에만 테마 색을 칠해요. 모드를 고정해도 배경 밝기는 쓰는 앱을 따라가요.")
                }

                Section("테마") {
                    ThemeRows(selectedThemeID: $settings.selectedThemeID, keysOnly: settings.themeColorsKeysOnly,
                              appearance: settings.appearance)
                }
            }
            .settingsFormWidth()
            .navigationTitle("화면")
        }
    }
}
