import SwiftUI
import KeyboardCore

/// 키캡 하나. **자기 pressed 상태만 가진다** — 전역 상태를 구독하면
/// 키 하나 누를 때마다 자판 전체가 리빌드되어 메모리 한도에서 죽는다.
struct KeyCapView: View {

    let key: LayoutDefinition.Key
    let isShifted: Bool
    /// 캡스락 — 시프트 키 아이콘 분기(`capslock.fill`)
    var isCapsLocked: Bool = false
    let theme: ResolvedTheme
    let showsPreview: Bool
    let onEvent: (KeyEvent) -> Void
    /// 터치다운 순간 호출 — 클릭음·진동은 손가락이 닿을 때 나야 한다 (애플과 같은 감각).
    /// 이벤트(`onEvent`)는 릴리스에 나가므로 여기서 분리한다. 백스페이스 반복도 매 회 호출.
    var onPress: (() -> Void)? = nil
    /// 스페이스 트랙패드 모드 — 400ms 누르고 있으면 진입, 드래그하면 문자 단위 오프셋을 보낸다
    /// (애플 기본 키보드의 스페이스 길게 누르기 커서 이동, 사용자 요청 2026-09-03). 스페이스 키에만 주입.
    /// 진입 전 손가락 이동은 진입을 막지 않는다 — "누른 채 바로 드래그"가 사용자의 기본 동작이다
    /// (실기 피드백 2026-09-04: 12pt 흔들림 취소 규칙이 진입을 번번이 막았다).
    var onCursorDrag: ((Int) -> Void)? = nil
    /// ⌫ 길게 누르기 단어 단계(PDR `docs/v1.3.2/design-reviews/backspace-word-acceleration.md`) — ⌫ 키에만 주입. 터치다운에 **동기로** 불러
    /// 누름 세대 H를 알리고, 이 누름에서 단어 단계를 써도 되는지(secure·VoiceOver·스위치 제어가 아니면 참)를 돌려받는다
    var onBackspaceHoldBegan: ((UInt64) -> Bool)? = nil
    /// ⌫ 누름 끝 — 손 뗌·터치 잃음·사라짐에서 **동기로** 부른다(이미 큐에 들어간 반복 박자를 막는다)
    var onBackspaceHoldEnded: ((UInt64) -> Void)? = nil
    /// ⌫ 반복 박자(글자·닻·단어) — 없으면 글자 박자는 현행 `onEvent(.backspace)`이고 단어 단계를 쓰지 않는다
    var onBackspaceTick: ((UInt64, BackspaceRepeatPhase) -> Void)? = nil
    /// 시스템 키보드 목록 통로 — 목록을 여는 키(한영에 지구본을 합친 키)에만 주입한다(`InputModeListRule`)
    var inputModeList: InputModeListHandler? = nil
    /// 이 누름을 받나 — 닿을 때 **한 번** 동기로 묻는다(인자는 닿은 자리, 창 좌표 — 모르면 nil). 거짓이면 그 누름 전체를 없던 일로 한다
    /// (피드백·입력·길게 누르기·트랙패드·미리보기 없음). 판 안을 눌러 판이 닫힌 직후 같은 자리의 둘째 누름(`PanelTapKeyGuard`, v1.6.0). nil이면 늘 받는다
    var acceptsPress: ((CGPoint?) -> Bool)? = nil

    /// 누름 상태 — 눌림·⌫ 반복·대체 입력 무장·트랙패드(`KeyCapPressState`). 시스템 터치 취소 때도 정리된다(`touchLost`)
    @State private var press = KeyCapPressState()
    #if !os(iOS)
    /// [macOS — 시험·렌더 전용 경로] 손가락이 키에 닿아 있나 — `@GestureState`라 제스처가 끝나거나 **시스템이 취소하면 SwiftUI가 스스로
    /// 거짓으로 돌린다**. 취소에는 `onEnded`가 오지 않아 이 값이 거짓이 되면 정리한다(1.3.1, `impl-v131-key-touch-cancel.md`).
    /// iOS는 UIKit 터치 층(`KeyTouchSurface`)이 취소를 직접 알린다
    @GestureState private var isTouching = false
    /// 누름 회차 — 한 박자 미룬 정리가 그사이 시작된 **다음** 누름을 건드리지 않게
    @State private var touchGeneration = 0
    #endif
    /// 키의 실측 크기 — 확대 미리보기 크기를 여기서 낸다 (REQ-5).
    @State private var keySize: CGSize = .zero
    /// [시험 전용] 이 id의 키를 눌린 모습으로 그린다(미리보기와 옅어진 바탕) — 렌더 시험이 루트 뷰를 그려 상자 자리·겹침과 눌린 색을
    /// 보려고(`KeyPreviewRootRenderTests`·`KeysOnlyThemeTests`). 제품 경로는 이 값을 넣지 않는다(기본 nil — 그러면 `looksPressed`는 `press.isPressed` 그대로다)
    @Environment(\.keyPreviewPinnedKeyIDForTesting) private var pinnedPreviewKeyID
    @State private var repeatTask: Task<Void, Never>?

    // 길게 누르기 대체 입력 (문장부호 키 — . 길게 → ,). 무장(`press.alternateArmed`)되면 릴리스에 `key.alternate`가 나간다
    @State private var alternateTask: Task<Void, Never>?

    // 트랙패드 모드(`press.cursorMode`) 상태
    @State private var cursorModeTask: Task<Void, Never>?
    @State private var latestTranslation: CGFloat = 0
    /// 이미 커서 이동으로 소비한 수평 이동량
    @State private var consumedTranslation: CGFloat = 0

    /// 진입까지 누르고 있어야 하는 시간 / 문자 1개당 드래그 거리
    private static let cursorModeDelay: Duration = .milliseconds(400)
    private static let cursorStep: CGFloat = 8
    /// 대체 입력이 무장되기까지 누르고 있어야 하는 시간 — 채움글 칩 길게 누르기와 같은 공유 상수(U7, AC-43)
    static let alternateDelay: Duration = KeyboardMetrics.longPressDelay
    /// 마지막으로 준 ⌫ 누름 세대 — 키캡마다가 아니라 키보드 전체에서 증가한다(자판이 바뀌어도 겹치지 않게)
    @MainActor private static var lastBackspaceHold: UInt64 = 0

    private var label: String {
        isShifted ? key.shiftedLabel : key.label
    }

    /// 표면·미리보기에 보이는 라벨 — 대체 입력이 무장되면 그 라벨로 바뀌어 "지금 떼면 이게 들어간다"를 알린다
    private var displayLabel: String {
        press.alternateArmed ? (alternateText ?? label) : label
    }

    /// 길게 누르기 표시 문구 — 문자 키는 `alternateLabel`(그 문자), 문자 이벤트가 아닌 대체 입력
    /// (키패드형 페이지 키의 「이전」)은 `alternateHint`. 문자 키는 힌트 필드를 비워 두므로 기존 표시 그대로다
    /// (PDR `number-symbol-keypad.md` 6절).
    private var alternateText: String? {
        key.alternateHint ?? key.alternateLabel
    }

    /// 귀퉁이 힌트 — 길게 누르기 문구, 없으면 키보드 목록을 여는 한영 키의 작은 지구본(네이버 키보드와 같은 표시)
    private var cornerHint: Text? {
        if let alternateText { return Text(alternateText) }
        return routesToInputModeList ? Text(Image(systemName: "globe")) : nil
    }

    var body: some View {
        face
            .foregroundStyle(theme.keyText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 키 실측 크기 — 확대 미리보기가 키에 비례하려면 필요하다 (REQ-5).
            // **항상 있는 배경**이라 누르는 도중 구조가 바뀌지 않는다.
            .background(
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { keySize = geometry.size }
                        .onChange(of: geometry.size) { _, size in keySize = size }
                }
            )
            .overlay(alignment: .topTrailing) {
                // 길게 누르기 힌트 (문장부호 키의 ","·".com", 키보드 목록을 여는 한영 키의 🌐) — 무장되면 라벨 자체가 바뀌므로 숨긴다.
                // 뷰를 넣고 빼지 않고 투명도만 바꾼다 (누르는 도중 구조 변경 금지 — face 주석 참조)
                if let hint = cornerHint {
                    // 힌트 크기는 라벨 크기에 비례 (기본 22 → 10, 천지인 28 → 13)
                    hint
                        .font(.system(size: key.labelSize.map { CGFloat($0) * 0.45 } ?? 10, weight: .medium))
                        .foregroundStyle(theme.keyText.opacity(0.55))
                        .lineLimit(1)
                        .padding(.top, 3)
                        .padding(.trailing, 5)
                        .opacity(press.alternateArmed ? 0 : 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)   // 키 이름·로터 동작이 대신 알린다 — 지구본 그림이 「지구본」으로 따로 읽히지 않게
                }
            }
            .modifier(KeyCapSurface(
                background: keyBackground,
                cornerRadius: theme.keyCornerRadius
            ))
            #if os(iOS)
            // 터치는 UIKit 층이 받는다 — SwiftUI 제스처는 시스템 제스처 판정을 기다려 화면 아래 행이 늦었다(`KeyTouchSurface` 주석).
            // **항상 있는 overlay 하나**라 누르는 도중 구조가 바뀌지 않는다. 접근성 트리에는 넣지 않는다(키 이름·동작은 아래 수식어 그대로)
            .overlay {
                KeyTouchSurface(handlers: touchHandlers)
                    .accessibilityHidden(true)
            }
            #endif
            .overlay(alignment: .top) {
                // 판정은 `isShowingPreview`(아래 `zIndex`와 같은 값)
                if isShowingPreview {
                    preview
                }
            }
            #if !os(iOS)
            .gesture(pressGesture)
            // 터치가 끝났다(정상 손 뗌이든 시스템 취소든) — 상태 값만 본다(뷰 구조 불변). 남은 Task는 **바로** 끊고
            // (⌫ 반복이 한 번도 더 지우지 않게 — 정상 손 뗌에서도 `onEnded`가 끊으므로 무해), 누름 상태는 한 박자 미뤄 버린다
            .onChange(of: isTouching) { _, touching in
                guard !touching else { return }
                cancelPressTasks()
                endBackspaceHold()   // 시스템 취소엔 `onEnded`가 없다 — 큐에 들어간 박자보다 먼저, 동기로(반론 CW-02)
                scheduleTouchLostCleanup()
            }
            #endif
            // 자판 전환·키보드 내림으로 키가 사라지면 Task를 끊는다 — 예전엔 ⌫ 반복 Task가 프로세스가 끝날 때까지 남을 수 있었다
            .onDisappear {
                cancelPressTasks()
                endBackspaceHold()
                press.reset()
            }
            .accessibilityLabel(accessibilityName)
            // 힌트는 연타 키에만 있다(나머지는 빈 문자열 = 읽지 않는다). 수식어만 — 표면 구조는 그대로다
            .accessibilityHint(KeyCapAccessibility.hint(for: key) ?? "")
            .accessibilityAddTraits(.isKeyboardKey)
            // ★ 길게 누르기의 VoiceOver 대체 — 로터 「동작」에서 고른다(v1.2.0 출시 전 마무리 ②).
            //   **접근성 수식어만 더한다** — 액션 목록은 그려지는 뷰가 아니라서 누르는 도중 표면 구조가 바뀌지 않는다
            //   (작업 원칙). 어느 키에 붙이는지는 `KeyCapAccessibility.alternateAction` 주석(범위와 근거).
            .accessibilityActions {
                if let action = KeyCapAccessibility.alternateAction(for: key) {
                    Button(action.name) {
                        onPress?()
                        onEvent(action.event)
                    }
                }
                // 키보드 목록을 여는 한영 키 — 길게 누르기 대신 로터 「다음 키보드」(지구본이 빠졌으니 다른 키보드로 가는 길)
                if routesToInputModeList, let inputModeList {
                    Button(KeyCapAccessibility.nextKeyboardActionName) {
                        inputModeList.advanceToNextKeyboard()
                    }
                }
            }
            // ★ 상자를 띄운 키를 같은 행의 다른 키보다 위에 그린다 — 상자는 키보다 넓고(넘침) 위 공간이 모자라면 키 쪽으로 내려오는데,
            //   HStack은 뒤 형제를 위에 그려 **오른쪽 옆 키가 상자를 덮었다**(검증 보고 `verify-key-preview-clip.md`, 아이폰 숫자 패드 약 10×8pt).
            //   **값만 바뀌는 수식어**다 — 노드를 넣고 빼지 않아 서브트리·뷰 정체성이 그대로이고(작업 원칙), 맨 바깥에 걸어
            //   행의 `keyView(key).frame(width:)`·`ForEach`를 지나 HStack 형제 순서에 닿는다(렌더 시험이 지킨다).
            //   상자를 띄우지 않는 키(스페이스·기능 키·미리보기 끔)는 값이 늘 0이라 눌러도 그리기 순서가 바뀌지 않는다
            .zIndex(isShowingPreview ? 1 : 0)
    }

    /// 눌린 모습으로 그리나 — 제품에서는 `press.isPressed`와 늘 같다
    private var looksPressed: Bool {
        press.isPressed || (pinnedPreviewKeyID != nil && pinnedPreviewKeyID == key.id)
    }

    /// 확대 미리보기를 띄우나 — 대상 판정은 `KeyCapPreviewRule` 한 곳(스페이스는 띄우지 않는다, 사용자 요청 2026-09-03).
    /// 오버레이와 그리기 순서(`zIndex`)가 같은 값을 본다
    private var isShowingPreview: Bool {
        looksPressed && showsPreview && KeyCapPreviewRule.isPreviewable(key)
    }

    /// 키 표면 — 심볼이 있으면 아이콘, 없으면 라벨. 리턴 키의 한글 라벨(검색·보내기)은 살짝 작게.
    /// 트랙패드 모드 중에는 스페이스에 좌우 화살표를 띄워 상태를 알린다.
    ///
    /// **항상 하나의 `Text` 노드다 — 누르는 도중 뷰 구조를 바꾸지 않는다.** 이전에는 `if cursorMode { Image }
    /// else { Text }`로 분기해, 트랙패드 진입(400ms) 순간 표면이 Text→Image로 갈아끼워지면서 진행 중인
    /// 터치가 `DragGesture`에서 떨어져 나갔다 — 이후 이동·릴리스가 전달되지 않아 커서가 안 움직이고
    /// `onEnded`는 다음 터치 때야 왔다 (시뮬레이터 로그로 확정, 2026-09-05). 아이콘은 `Text(Image(...))`로
    /// 같은 노드 안에서 내용만 바꾼다. 문장부호 키의 `.com` 전환이 살아남은 이유도 내용 변경뿐이었기 때문.
    private var face: some View {
        faceText
            .font(.system(size: faceFontSize, weight: faceUsesSymbol ? .medium : .regular))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var faceUsesSymbol: Bool { press.cursorMode || key.symbol != nil }

    private var faceText: Text {
        if press.cursorMode { return Text(Image(systemName: "arrow.left.and.right")) }
        if key.event == .shift {
            // 시프트 상태 표시 — Apple과 같이 once는 채운 화살표, 캡스락은 캡스락 심볼
            return Text(Image(systemName: isCapsLocked ? "capslock.fill" : (isShifted ? "shift.fill" : "shift")))
        }
        if let symbol = key.symbol { return Text(Image(systemName: symbol)) }
        return Text(displayLabel)
    }

    private var faceFontSize: CGFloat {
        if press.cursorMode { return 18 }
        // 기능 키 심볼(⌫·⏎·✓)은 22pt — 17pt는 작다는 피드백 (2026-09-07). 문자 키 심볼(천지인 스페이스)은 18
        if key.symbol != nil { return key.isFunctionKey ? 22 : 18 }
        if let size = key.labelSize { return CGFloat(size) }  // 자판 데이터가 정한 크기 (천지인 28)
        guard key.isFunctionKey else {
            // 문장부호 키가 길게 눌려 ".com"을 보일 때 — 1.2폭 키에 들어가게 낮춘다
            return displayLabel.count > 1 ? 15 : 22
        }
        return key.event == .return && label != "⏎" ? 15 : 16
    }

    private var keyBackground: Color {
        let base = key.isFunctionKey ? theme.functionKeySurface : theme.characterKeySurface
        let pressedOpacity = key.isFunctionKey ? theme.functionKeyPressedOpacity : ResolvedTheme.keyPressedOpacity
        return looksPressed ? base.opacity(pressedOpacity) : base
    }

    /// **아이폰 문자 키 폭의 천장.** 아이폰은 가장 넓은 기기(440pt)에서도 문자 키가 38.9pt다
    /// (`(440 − 6 − 45) / 10`). 46pt를 넘는 문자 키는 아이패드뿐이므로, 이 값을 넘을 때만
    /// 미리보기를 키에 비례시킨다 — **아이폰은 어떤 기기·어떤 배율에서도 46 × 52 그대로다.**
    static let phoneKeyWidthCeiling: CGFloat = 46
    /// 아이폰에서의 미리보기 : 키 비율 (46 / 35.1 = 1.31, 52 / 48.75 = 1.07).
    /// 아이패드에서도 같은 비율을 재현해야 '확대'로 읽힌다.
    static let previewWidthRatio: CGFloat = 1.31
    static let previewHeightRatio: CGFloat = 1.07

    /// 눌린 키 위에 뜨는 확대 미리보기
    ///
    /// 크기가 상수(46 × 52)일 때 아이패드에서는 키(78 × 69)보다 **작아서**
    /// '확대 미리보기'가 아니라 작은 꼬리표로 보였다 (검증자 실측 REQ-5 — 폭 47% · 높이 28% 작다).
    /// 그래서 키 실측 크기에 아이폰과 같은 비율을 곱한다.
    /// 미리보기 상자 크기 — 키 실측 크기에서 낸다. 값을 테스트로 고정하려고 분리했다.
    static func previewSize(keySize: CGSize) -> CGSize {
        // 아이폰에서는 상수가 그대로 이긴다 (위 phoneKeyWidthCeiling 주석)
        guard keySize.width > phoneKeyWidthCeiling else { return CGSize(width: 46, height: 52) }
        return CGSize(
            // 천지인처럼 아주 넓은 키(140pt)에서 미리보기가 과하게 커지지 않게 증가폭도 묶는다
            width: min(keySize.width * previewWidthRatio, keySize.width + 30),
            height: keySize.height * previewHeightRatio
        )
    }

    /// 상자 크기·글자·세로 자리는 `KeyPreviewBubble` 한 곳 — 렌더 시험이 같은 뷰를 그린다.
    /// 이 오버레이는 원래부터 누를 때만 붙는다(`isShowingPreview` — 제품에서는 `press.isPressed`) — 위치를 재는 것도 상자 **안**의 `GeometryReader`라
    /// 키캡 표면·터치 층의 구조는 그대로다(누르는 도중 서브트리 불변).
    private var preview: some View {
        KeyPreviewBubble(label: displayLabel, keySize: keySize, theme: theme)
    }

    // MARK: - 누름 처리 — iOS 터치 층(`KeyTouchSurface`)과 macOS DragGesture가 같은 네 함수를 부른다

    /// 손가락이 닿았다 — 눌림 즉시 반응한다. 백스페이스는 누르는 순간 1회 + 길게 누르면 반복. 스페이스는 400ms 누르고 있으면
    /// 트랙패드 모드 — 그 전에 움직여도 취소하지 않는다(진입 시점까지의 이동은 버린다). 400ms 전에 떼면 그냥 스페이스.
    /// 판정(눌림·반복·무장·트랙패드·손 뗌·터치 잃음)은 `KeyCapPressState`가 한다 — 여기는 결과대로 부르기만 한다.
    /// 이미 눌려 있으면 아무것도 하지 않는다(DragGesture는 움직일 때마다 부른다).
    /// 받지 않는 누름(`acceptsPress` 거짓)은 상태에 「버린 누름」으로만 남고 아무 일도 하지 않는다 — 뷰 구조는 그대로(눌림 표시도 켜지 않는다).
    /// - Parameter location: 닿은 자리(창 좌표) — iOS 터치 층만 안다. macOS 시험 경로는 nil(자리를 모르면 거르지 않는다)
    /// - Returns: 이 누름이 살아 있나(받았나) — iOS 터치 층이 한영 키 누름을 시스템에 넘길지 정한다
    @discardableResult
    private func handleTouchDown(location: CGPoint? = nil) -> Bool {
        guard press.touchDown(accepted: acceptsPress?(location) ?? true) else { return press.isPressed }
        #if !os(iOS)
        touchGeneration &+= 1
        #endif
        onPress?()
        if key.event == .backspace {
            onEvent(.backspace)   // 누를 때 1회는 누름 세대를 보지 않는다 — 짧은 탭이 먹히지 않게
            Self.lastBackspaceHold &+= 1
            let hold = Self.lastBackspaceHold
            press.startRepeating(hold: hold)
            let wordPhaseAllowed = onBackspaceHoldBegan?(hold) ?? false
            startBackspaceRepeat(hold: hold, wordPhaseAllowed: wordPhaseAllowed)
        } else if key.event == .space, onCursorDrag != nil {
            startCursorModeTimer()
        } else if key.alternate != nil {
            startAlternateTimer()
        }
        return true
    }

    /// 누른 채 움직였다 — `translation`은 닿은 자리부터의 가로 이동량. 트랙패드 모드면 8pt마다 문자 1개 —
    /// 소비한 만큼만 누적해 잔여 이동을 다음으로 넘긴다
    private func handleTouchMove(translation: CGFloat) {
        latestTranslation = translation
        guard press.cursorMode else { return }
        let delta = translation - consumedTranslation
        let steps = Int((delta / Self.cursorStep).rounded(.towardZero))
        if steps != 0 {
            onCursorDrag?(steps)
            consumedTranslation += CGFloat(steps) * Self.cursorStep
        }
    }

    /// 손을 뗐다 — 트랙패드였으면 스페이스를 넣지 않고, ⌫는 누를 때 이미 지웠다. 길게 눌러 무장됐으면 대체 입력(","·".com").
    /// iOS는 누름이 살아 있을 때만 넣는다 — 키가 사라진 뒤 늦게 온 손 뗌은 버린다(`KeyCapPressState.releaseIfPressed`).
    /// `handledBySystem`: 이 누름을 시스템 키보드 목록이 판정했다(합친 한영 키) — 누름 상태만 정리하고 이벤트는 내지 않는다
    private func handleTouchUp(handledBySystem: Bool = false) {
        cancelPressTasks()
        endBackspaceHold()
        #if os(iOS)
        let release = press.releaseIfPressed(isBackspace: key.event == .backspace)
        #else
        let release = press.release(isBackspace: key.event == .backspace)
        #endif
        // 시스템에 넘긴 누름은 손 뗌에 자기 이벤트를 내지 않는다 — 짧은 탭의 한영 전환은 시스템 판정 뒤 VC가 낸다(이중 전환 방지).
        // 넘기지 않은 누름(빠른 연타의 둘째 — `InputModeListGate`)은 평범한 한영 키처럼 여기서 낸다
        guard !handledBySystem else { return }
        switch release {
        case .primary: onEvent(key.event)
        case .alternate: onEvent(key.alternate ?? key.event)
        case .none: break
        }
    }

    /// 이 키의 터치를 시스템 키보드 목록으로 넘기나
    private var routesToInputModeList: Bool {
        InputModeListRule.routes(key, handlerAvailable: inputModeList != nil)
    }

    /// 터치를 잃었다(시스템 취소·창에 붙은 인식기에 밀림) — 남은 누름을 **아무 입력 없이** 버린다(무장된 대체 입력도 넣지 않는다).
    /// ⌫ 누름은 큐에 들어간 박자보다 먼저, 동기로 끝낸다(반론 CW-02)
    private func handleTouchLost() {
        cancelPressTasks()
        endBackspaceHold()
        _ = press.touchLost()
    }

    #if os(iOS)
    private var touchHandlers: KeyTouchHandlers {
        KeyTouchHandlers(
            // 이동량 0도 함께 — DragGesture는 닿는 순간의 `onChanged`로 `latestTranslation`을 매 누름 새로 잡았다.
            // 빠뜨리면 앞 누름의 이동량이 남아 트랙패드 진입 기준(`consumedTranslation`)이 어긋난다
            began: { location in
                let live = handleTouchDown(location: location)
                handleTouchMove(translation: 0)
                return live
            },
            moved: { handleTouchMove(translation: $0) },
            ended: { handleTouchUp(handledBySystem: $0) },
            lost: { handleTouchLost() },
            inputModeList: routesToInputModeList ? inputModeList : nil
        )
    }
    #else
    /// [macOS — 시험·렌더 전용 경로] 눌림 즉시 반응해야 하므로 DragGesture(minimumDistance: 0). 처음 `onChanged`가 닿음,
    /// 이후는 움직임이다(`handleTouchDown`은 이미 눌려 있으면 아무것도 안 한다)
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                handleTouchDown()
                handleTouchMove(translation: value.translation.width)
            }
            .onEnded { _ in handleTouchUp() }
    }

    /// 터치가 끝난 뒤 누름 상태 정리 — **한 박자 미뤄** 손 뗌(`onEnded`)이 먼저 처리되게 한다. 정상 손 뗌이면 그때 이미
    /// 처음 상태라 `touchLost()`가 아무것도 안 한다(이중 정리 무해 — 탭을 먼저 지워 버리는 순서가 생기지 않는다).
    /// 시스템 취소면 남은 누름을 **아무 입력 없이** 버린다(무장된 대체 입력도 넣지 않는다). 그사이 새 누름이 시작됐으면 건드리지 않는다
    private func scheduleTouchLostCleanup() {
        let generation = touchGeneration
        Task { @MainActor in
            guard generation == touchGeneration, press.touchLost() else { return }
            cancelPressTasks()
        }
    }
    #endif

    /// 누름에 딸린 Task(⌫ 반복·대체 입력 타이머·트랙패드 타이머)를 모두 끊는다 — 여러 번 불러도 무해
    private func cancelPressTasks() {
        repeatTask?.cancel()
        repeatTask = nil
        cursorModeTask?.cancel()
        cursorModeTask = nil
        alternateTask?.cancel()
        alternateTask = nil
    }

    /// 길게 누르기 — 450ms 뒤 대체 입력으로 무장한다. 표면 라벨이 바뀌고 키 피드백이 1회 난다.
    /// 누르고 있을 때만 무장한다 — 취소·손 뗌 뒤 늦게 깬 타이머는 아무것도 안 한다(`armAlternate`)
    private func startAlternateTimer() {
        alternateTask = Task {
            try? await Task.sleep(for: Self.alternateDelay)
            guard !Task.isCancelled, press.armAlternate() else { return }
            onPress?()
        }
    }

    /// ⌫ 반복 — 시간표(`BackspaceRepeatSchedule`)대로 글자 박자(80ms) → 2.30초 닻 → 2.6초부터 0.35초 단어 박자.
    /// 글자 박자는 현행처럼 여기서 피드백을 내고, 닻·단어 박자는 지웠는지를 아는 VC가 낸다
    private func startBackspaceRepeat(hold: UInt64, wordPhaseAllowed: Bool) {
        repeatTask = Task {
            await BackspaceRepeatDriver.run(clock: ContinuousClock(), wordPhaseAllowed: wordPhaseAllowed,
                                            tickAllowed: { press.repeatTickAllowed }) { phase in
                switch phase {
                case .character:
                    onPress?()
                    if let onBackspaceTick { onBackspaceTick(hold, .character) } else { onEvent(.backspace) }
                case .anchor, .word:
                    onBackspaceTick?(hold, phase)
                }
            }
        }
    }

    /// 이 터치의 ⌫ 누름을 끝낸다 — 동기. 여러 번 불러도 무해(VC는 살아 있는 H와 같을 때만 끝낸다)
    private func endBackspaceHold() {
        guard let hold = press.backspaceHold else { return }
        onBackspaceHoldEnded?(hold)
    }

    private func startCursorModeTimer() {
        cursorModeTask = Task {
            try? await Task.sleep(for: Self.cursorModeDelay)
            guard !Task.isCancelled, press.enterCursorMode() else { return }   // 누르고 있을 때만 진입
            consumedTranslation = latestTranslation  // 진입 시점까지의 흔들림은 버린다
            onPress?()  // 진입 피드백 (진동·클릭)
        }
    }

    /// VoiceOver 이름·힌트 — 표는 `KeyCapAccessibility` 한 곳(테스트가 고정한다)
    private var accessibilityName: String { KeyCapAccessibility.name(for: key, label: label) }
}


/// 확대 미리보기 대상 — **글자를 내는 키**(문자 면이거나 이벤트가 글자) 중 스페이스가 아닌 것.
///
/// 1.4.0까지는 「기능 면이면 없음」이었다. 나랏글 획추가·쌍자음이 **기능 면이면서 글자 이벤트**를 내는 첫 키라 넓혔다
/// (설계 `naratgeul.md` 1-5절). 기존 자판에는 그런 키가 없어 대상이 그대로다 — `NaratgeulKeyCapTests`가 전 조합으로 지킨다.
/// secure 입력란에서 끄는 것은 조립 지점이 `showsPreview`로 한다(여기서 보지 않는다).
enum KeyCapPreviewRule {
    static func isPreviewable(_ key: LayoutDefinition.Key) -> Bool {
        guard key.event != .space else { return false }
        if case .character = key.event { return true }
        return !key.isFunctionKey
    }
}

/// 키캡의 VoiceOver 대체 동작 — 길게 누르기(`Key.alternate`)를 **로터 「동작」**으로 연다.
///
/// 길게 누르기는 450ms 무장 제스처라 VoiceOver 사용자가 쓰기 어렵다(「두 번 탭 후 누르고 있기」가 통과하는지도
/// 실기 미확인). 그래서 키패드형 페이지 키의 「이전 페이지」가 VoiceOver에서 **닿지 않았다**.
///
/// ## 범위 — 어느 키에 붙이나
///
/// | 키 | 붙이나 | 근거 |
/// |---|---|---|
/// | 키패드 **페이지 키**(`keypadPagePrevious`) | **붙인다** | 「이전」은 이 키 말고 갈 길이 없다(다음으로 세 번 돌 수는 있다) |
/// | 스페이스 옆 **문장부호 키**(`punct` — `,`·`.com`·`#`) | **붙인다** | 한 자판에 **하나뿐**이고, 문자 자판을 떠나지 않고 `,`를 얻는 유일한 길이다 |
/// | 문자 키의 **길게 누르기 기호**(`[`·`#`·`@` … 26개 남짓) | **붙이지 않는다** | 전부 「123」 기호 자판에 있다(길게 누르기는 지름길일 뿐). 붙이면 VoiceOver가 **글자 키에 초점이 갈 때마다** 「동작 사용 가능」을 덧붙여 읽어 타이핑 흐름이 시끄러워진다 |
///
/// 판정은 여기 한 곳이다 — `KeyCapAccessibilityTests`가 고정한다.
enum KeyCapAccessibility {

    /// VoiceOver가 읽는 키 이름. `label`은 **지금 보이는** 라벨(시프트 반영)이다.
    ///
    /// - 문자 복귀 키(`.symbols`) — 키패드형은 돌아갈 모드를 라벨로 보여 주므로(「가」/「ABC」, 2026-09-28 개정)
    ///   **둘 다 「문자 자판」**이다. 문자 자판의 「123」만 「기호」.
    /// - 연타 키(`.multiTap`) — 라벨 `.,*/`·`-+`를 그대로 읽으면 기호 낭독 설정에 따라 들쭉날쭉하다. 글자마다 이름을 붙여
    ///   **연타 순서대로** 「마침표 쉼표 별표 슬래시」·「하이픈 더하기」로 읽는다. 이름은 **애플 VoiceOver가 그 글자를 읽는 말** 그대로다
    ///   (macOS `ScreenReader.framework` 음성 출력 표 `SCROutputSpeechComponent.loctable` ko: `+` 더하기 · `-`(U+002D) 하이픈 ·
    ///   `*` 별표 — 「빼기」는 U+2212 마이너스 기호의 이름이고 이 키는 U+002D를 넣는다). 입력 뒤 되읽는 말과 같아야 헷갈리지 않는다.
    static func name(for key: LayoutDefinition.Key, label: String) -> String {
        switch key.event {
        case .backspace: "지우기"
        case .space: "스페이스"
        case .return: key.symbol == "checkmark" ? "완료" : (label == "⏎" ? "리턴" : label)
        case .shift: "시프트"
        case .toggleLanguage: key.id == "globe" ? "다음 키보드" : "한영 전환"
        case .symbols: (label == "ABC" || label == "가") ? "문자 자판" : "기호"
        case .symbolsAlternate: label == "123" ? "기호 첫 페이지" : "기호 더보기"
        case .advance: "이동"
        case .keypadPageNext: "다음 페이지"
        case .keypadPagePrevious: "이전 페이지"
        case .multiTap(let characters): characters.map { spokenNames[$0] ?? $0 }.joined(separator: " ")
        case .character: spokenCharacterNames[key.id] ?? label
        case .spacer: ""
        }
    }

    /// 라벨을 그대로 읽으면 안 되는 글자 키 — **키 id로만** 찾는다(다른 자판의 같은 글자 키는 라벨 그대로).
    /// 나랏글 두 글자 모음 키는 「ㅏㅓ」를 「아, 어」로, 반폭 쉼표 키는 「쉼표」로(설계 `naratgeul.md` 1-5절)
    private static let spokenCharacterNames: [String: String] = [
        LayoutDefinition.naratgeulAEOID: "아, 어",
        LayoutDefinition.naratgeulOUID: "오, 우",
        LayoutDefinition.naratgeulCommaID: "쉼표"
    ]

    /// VoiceOver 힌트 — 연타 키에만. VoiceOver로는 연타(0.8초 안에 두 번 탭)가 어렵다는 것까지 알린다 —
    /// 연타 키의 기호는 전부 페이지 키 한 번 너머 기호 1페이지(2/4)에도 있다(`LayoutDefinitionTests`가 고정).
    /// 키마다 글자 수가 달라(`.,*/` 넷, `-+` 둘) 개수는 말하지 않는다.
    static func hint(for key: LayoutDefinition.Key) -> String? {
        guard case .multiTap = key.event else { return nil }
        return "빠르게 다시 누를 때마다 다음 기호로 바뀜. 이 기호들은 다음 페이지에도 있음"
    }

    /// 키보드 목록을 여는 한영 키의 로터 동작 이름 — 애플 지구본 키의 VoiceOver 이름과 같은 말
    static let nextKeyboardActionName = "다음 키보드"

    private static let spokenNames: [String: String] = [
        ".": "마침표", ",": "쉼표", "*": "별표", "/": "슬래시", "+": "더하기", "-": "하이픈"
    ]

    struct AlternateAction: Equatable {
        /// 로터에 보이는 이름
        let name: String
        let event: KeyEvent
    }

    static func alternateAction(for key: LayoutDefinition.Key) -> AlternateAction? {
        guard let alternate = key.alternate else { return nil }
        switch alternate {
        case .keypadPagePrevious:
            return AlternateAction(name: "이전 페이지", event: alternate)
        case .keypadPageNext:
            return AlternateAction(name: "다음 페이지", event: alternate)
        case .character(let text):
            // 문자 키 기호는 제외 — 위 표. 문장부호 키 하나만.
            guard key.id == "punct" else { return nil }
            return AlternateAction(name: "\(text) 입력", event: alternate)
        default:
            return nil
        }
    }
}
