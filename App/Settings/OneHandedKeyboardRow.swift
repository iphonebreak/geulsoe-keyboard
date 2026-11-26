import SwiftUI
import UIKit
import TadakDomain
import TadakData

/// 「한 손 키보드」 줄 — 애플 설정(일반 > 키보드 > 한 손 키보드)과 같은 모양이다(v1.5.0, 사장님 결정 2026-11-26).
/// 줄에 지금 값이 보이고, 누르면 「끔 / 왼쪽 / 오른쪽」 체크 목록으로 들어간다. 안내 문구는 두지 않는다(같은 결정).
/// PDR `docs/design-reviews/wide-screen-keypad.md` 5-1·5-2절.
///
/// - **코드 이름은 `KeypadPosition`(자판 위치) 그대로다** — 보이는 문구만 애플 용어를 쓴다(글쇠 개명과 같은 원칙).
///   「끔」 = `.center`(넓은 자판 — 아이패드는 꽉 채우기).
/// - 목록은 `Picker`가 아니라 **버튼**이다 — 같은 값을 다시 눌러도 번호를 올려야 키보드가 따라온다
///   (`KeyboardSettings.withKeypadPositionChosen`, `Picker`는 같은 값에 변경을 내지 않는다).
/// - 보이는 값은 `KeypadPositionResolver.displayed` — 거울(전체 접근이 켜져 있을 때 키보드가 적는다)의 번호가 지금 앱 번호와 같으면
///   거울 값, 아니면 앱에서 마지막으로 고른 값. 전체 접근을 끈 뒤 키보드에서 옮긴 것은 거울에 안 적혀 **마지막 거울 값**이 남는다(알려진 한계).
/// - 거울은 화면이 보일 때·앱이 다시 활성이 될 때(다른 앱에서 키보드로 옮기고 돌아옴)·키보드가 내려갈 때
///   (같은 키보드 탭의 입력 테스트 칸에서 옮김 — 앱은 계속 활성이라 위 둘이 오지 않는다) 다시 읽는다.
/// - 모든 기기에서 보인다(아이폰은 세로 화면에서만 적용 — 판정은 키보드가 한다).
struct OneHandedKeyboardRow: View {

    @Binding var settings: KeyboardSettings

    @Environment(\.scenePhase) private var scenePhase
    @State private var mirror: KeypadPositionMemory?

    var body: some View {
        NavigationLink {
            OneHandedKeyboardPicker(settings: $settings, mirror: $mirror)
        } label: {
            LabeledContent("한 손 키보드", value: OneHandedKeyboardChoice.title(displayed))
        }
        .onAppear { OneHandedKeyboardChoice.reload(&mirror) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { OneHandedKeyboardChoice.reload(&mirror) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            OneHandedKeyboardChoice.reload(&mirror)
        }
    }

    private var displayed: KeypadPosition {
        OneHandedKeyboardChoice.displayed(settings, mirror: mirror)
    }
}

/// 「한 손 키보드」 목록 화면 — 애플과 같은 순서(끔, 왼쪽, 오른쪽)와 체크 표시
private struct OneHandedKeyboardPicker: View {

    @Binding var settings: KeyboardSettings
    @Binding var mirror: KeypadPositionMemory?

    @Environment(\.scenePhase) private var scenePhase

    /// 애플 설정과 같은 순서
    private static let order: [KeypadPosition] = [.center, .left, .right]

    var body: some View {
        Form {
            Section {
                ForEach(Self.order, id: \.self) { position in
                    row(position)
                }
            }
        }
        .settingsFormWidth()
        .navigationTitle("한 손 키보드")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { OneHandedKeyboardChoice.reload(&mirror) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { OneHandedKeyboardChoice.reload(&mirror) }
        }
    }

    private func row(_ position: KeypadPosition) -> some View {
        let isSelected = OneHandedKeyboardChoice.displayed(settings, mirror: mirror) == position
        return Button {
            settings = settings.withKeypadPositionChosen(position)
        } label: {
            HStack {
                Text(OneHandedKeyboardChoice.title(position))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.tint)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 줄과 목록이 함께 쓰는 판정·문구·거울 읽기
private enum OneHandedKeyboardChoice {

    private static let mirrorStore: KeypadPositionMirrorStore = AppGroupKeypadPositionMirrorStore()

    static func displayed(_ settings: KeyboardSettings, mirror: KeypadPositionMemory?) -> KeypadPosition {
        KeypadPositionResolver.displayed(appPosition: settings.keypadPosition,
                                         appRevision: settings.keypadPositionRevision,
                                         mirror: mirror)
    }

    /// 거울을 다시 읽는다 — 바뀐 때만 대입한다(같은 값 대입도 화면을 다시 그린다)
    static func reload(_ mirror: inout KeypadPositionMemory?) {
        let latest = mirrorStore.load()
        if latest != mirror { mirror = latest }
    }

    /// 애플 설정과 같은 낱말
    static func title(_ position: KeypadPosition) -> String {
        switch position {
        case .center: "끔"
        case .left: "왼쪽"
        case .right: "오른쪽"
        }
    }
}
