import SwiftUI
import UIKit
import TadakDomain
import TadakData

/// 「한 손 키보드」 줄 — 애플 설정(일반 > 키보드 > 한 손 키보드)과 같은 모양이다(v1.5.0, 사장님 결정 2026-11-26).
/// 줄에 지금 값이 보이고, 누르면 「끔 / 왼쪽 / 가운데 / 오른쪽」 체크 목록과 「폭: 좁게 / 보통 / 넓게」로 들어간다
/// (2026-12-03 개정 — 가운데·폭 단계 추가). 안내 문구는 두지 않는다(같은 결정).
/// **아이폰은 「끔 / 왼쪽 / 오른쪽」**(2026-12-13 사장님 결정 — 아이폰의 가운데는 끔과 같은 꽉 찬 자판이다). 아이폰에 저장돼 있던
/// 가운데는 고쳐 쓰지 않고 줄 값·체크를 **끔**으로 보인다(`KeypadPosition.shown`). 목록·보이는 값 규칙은 TadakDomain에 있다.
/// **가운데를 보일지는 기기 종류(idiom)가 아니라 지금 앱이 떠 있는 화면의 짧은 변으로 정한다**(2026-12-13 이어서, 사장님 답
/// 「설정 앱도 화면 크기로 판단」) — 판정 `KeypadPosition.offersMiddle(screenShortSide:)`, 키보드와 같은 600pt 기준. 아이패드·펼친 듀오는
/// 가운데가 있고 일반 폰·접은 듀오는 없다. 접었다 펴면 목록·줄 값도 따라 바뀐다(`ScreenShortSideReader`).
/// PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 5-1·5-2절·14절·16절(16-4 이어서).
///
/// - **코드 이름은 `KeypadPosition`(자판 위치) 그대로다** — 보이는 문구만 애플 용어를 쓴다(글쇠 개명과 같은 원칙).
///   「끔」 = `.full`(넓은 자판 — 아이패드는 꽉 채우기). 「가운데」 = `.middle`(넓은 화면은 작은 키패드를 가운데에 — 넓은 화면 목록에만 있다).
/// - 폭 단계는 앱에서만 바꾸고 바로 저장한다(앱 → 키보드 읽기라 번호·거울이 없다).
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
    /// 지금 앱이 떠 있는 화면의 짧은 변(pt). 목록 화면과 함께 쓴다 — 목록이 열릴 때 이미 아는 값으로 그려 줄 수가 바뀌는 깜빡임이 없고,
    /// 목록에서 접었다 펴도 돌아오면 줄 값이 맞다. 초기값은 앱의 화면에서 미리 읽은 값이다(읽개의 첫 알림은 다음 메인 차례라,
    /// 그 전 첫 프레임에 넓은 화면의 저장된 가운데가 '끔'으로 깜빡이지 않게 — 2026-12-13 읽개 고침). 그것도 모르면 nil(가운데 없음)
    @State private var screenShortSide: Double? = ScreenShortSideReader.currentScreenShortSide()

    var body: some View {
        NavigationLink {
            OneHandedKeyboardPicker(settings: $settings, mirror: $mirror, screenShortSide: $screenShortSide)
        } label: {
            LabeledContent("한 손 키보드", value: displayed.displayName)
        }
        .background(ScreenShortSideReader(shortSide: $screenShortSide))
        .onAppear { OneHandedKeyboardChoice.reload(&mirror) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { OneHandedKeyboardChoice.reload(&mirror) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            OneHandedKeyboardChoice.reload(&mirror)
        }
    }

    private var displayed: KeypadPosition {
        OneHandedKeyboardChoice.displayed(settings, mirror: mirror, screenShortSide: screenShortSide)
    }
}

/// 「한 손 키보드」 목록 화면 — 애플과 같은 순서(끔, 왼쪽, 오른쪽)에 가운데를 왼쪽·오른쪽 사이에 두고(넓은 화면만), 아래에 폭 단계
private struct OneHandedKeyboardPicker: View {

    @Binding var settings: KeyboardSettings
    @Binding var mirror: KeypadPositionMemory?
    @Binding var screenShortSide: Double?

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                ForEach(KeypadPosition.choices(includesMiddle: OneHandedKeyboardChoice.offersMiddle(screenShortSide: screenShortSide)),
                        id: \.self) { position in
                    row(position)
                }
            }
            Section("폭") {
                ForEach(KeypadWidthLevel.allCases, id: \.self) { level in
                    widthRow(level)
                }
            }
        }
        .settingsFormWidth()
        .navigationTitle("한 손 키보드")
        .navigationBarTitleDisplayMode(.inline)
        // 목록이 떠 있는 동안 접기·펴기도 따라간다 — 줄 쪽 읽기는 화면 밖(내비게이션 뒤)이라 레이아웃이 돌지 않을 수 있다
        .background(ScreenShortSideReader(shortSide: $screenShortSide))
        .onAppear { OneHandedKeyboardChoice.reload(&mirror) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { OneHandedKeyboardChoice.reload(&mirror) }
        }
    }

    private func row(_ position: KeypadPosition) -> some View {
        let isSelected = OneHandedKeyboardChoice.displayed(settings, mirror: mirror, screenShortSide: screenShortSide) == position
        return checkRow(position.displayName, isSelected: isSelected) {
            settings = settings.withKeypadPositionChosen(position)
        }
    }

    /// 폭 단계 — 앱에서만 바꾼다(키보드 기억·거울 없음). 같은 값을 다시 눌러도 바꿀 것이 없다
    private func widthRow(_ level: KeypadWidthLevel) -> some View {
        checkRow(level.displayName, isSelected: settings.keypadWidthLevel == level) {
            guard settings.keypadWidthLevel != level else { return }
            var updated = settings
            updated.keypadWidthLevel = level
            settings = updated
        }
    }

    private func checkRow(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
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
@MainActor
private enum OneHandedKeyboardChoice {

    private static let mirrorStore: KeypadPositionMirrorStore = AppGroupKeypadPositionMirrorStore()

    /// 이 화면 목록에 가운데가 있는가 — 화면 짧은 변 ≥ 600pt(2026-12-13 이어서, 판정은 TadakDomain 한 함수).
    /// 화면을 아직 모르면(초기값도 못 읽었고 읽개가 아직 알리지 않음) 없음으로 본다 — 키보드가 창 없을 때 꽉 채우는 것과 같은 방향
    static func offersMiddle(screenShortSide: Double?) -> Bool {
        screenShortSide.map(KeypadPosition.offersMiddle(screenShortSide:)) ?? false
    }

    /// 줄 값·체크 — 거울/앱 값에서 고르고, 가운데 없는 화면(일반 폰·접은 듀오)의 가운데는 끔으로 보인다(저장값은 그대로)
    static func displayed(_ settings: KeyboardSettings, mirror: KeypadPositionMemory?,
                          screenShortSide: Double?) -> KeypadPosition {
        KeypadPositionResolver.displayed(appPosition: settings.keypadPosition,
                                         appRevision: settings.keypadPositionRevision,
                                         mirror: mirror)
            .shown(includesMiddle: offersMiddle(screenShortSide: screenShortSide))
    }

    /// 거울을 다시 읽는다 — 바뀐 때만 대입한다(같은 값 대입도 화면을 다시 그린다)
    static func reload(_ mirror: inout KeypadPositionMemory?) {
        let latest = mirrorStore.load()
        if latest != mirror { mirror = latest }
    }
}

/// 이 뷰가 떠 있는 **화면**(창이 아니라)의 짧은 변(pt)을 알린다 — 키보드가 `windowScene.screen.bounds`의 짧은 변을 쓰는 것과 같다.
///
/// - 창 기준이 아닌 이유: 아이패드 Split View·Slide Over로 앱 창이 좁아져도 아이패드는 가운데를 보여야 한다(사장님 결정).
/// - 다시 읽는 때: 창에 붙을 때(`didMoveToWindow`)와 레이아웃마다(`layoutSubviews`). 접기·펴기·회전·창 크기 변화는 모두
///   줄 폭을 바꿔 레이아웃을 부른다(전체 화면 앱은 접기·펴기로 창 폭이 바뀐다). 접는 기기의 화면 알림이 어떻게 오는지는
///   실기로 잰 적이 없어 알림에 기대지 않고 레이아웃에 얹었다. 값이 바뀐 때만 알리므로 레이아웃마다 SwiftUI 상태를 건드리지 않는다.
/// - **창에서 떨어지면(화면을 모르면) 알리지 않는다**(2026-12-13 읽개 고침) — 줄과 목록 두 읽개가 상태 하나를 함께 쓰는데,
///   내비게이션 전환이 끝나 뒤 화면 읽개가 떨어질 때 '모름'을 알리면 앞 화면 읽개의 값을 지워 넓은 화면 목록에서 가운데가 사라졌다.
///   언제 무엇을 알릴지는 TadakDomain `ScreenShortSideReport`(시험 있음)가 정한다.
/// - 알림은 다음 메인 차례로 미룬다 — SwiftUI 갱신 도중(레이아웃 패스) 상태를 바꾸면 정의되지 않은 동작 경고가 난다.
/// 채움글 안내 그림·테마 카드도 이 읽개로 펼친 화면인지 안다(1.6.1, `KeyboardBackdropRule.isUnfoldedPhone`)
struct ScreenShortSideReader: UIViewRepresentable {

    @Binding var shortSide: Double?

    /// 읽개가 창에 붙기 전 첫 그림에 쓸 값 — 앱의 화면(창 장면이 하나뿐인 앱이라 그 장면의 화면)의 짧은 변. 없으면 nil.
    /// 어긋나도(바깥 화면 등) 읽개가 붙으면 바로잡는다
    static func currentScreenShortSide() -> Double? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let bounds = scene?.screen.bounds else { return nil }
        return ScreenShortSideReport.shortSide(width: Double(bounds.width), height: Double(bounds.height))
    }

    func makeUIView(context: Context) -> ScreenShortSideReaderView {
        let view = ScreenShortSideReaderView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.onChange = report
        return view
    }

    func updateUIView(_ view: ScreenShortSideReaderView, context: Context) {
        view.onChange = report
    }

    /// 같은 값이면 대입하지 않는다 — 초기값으로 이미 아는 값을 읽개가 처음 알릴 때 화면을 다시 그리지 않게
    private func report(_ value: Double) {
        if shortSide != value { shortSide = value }
    }
}

final class ScreenShortSideReaderView: UIView {

    var onChange: ((Double) -> Void)?
    /// 언제 무엇을 알릴지 — 창이 없으면 알리지 않고, 같은 값은 다시 알리지 않는다
    private var report = ScreenShortSideReport()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        reportIfChanged()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        reportIfChanged()
    }

    private func reportIfChanged() {
        let bounds = window?.windowScene?.screen.bounds
        guard let value = report.next(screenWidth: bounds.map { Double($0.width) },
                                      screenHeight: bounds.map { Double($0.height) }) else { return }
        Task { @MainActor [weak self] in self?.onChange?(value) }
    }
}
