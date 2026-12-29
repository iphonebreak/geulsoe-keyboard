import SwiftUI
import KeyboardCore
import TadakDomain

/// 키보드 익스텐션의 SwiftUI 루트. 툴바 + 자판.
///
/// 조립 지점(KeyboardViewController)이 상태와 이벤트 핸들러를 주입한다 —
/// 이 뷰는 TadakData를 모른다 (의존성 규칙).
public struct KeyboardRootView: View {

    /// 툴바 높이. 조립 지점의 총 높이 계산과 공유한다.
    /// 44 → 52(도구 버튼이 좁고 낮다, 2026-09-02) → 46(52는 너무 높다, 2026-09-03) — 사용자 피드백 순.
    public static let toolbarHeight: CGFloat = 46
    /// 툴바 줄 좌우 여백. 두 페이지 넘김 행은 이 여백까지 넓혀 그리고 페이지 안쪽에 같은 여백을 다시 준다
    /// — 가장자리 그림자가 화면 끝에 닿고, 도구 배치는 한 페이지 줄과 같다(`ToolPagesRow`).
    static let toolbarHorizontalPadding: CGFloat = 10

    /// 이 자판 배열에서 자판 영역(자판·이모지·클립보드·툴바)이 가질 수 있는 최대 폭.
    /// 넘으면 가운데 정렬하고 좌우는 배경색으로 둔다. 규칙과 근거는 `KeyboardMetrics`에 있다.
    ///
    /// **idiom이 아니라 폭 규칙이다** — KeyboardUI는 아이패드를 모른다(의존성 규칙).
    /// 아이폰 폭(320~440pt)은 모든 자판의 상한 아래라 아이폰에는 아무 영향이 없다.
    /// 아이패드는 조립 지점이 `fillsAvailableWidth`를 켜 상한을 푼다(v1.5.0 A1 — 좌우 여백 없이 꽉 채운다. 숫자 패드만 상한 그대로 — `KeyboardMetrics.fillMinimumUnits`).
    /// **조립 지점의 높이 계산이 같은 값을 되짚으므로 둘이 갈라지면 종횡비가 어긋난다.**
    /// 키패드를 한쪽에 붙였으면 툴바·패널은 화면 폭 그대로다(PDR `wide-screen-keypad.md` 4-2 — 듀오처럼 꽉 채우기가 꺼진 넓은 화면 포함).
    /// 이때는 숫자 패드도 화면 폭이다 — 숫자 패드를 채우지 않는 규칙(`fillMinimumUnits`)은 꽉 채우기에만 건다(키패드 자체는 한쪽 폭).
    private var areaMaxWidth: CGFloat {
        if state.keypadPlacement.keypadWidth != nil { return .infinity }
        return KeyboardMetrics.areaMaxWidth(units: state.layout.referenceUnits, fills: state.fillsAvailableWidth)
    }

    private let state: KeyboardViewState
    private let onEvent: (KeyEvent) -> Void
    private let onSnippetTap: ((SnippetSuggestion) -> Void)?
    private let onWordTap: ((WordSuggestionCandidate) -> Void)?
    private let onPasteboardCodeTap: (() -> Void)?
    private let onToolTap: ((ToolbarTool) -> Void)?
    private let onCursorMove: ((Int) -> Void)?
    private let onEmojiTap: ((String) -> Void)?
    private let onKeyPress: (() -> Void)?
    private let onClipboardEntryTap: ((String) -> Void)?
    private let onClipboardEntryDelete: ((String) -> Void)?
    private let onClipboardClear: (() -> Void)?
    private let onCursorDrag: ((Int) -> Void)?
    private let onDismissSuggestions: (() -> Void)?
    private let onBibleBadgeTap: (() -> Void)?
    private let onBibleRowTap: ((BibleSearchRow) -> Void)?
    private let onBibleWordAction: ((SearchWordAction) -> Void)?
    private let onSnippetArm: ((SnippetSuggestion) -> Bool)?
    private let onSnippetCandidatesOpen: ((SnippetSuggestion) -> Void)?
    private let onSnippetCandidateTap: ((SnippetCandidate) -> Void)?
    private let onSnippetCandidatesClose: (() -> Void)?
    private let onEmojiChipArm: ((WordSuggestionCandidate) -> Bool)?
    private let onEmojiAlternativesOpen: ((WordSuggestionCandidate) -> Void)?
    private let onEmojiAlternativeTap: ((String) -> Void)?
    private let onEmojiAlternativesClose: (() -> Void)?
    private let onSnippetSearchRowTap: ((SnippetSearchItemID) -> Void)?
    private let onSnippetSearchSelect: ((SnippetSearchScope, SearchPanelInput) -> Void)?
    private let onSnippetSearchWordAction: ((SearchWordAction) -> Void)?
    private let onSnippetSearchClose: (() -> Void)?
    private let onBackspaceHoldBegan: ((UInt64) -> Bool)?
    private let onBackspaceHoldEnded: ((UInt64) -> Void)?
    private let onBackspaceTick: ((UInt64, BackspaceRepeatPhase) -> Void)?
    private let onPanelTap: (() -> Void)?
    private let acceptsKeyPress: ((CGPoint?) -> Bool)?
    private let inputModeSwitchButton: ((Color) -> AnyView)?
    /// 한영 키에 지구본을 합친 배열에서 한영 키의 터치를 시스템 키보드 목록으로 넘기는 통로 — iOS 조립 지점만 만든다
    private let inputModeListHandler: InputModeListHandler?

    /// **상자를 전부 채우고 내용은 하단 정렬한다** (14차 H1, 기본 `false` = 기존 동작).
    ///
    /// 조립 지점이 SwiftUI 호스트를 입력 뷰 **전체**에 붙일 때 켠다. 시스템이 등장 직전 입력 뷰를
    /// 과대한 높이(실기 852pt)로 잡는 구간에, 기존의 "하단 고정 높이" 방식은 **위쪽이 빈 채**로 남아
    /// 그 자리에 시스템 반투명 백드롭이 비친다 — 그것이 사용자가 보는 판이라는 것이 H1이다.
    ///
    /// 켜면 루트가 상자 높이를 전부 차지하고 **내용(툴바+자판)은 `Spacer`로 아래에 붙는다.**
    /// 과거 실패 기록("위아래로 늘려 붙이면 자판이 가운데 정렬돼 화면 절반을 덮었다 튀어 내려온다")은
    /// **가운데 정렬** 때문이었다 — 여기서는 정렬을 `.bottom`으로 못박아 그 실패를 피한다.
    /// 자판 자체의 크기는 `state.keyboardHeight` 고정이라 **키 크기·배열은 바뀌지 않는다.**
    private let fillsContainer: Bool

    /// **상자 위쪽을 칠하지 않는다** (16차, 기본 `false` = 기존 동작).
    ///
    /// `fillsContainer`는 상자 **전체**를 테마 색으로 칠했다. 그런데 시스템이 입력 뷰를 과대하게
    /// 잡는 구간에는 그 칠이 곧 **화면을 덮는 단색 판**이 된다(검증자 실측: 852pt 중 555pt가 단색).
    /// 켜면 배경을 **내용(툴바+자판) 뒤에만** 칠하고 그 위는 **투명하게** 둔다 —
    /// 그 자리에는 시스템 키보드 백드롭이 그려진다(그것이 정상 등장의 모습이다).
    private let transparentAbove: Bool

    @Environment(\.colorScheme) private var colorScheme

    /// - Parameters:
    ///   - inputModeSwitchButton: `needsInputModeSwitchKey`가 참일 때
    ///     지구본 자리에 들어갈 UIKit 버튼 래퍼. 그림 색(키 글자색)을 받아 조립 지점이 만들어 준다.
    ///   - onSnippetTap: 툴바 채움글 칩을 탭했을 때. nil이면 칩을 그리지 않는다.
    ///   - onWordTap: 추천단어 후보(단어 칩·이모지 칩)를 탭했을 때. nil이면 후보를 그리지 않는다.
    ///   - onPasteboardCodeTap: 인증번호 붙여넣기 칩을 탭했을 때. nil이면 칩을 그리지 않는다.
    ///   - onToolTap: 툴바 도구(내리기·클립보드·이모지)를 탭했을 때. nil이면 도구 행을 그리지 않는다.
    ///   - onClipboardEntryTap/Delete/Clear: 클립보드 기록 패널 항목 삽입·삭제·모두 지우기.
    ///   - onCursorDrag: 스페이스 트랙패드 모드의 문자 단위 커서 이동 (진동 없이 연속 호출된다).
    ///   - onDismissSuggestions: 후보 행 맨 오른쪽 ✕ — 후보를 내리고 도구 행으로 돌아간다.
    ///   - onBibleBadgeTap: 툴바 성경 배지 — 검색 패널(화면 2)을 연다.
    ///   - onBibleRowTap: 검색 패널의 구절 행 — 기존 채움글 삽입 경로로 넣는다.
    ///   - onSnippetArm: 채움글 칩을 450ms 눌렀을 때 — 무장해도 되나(U7). 넘어온 값은 **누른 칩**이다(퇴장 중 옛 칩일 수 있다).
    ///     조립 지점은 그 칩의 trigger가 지금 칩과 같은지 + `SnippetCandidateGate.canArm(chip: 지금 칩, tail:)`로 대답한다.
    ///     true면 칩이 점선을 켜고 `onKeyPress`로 피드백 1회를 낸다(조립 지점이 따로 내지 않는다). nil이면 길게 누르기 없음.
    ///   - onSnippetCandidatesOpen: 무장한 칩에서 손을 뗐을 때·VoiceOver 「다른 후보 보기」 — 후보 패널을 연다(조립 지점이 다시 판정).
    ///   - onSnippetCandidateTap: 후보 패널의 행 — 조립 지점이 꼬리 정합 뒤 `insertSnippet`으로 넣는다(③).
    ///   - onSnippetCandidatesClose: 후보 패널 「돌아가기」 — 패널만 닫는다.
    ///   - onEmojiChipArm: 이모지 칩(혼합·전용 어느 쪽이든)을 450ms 눌렀을 때 — 무장해도 되나(v1.5.0, PDR `emoji-chip-alternatives.md`).
    ///     넘어온 값은 **누른 칩**이다. 조립 지점은 `EmojiAlternativesGate.canArm`으로 대답한다. nil이면 이모지 칩은 지금처럼 `Button`.
    ///   - onEmojiAlternativesOpen: 무장 순간·VoiceOver 「다른 이모지 고르기」 — 고르는 패널을 연다(조립 지점이 다시 판정).
    ///   - onEmojiAlternativeTap: 고르는 패널의 칸 — 조립 지점이 꼬리 정합 뒤 칩 탭과 같은 `replaceCurrentWord`로 넣는다.
    ///   - onEmojiAlternativesClose: 고르는 패널 「돌아가기」 — 패널만 닫는다.
    ///   - onSnippetSearchRowTap/Select/Word/Close: 채움글 찾기 판의 줄·고르기 칩·낱말 칩(번호, 2026-12-22 — 옛 다시 찾기 칩)·「돌아가기」. 하나라도 nil이면 판을 그리지 않는다.
    ///   - onCursorMove: 커서 이동 도구(◀ -1 / ▶ +1).
    ///   - onEmojiTap: 이모지 그리드에서 이모지를 골랐을 때.
    ///   - onKeyPress: 자판 키 터치다운(⌫ 글자 반복 포함) — 클릭음·진동 재생 시점. ⌫ 닻·단어 박자의 피드백은 조립 지점이 결과를 보고 낸다.
    ///   - onBackspaceHoldBegan: ⌫ 터치다운(동기) — 누름 세대를 받고 단어 단계 허용 여부를 돌려준다(PDR `backspace-word-acceleration.md`).
    ///   - onBackspaceHoldEnded: ⌫ 누름 끝(동기) — 손 뗌·터치 잃음·사라짐.
    ///   - onBackspaceTick: ⌫ 반복 박자(글자·닻·단어). nil이면 현행 글자 반복만.
    ///   - onPanelTap: 자판 자리를 덮는 판 안을 손가락으로 눌러 판이 닫힐 수 있는 누름(줄·칸·돌아가기) — **동기로**, 그 콜백보다 먼저 부른다
    ///     (v1.6.0, PDR `key-after-panel-tap.md` 2절 '건다'만 — 툴바 도구·배지·✕는 부르지 않는다. 돌아가기 셋은 툴바와 같은 콜백이라 여기서만 가른다).
    ///   - acceptsKeyPress: 자판 키가 닿을 때(동기) 그 누름을 받는지 — 인자는 닿은 자리(창 좌표, 모르면 nil). 거짓이면 그 누름 전체를 버린다
    ///     (판을 닫은 누름의 둘째, `PanelTapKeyGuard`). nil이면 늘 받는다.
    ///   - fillsContainer: 상자를 전부 채우고 내용을 **하단 정렬**한다 (14차 H1). 기본 `false` = 기존 동작.
    ///   - transparentAbove: 배경을 **내용 뒤에만** 칠하고 그 위는 투명하게 둔다 (16차). 기본 `false` = 기존 동작.
    public init(
        state: KeyboardViewState,
        inputModeSwitchButton: ((Color) -> AnyView)? = nil,
        inputModeListHandler: InputModeListHandler? = nil,
        onEvent: @escaping (KeyEvent) -> Void,
        onSnippetTap: ((SnippetSuggestion) -> Void)? = nil,
        onWordTap: ((WordSuggestionCandidate) -> Void)? = nil,
        onPasteboardCodeTap: (() -> Void)? = nil,
        onToolTap: ((ToolbarTool) -> Void)? = nil,
        onCursorMove: ((Int) -> Void)? = nil,
        onEmojiTap: ((String) -> Void)? = nil,
        onKeyPress: (() -> Void)? = nil,
        onClipboardEntryTap: ((String) -> Void)? = nil,
        onClipboardEntryDelete: ((String) -> Void)? = nil,
        onClipboardClear: (() -> Void)? = nil,
        onCursorDrag: ((Int) -> Void)? = nil,
        onDismissSuggestions: (() -> Void)? = nil,
        onBibleBadgeTap: (() -> Void)? = nil,
        onBibleRowTap: ((BibleSearchRow) -> Void)? = nil,
        onBibleWordAction: ((SearchWordAction) -> Void)? = nil,
        onSnippetArm: ((SnippetSuggestion) -> Bool)? = nil,
        onSnippetCandidatesOpen: ((SnippetSuggestion) -> Void)? = nil,
        onSnippetCandidateTap: ((SnippetCandidate) -> Void)? = nil,
        onSnippetCandidatesClose: (() -> Void)? = nil,
        onEmojiChipArm: ((WordSuggestionCandidate) -> Bool)? = nil,
        onEmojiAlternativesOpen: ((WordSuggestionCandidate) -> Void)? = nil,
        onEmojiAlternativeTap: ((String) -> Void)? = nil,
        onEmojiAlternativesClose: (() -> Void)? = nil,
        onSnippetSearchRowTap: ((SnippetSearchItemID) -> Void)? = nil,
        onSnippetSearchSelect: ((SnippetSearchScope, SearchPanelInput) -> Void)? = nil,
        onSnippetSearchWordAction: ((SearchWordAction) -> Void)? = nil,
        onSnippetSearchClose: (() -> Void)? = nil,
        onBackspaceHoldBegan: ((UInt64) -> Bool)? = nil,
        onBackspaceHoldEnded: ((UInt64) -> Void)? = nil,
        onBackspaceTick: ((UInt64, BackspaceRepeatPhase) -> Void)? = nil,
        onPanelTap: (() -> Void)? = nil,
        acceptsKeyPress: ((CGPoint?) -> Bool)? = nil,
        fillsContainer: Bool = false,
        transparentAbove: Bool = false
    ) {
        self.state = state
        self.inputModeSwitchButton = inputModeSwitchButton
        self.inputModeListHandler = inputModeListHandler
        self.onEvent = onEvent
        self.onSnippetTap = onSnippetTap
        self.onWordTap = onWordTap
        self.onPasteboardCodeTap = onPasteboardCodeTap
        self.onToolTap = onToolTap
        self.onCursorMove = onCursorMove
        self.onEmojiTap = onEmojiTap
        self.onKeyPress = onKeyPress
        self.onClipboardEntryTap = onClipboardEntryTap
        self.onClipboardEntryDelete = onClipboardEntryDelete
        self.onClipboardClear = onClipboardClear
        self.onCursorDrag = onCursorDrag
        self.onDismissSuggestions = onDismissSuggestions
        self.onBibleBadgeTap = onBibleBadgeTap
        self.onBibleRowTap = onBibleRowTap
        self.onBibleWordAction = onBibleWordAction
        self.onSnippetArm = onSnippetArm
        self.onSnippetCandidatesOpen = onSnippetCandidatesOpen
        self.onSnippetCandidateTap = onSnippetCandidateTap
        self.onSnippetCandidatesClose = onSnippetCandidatesClose
        self.onEmojiChipArm = onEmojiChipArm
        self.onEmojiAlternativesOpen = onEmojiAlternativesOpen
        self.onEmojiAlternativeTap = onEmojiAlternativeTap
        self.onEmojiAlternativesClose = onEmojiAlternativesClose
        self.onSnippetSearchRowTap = onSnippetSearchRowTap
        self.onSnippetSearchSelect = onSnippetSearchSelect
        self.onSnippetSearchWordAction = onSnippetSearchWordAction
        self.onSnippetSearchClose = onSnippetSearchClose
        self.onBackspaceHoldBegan = onBackspaceHoldBegan
        self.onBackspaceHoldEnded = onBackspaceHoldEnded
        self.onBackspaceTick = onBackspaceTick
        self.onPanelTap = onPanelTap
        self.acceptsKeyPress = acceptsKeyPress
        self.fillsContainer = fillsContainer
        self.transparentAbove = transparentAbove
    }

    private var theme: ResolvedTheme {
        ResolvedTheme(spec: state.themeSpec, appearance: state.appearance, systemColorScheme: colorScheme,
                      paintsBackground: state.backdrop.isPainted)
    }

    public var body: some View {
        rootBody
            // 확대 미리보기가 키 위에 남은 공간을 재는 좌표 공간(`KeyPreviewPlacement`) — 루트 윗변 = 키보드 뷰 위 경계다.
            // 수식어 하나라 구조를 바꾸지 않는다
            .coordinateSpace(.named(KeyPreviewPlacement.rootSpace))
    }

    @ViewBuilder
    private var rootBody: some View {
        let theme = self.theme
        if fillsContainer {
            // **H1 — 상자를 전부 채우고 내용은 아래로.**
            // `Spacer`가 남는 높이를 전부 먹고, 내용은 제 높이 그대로 하단에 붙는다.
            // `alignment: .bottom`까지 못박아 과대 상자에서도 가운데로 뜨지 않게 한다.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                // **16차** — 칠은 여기(내용 뒤)까지다. 위쪽은 아래 `.background`가 정한다.
                content(theme: theme)
                    .modifier(KeyboardBackdropPaint(backdrop: state.backdrop, color: theme.keyboardBackground))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            // `transparentAbove`면 상자 위쪽은 **투명** — 그 자리에 시스템 백드롭이 그려진다.
            // 아니면 14차처럼 상자 전체를 테마 색으로 칠한다.
            .background(transparentAbove ? Color.clear : theme.keyboardBackground)
        } else {
            content(theme: theme)
                .modifier(KeyboardBackdropPaint(backdrop: state.backdrop, color: theme.keyboardBackground))
        }
    }

    /// 툴바 + 자판/패널. 자기 높이는 내용이 정한다(`toolbarHeight` + `state.keyboardHeight` + 여백).
    @ViewBuilder
    private func content(theme: ResolvedTheme) -> some View {
        VStack(spacing: 0) {
            SuggestionToolbar(
                state: state,
                theme: theme,
                onSnippetTap: onSnippetTap,
                onWordTap: onWordTap,
                onPasteboardCodeTap: onPasteboardCodeTap,
                onToolTap: onToolTap,
                onCursorMove: onCursorMove,
                onDismissSuggestions: onDismissSuggestions,
                onBibleBadgeTap: onBibleBadgeTap,
                onSnippetArm: onSnippetArm,
                onSnippetCandidatesOpen: onSnippetCandidatesOpen,
                onKeyPress: onKeyPress,
                onEmojiChipArm: onEmojiChipArm,
                onEmojiAlternativesOpen: onEmojiAlternativesOpen
            )
            // 툴바도 자판과 같은 폭 안에 둔다. 자판만 좁히면 도구 아이콘 4개가 여전히 전폭에
            // 균등 분배돼 **자판 밖으로 삐져나온다.** 가로 아이패드에서는 커서 ◀▶ 사이가
            // 306pt(약 8cm)까지 벌어져 한 글자 고치는 데 손이 화면을 가로질렀다
            // (검증자 실측 REQ-4).
            .frame(maxWidth: areaMaxWidth)
            // 패널은 한 번에 하나 — 조립 지점이 다른 패널을 `false`로 닫고 연다. 후보 패널(U7)을 맨 앞에 둔다(지시서 2절 ②-5)
            if state.showsSnippetCandidatesPanel, let onSnippetCandidateTap, let onSnippetCandidatesClose {
                SnippetCandidatesPanelView(
                    candidates: state.snippetCandidates,
                    theme: theme,
                    onRowTap: panelTap(onSnippetCandidateTap),
                    onClose: panelTap(onSnippetCandidatesClose)
                )
                .frame(height: state.keyboardHeight)
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .frame(maxWidth: areaMaxWidth)
            } else if let panel = state.emojiAlternatives, let onEmojiAlternativeTap, let onEmojiAlternativesClose {
                // v1.5.0 — 이모지 칩 고르는 패널. 채움글 후보 패널과 동시에 열리지 않는다(조립 지점이 닫고 연다)
                EmojiAlternativesPanelView(
                    panel: panel,
                    theme: theme,
                    onCellTap: panelTap(onEmojiAlternativeTap),
                    onClose: panelTap(onEmojiAlternativesClose)
                )
                .frame(height: state.keyboardHeight)
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .frame(maxWidth: areaMaxWidth)
            } else if state.showsBibleSearchPanel, let onBibleRowTap, let onBibleBadgeTap {
                BibleSearchPanelView(
                    query: state.bibleSearchQuery,
                    rows: state.bibleSearchRows,
                    content: state.bibleSearchPanelContent,
                    wordChips: state.bibleSearchWordChips,
                    theme: theme,
                    onRowTap: panelTap(onBibleRowTap),
                    onWordAction: onBibleWordAction ?? { _ in },
                    onClose: panelTap(onBibleBadgeTap)   // 토글 — 조립 지점이 패널을 닫는다(툴바 배지와 같은 콜백 — 판 안 누름은 여기서만 가른다)
                )
                .frame(height: state.keyboardHeight)
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .frame(maxWidth: areaMaxWidth)
            } else if let panel = state.snippetSearchPanel, let onSnippetSearchRowTap, let onSnippetSearchSelect,
                      let onSnippetSearchWordAction, let onSnippetSearchClose {
                SnippetSearchPanelView(
                    panel: panel,
                    theme: theme,
                    onRowTap: panelTap(onSnippetSearchRowTap),
                    onSelect: onSnippetSearchSelect,
                    onWordAction: onSnippetSearchWordAction,
                    onClose: panelTap(onSnippetSearchClose)
                )
                .frame(height: state.keyboardHeight)
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .frame(maxWidth: areaMaxWidth)
            } else if state.showsClipboardPanel, let onClipboardEntryTap, let onToolTap {
                ClipboardPanelView(
                    kind: state.clipboardPanelKind,
                    entries: state.clipboardEntries,
                    historyEnabled: state.clipboardHistoryEnabled,
                    theme: theme,
                    onEntryTap: panelTap(onClipboardEntryTap),
                    onEntryDelete: { onClipboardEntryDelete?($0) },
                    onClearAll: { onClipboardClear?() },
                    onClose: panelTap { onToolTap(.clipboard) }  // 토글 — 조립 지점이 패널을 닫는다(툴바 도구와 같은 콜백 — 판 안 누름은 여기서만 가른다)
                )
                .frame(height: state.keyboardHeight)
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .frame(maxWidth: areaMaxWidth)
            } else if state.showsEmojiPanel, let onEmojiTap, let onToolTap {
                EmojiGridView(
                    recommendedEmojis: state.recommendedEmojis,
                    recentEmojis: state.recentEmojis,
                    recentEmojisEnabled: state.recentEmojisEnabled,
                    theme: theme,
                    onEmojiTap: onEmojiTap,
                    onBackspace: { onEvent(.backspace) },
                    onClose: panelTap { onToolTap(.emoji) }  // 토글 — 조립 지점이 패널을 닫는다(툴바 도구와 같은 콜백 — 판 안 누름은 여기서만 가른다)
                )
                .frame(height: state.keyboardHeight)
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .frame(maxWidth: areaMaxWidth)
            } else {
                keypadRow(theme: theme)
                    .frame(maxWidth: areaMaxWidth)
            }
        }
        // 패널 ScrollView 위쪽의 그림자 같은 흐림을 없앤다 — 툴바·패널 전부에 한 번에 건다(`ScrollEdgeEffectSuppression`)
        .modifier(ScrollEdgeEffectSuppression())
    }

    /// 자판 한 줄 — 넓게면 지금 모습, 한쪽이면 키패드만 `keypadWidth`로 붙이고 반대쪽에 빈자리(v1.5.0 W·P),
    /// 가운데(넓은 화면)면 키패드만 `keypadWidth`로 가운데에 두고 양쪽에 빈자리(14절 R2 — 양쪽 빈자리가 같은 폭으로 나눠 가운데로 모은다).
    /// 빈자리는 **비어 있다** — 버튼이 없고 눌러도 아무 일 없다(2026-12-12 빈자리 버튼 삭제, PDR 15절). 위치는 툴바 도구로만 바꾼다.
    ///
    /// **키패드는 언제나 가운데 자식이다** — 빈자리는 앞뒤의 `if`로만 생기고 사라진다. 그래서 위치가 바뀌어도
    /// `KeyboardLayoutView`의 구조적 정체성이 그대로이고(폭만 바뀐다) 키캡 서브트리를 갈아끼우지 않는다(CLAUDE.md 하드 룰).
    @ViewBuilder
    private func keypadRow(theme: ResolvedTheme) -> some View {
        let placement = state.keypadPlacement
        let keypadWidth = placement.keypadWidth.map { CGFloat($0) }
        let sideHeight = state.keyboardHeight + KeyboardMetrics.bottomPadding
        // 빈자리가 생기는 쪽 — 왼쪽 붙임이면 오른쪽, 오른쪽 붙임이면 왼쪽, 가운데(작은 키패드)면 양쪽. 꽉 채움이면 없음
        let emptyOnLeft = placement.isCompact && (placement.position == .right || placement.position == .middle)
        let emptyOnRight = placement.isCompact && (placement.position == .left || placement.position == .middle)
        HStack(spacing: 0) {
            if emptyOnLeft {
                emptySide(height: sideHeight)
            }
            KeyboardLayoutView(
                state: state,
                theme: theme,
                inputModeSwitchButton: inputModeSwitchButton,
                onEvent: onEvent,
                onKeyPress: onKeyPress,
                onCursorDrag: onCursorDrag,  // 스페이스 길게 누른 뒤 드래그 — 트랙패드 커서 이동
                onBackspaceHoldBegan: onBackspaceHoldBegan,
                onBackspaceHoldEnded: onBackspaceHoldEnded,
                onBackspaceTick: onBackspaceTick,
                inputModeList: inputModeListHandler,
                acceptsKeyPress: acceptsKeyPress
            )
            .frame(height: state.keyboardHeight)
            .padding(.horizontal, 3)
            .padding(.bottom, KeyboardMetrics.bottomPadding)
            .frame(width: keypadWidth)
            if emptyOnRight {
                emptySide(height: sideHeight)
            }
        }
    }

    /// 작은 키패드 옆 빈자리 — 투명 + 히트 영역만(배경 칠은 루트가 한다). 눌러도 아무 일 없다(입력이 호스트로 넘어가지 않는다).
    /// 남는 폭을 모두 차지한다 — 양쪽이면 둘이 같은 폭으로 나눠 키패드를 가운데에 둔다
    private func emptySide(height: CGFloat) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }

    // MARK: - 판 안 누름 표시 (v1.6.0, PDR `key-after-panel-tap.md` 2·4절)

    /// 판 안을 눌러 판이 닫힐 수 있는 콜백을 감싼다 — `onPanelTap`을 **동기로 먼저** 부르고 원래 콜백을 부른다.
    /// 2절 표의 '건다'(줄·칸·돌아가기·닫기)에만 쓴다 — 낱말·책·종류 칩, 클립보드 지우기, 이모지 칸·⌫(판이 남는다)와 툴바 도구·배지·✕는 감싸지 않는다
    private func panelTap(_ action: @escaping () -> Void) -> () -> Void {
        guard let onPanelTap else { return action }
        return {
            onPanelTap()
            action()
        }
    }

    private func panelTap<Value>(_ action: @escaping (Value) -> Void) -> (Value) -> Void {
        guard let onPanelTap else { return action }
        return { value in
            onPanelTap()
            action(value)
        }
    }

    // 툴바 구현은 SuggestionToolbar (별도 View) — 후보 프로퍼티 읽기 격리
}

/// 채움글 칩(항상 앞) + 추천단어 후보. 둘 다 없으면 자리 표시.
/// 도구 내용물(커서·클립보드·이모지)은 Phase 4에서 들어온다.
///
/// **별도 View인 이유:** 후보는 거의 매 키 입력마다 바뀐다. 루트 body에서 읽으면
/// @Observable 추적이 루트에 걸려 자판 전체가 키마다 재평가된다 — 여기(자식 body)로
/// 격리해 무효화 범위를 툴바로 좁힌다 (성능 규율).
/// `internal` — 영어 후보 줄을 그린 화면으로 재는 시험(`EnglishChipWidthTests`)이 직접 그린다(B5 C12)
struct SuggestionToolbar: View {

    let state: KeyboardViewState
    let theme: ResolvedTheme
    let onSnippetTap: ((SnippetSuggestion) -> Void)?
    let onWordTap: ((WordSuggestionCandidate) -> Void)?
    let onPasteboardCodeTap: (() -> Void)?
    let onToolTap: ((ToolbarTool) -> Void)?
    let onCursorMove: ((Int) -> Void)?
    let onDismissSuggestions: (() -> Void)?
    let onBibleBadgeTap: (() -> Void)?
    let onSnippetArm: ((SnippetSuggestion) -> Bool)?
    let onSnippetCandidatesOpen: ((SnippetSuggestion) -> Void)?
    /// 칩 무장 피드백 — 키 터치다운과 같은 콜백
    let onKeyPress: (() -> Void)?
    /// 이모지 칩 450ms 무장 허락(v1.5.0) — nil이면 이모지 칩은 지금처럼 `Button`(길게 누르기 없음)
    var onEmojiChipArm: ((WordSuggestionCandidate) -> Bool)? = nil
    /// 이모지 칩 무장 순간·VoiceOver 동작 — 고르는 패널을 연다
    var onEmojiAlternativesOpen: ((WordSuggestionCandidate) -> Void)? = nil

    var body: some View {
        // D18·D19 — 붙여넣기 칩이 있으면 `[칩][✕]`만: 채움글 칩·추천단어·이모지 칩·배지를 같은 줄에 그리지 않는다
        let pasteStandsAlone = state.pasteSuggestion != nil
        let snippet = KeyboardMetrics.candidateRowSnippet(state.snippetSuggestion, hasPaste: pasteStandsAlone)
        let words = KeyboardMetrics.candidateRowWords(state.wordSuggestions, hasPaste: pasteStandsAlone)
        // ★ **배지는 여기 안 넣는다** — 배지만 떠 있을 때는 ✕가 없어야 한다 (사용자 결정 2026-09-21).
        //
        // 예전 주석은 *"배지만 떠 있을 때 내릴 방법이 없으면 안 된다"* 고 적었다. **전제가 틀렸다.**
        // 도구 행을 그리는 조건(아래 `:300` 부근)은 `snippet == nil && words.isEmpty &&
        // pasteSuggestion == nil` 뿐이고 **배지를 보지 않는다.** 그래서 배지 단독 상태에서는
        // 한 줄에 `[도구 4개] [📖 N]`이 **함께** 그려진다 — 커서·클립보드·이모지가 이미 화면에 있다.
        // 갇히지 않으므로 ✕가 필요 없고, 새 제스처도 필요 없다.
        //
        // 추천단어·채움글 칩·붙여넣기 칩의 ✕는 **그대로 남는다**(2026-09-03 사용자 요청) —
        // 그때는 후보가 도구 행 자리를 차지하므로 내릴 길이 ✕뿐이다.
        let hasCandidates = KeyboardMetrics.showsDismissButton(
            hasSnippet: snippet != nil,
            hasWords: !words.isEmpty,
            hasPaste: state.pasteSuggestion != nil
        )
        // **칩만 있을 때는 가운데 정렬한다** (사용자 요청 2026-09-11, 사장님 결정 5).
        //
        // 기준은 **닫기(✕)를 제외한 콘텐츠 영역의 가운데**다 — ✕는 오른쪽 끝에 그대로 두고
        // 그 왼쪽 영역에서 칩을 가운데로 모은다. 화면 전체의 정확한 중앙이 아니라는 것을
        // 명시해 둔다(반론자 E가 지적한 구분).
        //
        // **추천단어가 함께 있거나 추천단어만 있을 때는 건드리지 않는다** — 그 경우 후보가
        // `maxWidth: .infinity`로 남은 폭을 균등 분배한다(Apple QuickType 방식). 여기에
        // 선행 `Spacer`를 넣으면 그 분배가 깨진다. 도구 행도 지금 그대로다.
        //
        // **칩이 실제로 있을 때만** 켠다. 후보가 하나도 없는 경우(도구 행·"글쇠" 자리 표시)도
        // `words.isEmpty`라서, 그 조건만 보면 도구 행이 선행 `Spacer`에 눌려 회귀한다.
        let centersChipOnly = (snippet != nil || state.pasteSuggestion != nil) && words.isEmpty
        return HStack(spacing: KeyboardMetrics.candidateRowSpacing) {
            if centersChipOnly { Spacer(minLength: 0) }
            if let paste = state.pasteSuggestion, let onPasteboardCodeTap {
                PasteChip(suggestion: paste, theme: theme, action: onPasteboardCodeTap)
            }
            if let snippet, let onSnippetTap {
                // U7 — 길게 눌러 무장(조립 지점이 허락할 때만)하는 순간 후보 패널(R49 — 연 뒤 손을 떼면 아무 일 없음). 배선이 없으면 U7 전 칩과 같다.
                // 콜백은 **이 칩의 값**을 함께 넘긴다 — 퇴장 중인 옛 칩을 눌렀을 때 조립 지점이 지금 칩과 구별한다(R3)
                SnippetChip(
                    suggestion: snippet,
                    theme: theme,
                    onTap: { onSnippetTap(snippet) },
                    onArm: onSnippetArm.map { arm in { arm(snippet) } },
                    onOpenCandidates: onSnippetCandidatesOpen.map { open in { open(snippet) } },
                    onPress: onKeyPress
                )
                // 붙여넣기 가능 상태로의 전환을 눈에 띄게 — 칩이 아래에서 떠오르며 커진다
                .transition(.move(edge: .bottom).combined(with: .scale(scale: 0.85)).combined(with: .opacity))
                .id(snippet.title)  // 다른 절로 바뀌면 새 칩으로 다시 애니메이션
            }
            if let onWordTap, !words.isEmpty, words.allSatisfy(\.isEnglish) {
                // ★ B5 C12(실기 결함 2026-10-15) — **영어 줄만** 긴 후보에 더 넓게 배분하고(`EnglishCandidateRowLayout`),
                //   0.7배로도 셋이 안 들어가면 **마지막(빈도 가장 낮은) 후보를 숨긴다**(`ViewThatFits`) — 어느 칩도 말줄임되지 않는다.
                //   같은 폭 분배에서는 393pt 칸 85pt에 `communication`(0.7배에서 86pt)이 넘쳐 「communicati…」가 됐다.
                //   한글·이모지 줄은 아래 기존 경로 그대로다. 영어 줄에는 채움글 칩·이모지 칩이 함께 뜨지 않는다(게이트·C8).
                let padding = KeyboardMetrics.wordChipHorizontalPadding(hasEmojiChips: false)
                ViewThatFits(in: .horizontal) {
                    englishRow(words, padding: padding, action: onWordTap)
                    englishRow(Array(words.dropLast(words.count > 1 ? 1 : 0)), padding: padding, action: onWordTap)
                }
                .frame(maxWidth: .infinity)
            } else if let onWordTap, !words.isEmpty {
                // 이모지 칩(v1.3.0 ⑤)이 있으면 `[단어][단어][🚗 자동차][🚗]`, 배지가 있으면 `[단어][🚗 자동차 │ 🚗]` —
                // 칸 묶기·여백은 `KeyboardMetrics`(테스트로 고정). 이모지가 없으면 v1.2.0과 같다(칸 하나에 후보 하나·여백 6).
                let hasEmojiChips = words.contains { $0.emoji != nil }
                let padding = KeyboardMetrics.wordChipHorizontalPadding(hasEmojiChips: hasEmojiChips)
                let slots = KeyboardMetrics.wordChipSlots(words, hasBadge: state.bibleMatchCount != nil)
                ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                    if index > 0 || snippet != nil {
                        candidateDivider
                    }
                    // 후보는 남은 폭을 균등 분배 — Apple QuickType처럼 좌우가 꽉 찬다
                    if slot.count == 1 {
                        wordChip(slot[0], padding: padding, action: onWordTap)
                    } else {
                        // 배지판 둘째 칸 — 혼합·전용 칩이 반씩(가운데 구분선 1pt, 칸 안 간격 0 — 시안 5절)
                        HStack(spacing: 0) {
                            ForEach(Array(slot.enumerated()), id: \.offset) { half, candidate in
                                if half > 0 { candidateDivider }
                                wordChip(candidate, padding: padding, action: onWordTap)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            if !hasCandidates {
                if state.toolPages.isEmpty {
                    Text("글쇠")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.backdropText.opacity(0.5))
                    Spacer()
                } else if state.toolPages.count > 1 {
                    // 두 페이지 — 옆으로 넘기고, 다른 페이지가 있는 쪽 가장자리에 그림자(v1.5.0, PDR `toolbar-pages.md`).
                    // 지금 페이지는 `state.toolPage` — 키보드가 뜰 때 조립 지점이 0으로, 후보가 가렸다 비켜도 그대로
                    // 툴바 좌우 여백까지 넓혀 그린다 — 그림자가 화면 끝에 닿고 밀 때 아이콘이 여백 앞에서 잘리지 않는다
                    ToolPagesRow(pages: state.toolPages, currentPage: Bindable(state).toolPage,
                                 shadowColor: theme.backdropText,
                                 pageInset: KeyboardRootView.toolbarHorizontalPadding,
                                 backdrop: state.backdrop) { tools in
                        toolButtons(tools)
                    }
                    .padding(.horizontal, -KeyboardRootView.toolbarHorizontalPadding)
                    .transition(.opacity)
                } else {
                    // 도구 행은 칸(늘 6칸 — 네이버식 고정 칸, 빈칸 포함)이 폭을 균등 분배하되, 칸 하나가 아이폰에서보다 넓어지지는
                    // 않게 묶고 가운데로 모은다 (REQ-4). 아이폰은 상한에 걸리지 않아 줄 전체다.
                    // 추천단어 후보의 균등 분배는 손대지 않는다 — 규칙이 다른 두 콘텐츠다.
                    let tools = state.toolPages[0]
                    HStack(spacing: KeyboardMetrics.toolButtonSpacing) {
                        toolButtons(tools)
                    }
                    .frame(maxWidth: KeyboardMetrics.toolRowMaxWidth(count: tools.count))
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                }
            } else if words.isEmpty {
                Spacer()  // 칩만 있을 때는 내용 크기 유지
            }
            // ★ **후보가 있을 때만** 여기서 그린다 (v1.1.0 — 사용자 지시 2026-09-21).
            //
            // 후보가 없을 때(= 도구 행이 뜰 때)의 배지는 **도구 행 안**에 있다(`toolButtons`).
            // 이 조건을 빼면 같은 배지가 **두 번** 그려진다.
            if hasCandidates, KeyboardMetrics.candidateRowShowsBadge(hasPaste: pasteStandsAlone),
               let count = state.bibleMatchCount, let onBibleBadgeTap {
                bibleBadge(count: count, action: onBibleBadgeTap)
            }
            if hasCandidates, let onDismissSuggestions {
                // 후보 내리기 — 도구 행으로 돌아간다 (사용자 요청 2026-09-03). 맨 오른쪽 고정.
                Button(action: onDismissSuggestions) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.backdropText(.close))
                        .frame(width: 30, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("후보 닫기")
            }
        }
        .padding(.horizontal, KeyboardRootView.toolbarHorizontalPadding)
        .frame(height: KeyboardRootView.toolbarHeight)
        // 칩 등장/퇴장에만 애니메이션 — 추천단어 후보는 키마다 바뀌므로 애니메이션을 걸지 않는다
        // (매 키 입력마다 툴바가 꿈틀거리면 산만하고 비용도 든다)
        .animation(.spring(duration: 0.28, bounce: 0.25), value: snippet?.title)
    }

    /// 영어 후보 줄 — 칩과 구분선을 `EnglishCandidateRowLayout`에 번갈아 넣는다(구분선은 `CandidateDividerKey`로 표시)
    private func englishRow(
        _ candidates: [WordSuggestionCandidate], padding: CGFloat,
        action: @escaping (WordSuggestionCandidate) -> Void
    ) -> some View {
        EnglishCandidateRowLayout(padding: padding) {
            ForEach(Array(candidates.enumerated()), id: \.offset) { index, candidate in
                if index > 0 {
                    candidateDivider.layoutValue(key: CandidateDividerKey.self, value: true)
                }
                wordChip(candidate, padding: padding, action: action)
            }
        }
    }

    private var candidateDivider: some View {
        Rectangle()
            .fill(theme.backdropText.opacity(0.2))
            .frame(width: 1, height: 18)
    }

    /// 추천단어 칩 하나 — 단어 칩과 이모지 칩이 **같은 버튼**을 쓴다(Q8 — 받는 타입만 바꿨다).
    /// 이모지 칩은 VoiceOver 라벨이 따로 있다(6-2절 — 🚕를 애플 이름표 「택시」로 읽지 않게).
    /// 칩 텍스트는 칩이 떠 있는 동안 바뀌지 않는다(뽑은 값 고정, D9) — 누르는 도중 서브트리도 그대로다.
    @ViewBuilder
    private func wordChip(
        _ candidate: WordSuggestionCandidate, padding: CGFloat,
        action: @escaping (WordSuggestionCandidate) -> Void
    ) -> some View {
        if candidate.emoji != nil, let onEmojiChipArm, let onEmojiAlternativesOpen {
            emojiChip(candidate, padding: padding, action: action, arm: onEmojiChipArm, open: onEmojiAlternativesOpen)
        } else {
            plainWordChip(candidate, padding: padding, action: action)
        }
    }

    /// 이모지 칩(v1.5.0) — 짧은 탭은 지금과 같고, 다른 후보가 있으면 길게 눌러 고르는 패널을 연다(어느 이모지 칩이든, 결정 2).
    /// 표면은 단어 칩 `Button`과 같은 글자·여백이고, 이모지만 있는 칩에 「+n」이 붙는다(결정 1, `EmojiWordChipFace`).
    /// 콜백은 **이 칩의 값**을 함께 넘긴다 — 퇴장 중인 옛 칩을 눌렀을 때 조립 지점이 지금 줄과 구별한다(U7 R3 선례)
    private func emojiChip(
        _ candidate: WordSuggestionCandidate, padding: CGFloat,
        action: @escaping (WordSuggestionCandidate) -> Void,
        arm: @escaping (WordSuggestionCandidate) -> Bool,
        open: @escaping (WordSuggestionCandidate) -> Void
    ) -> some View {
        PressableChip(
            hitShape: Rectangle(), acceptsLongPress: candidate.alternativeCount > 0,
            onTap: { action(candidate) }, onArm: { arm(candidate) }, onOpen: { open(candidate) }, onPress: onKeyPress
        ) { isPressed, isArmed in
            EmojiWordChipFace(candidate: candidate, theme: theme, padding: padding, isPressed: isPressed, isArmed: isArmed)
        }
        // ★ `Button`이 아니므로 버튼 의미를 직접 단다(채움글 칩 R2 선례)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.chipAccessibilityLabel(candidate))
        .accessibilityHint(EmojiAlternativesText.hint(alternativeCount: candidate.alternativeCount) ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action(candidate) }
        .accessibilityActions {
            if candidate.alternativeCount > 0 {
                Button(EmojiAlternativesText.actionName) { open(candidate) }
            }
        }
    }

    private func plainWordChip(
        _ candidate: WordSuggestionCandidate, padding: CGFloat,
        action: @escaping (WordSuggestionCandidate) -> Void
    ) -> some View {
        Button(candidate.insertionText) { action(candidate) }
            .font(.system(size: 17))
            .foregroundStyle(theme.backdropText)
            .lineLimit(1)
            // 배지가 오른쪽 폭을 가져가므로 긴 후보는 줄여 넣는다 (계획서 2-1).
            // 자르는 대신 줄이는 이유: 「창조하시니라」가 「창조하…」가 되면
            // 무엇을 넣을지 알 수 없다.
            .minimumScaleFactor(KeyboardMetrics.wordChipMinimumScale)
            .padding(.horizontal, padding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .buttonStyle(.plain)
            .accessibilityLabel(Self.chipAccessibilityLabel(candidate))
    }

    /// 영어 후보는 VoiceOver가 **영어로** 읽게 언어를 붙인다(B5 C10) — 한국어 음성이 「hello」를 한국어로 읽지 않게.
    /// 노드 구조는 같다(라벨 값만 다르다). 실제 발음 확인은 1.3.1 밖(VoiceOver 점검 N5와 별개)
    static func chipAccessibilityLabel(_ candidate: WordSuggestionCandidate) -> Text {
        guard candidate.isEnglish else { return Text(candidate.accessibilityLabel) }
        var label = AttributedString(candidate.accessibilityLabel)
        label.languageIdentifier = "en"
        return Text(label)
    }

    /// 성경 검색 배지 — 건수가 있을 때만 그린다. **자리는 두 가지다** (v1.1.0).
    ///
    /// | 상태 | 자리 |
    /// |---|---|
    /// | 추천단어·칩이 있다 | **오른쪽 끝 고정**(✕ 왼쪽). 도구 행이 없으니 순서 개념도 없다 |
    /// | 배지만 뜬다(도구 행) | **도구 순서의 한 자리.** 사용자가 툴바 탭에서 끌어 옮긴다 |
    ///
    /// 기본 자리는 **이모지와 키보드 내리기 사이**다(`ToolbarTool.bibleSearch` 선언 자리).
    /// 두 자리가 **같은 뷰**(이 함수)를 쓰므로 999+ 표기도 접근성 라벨도 갈릴 수 없다.
    ///
    /// ## 왜 오른쪽인가 (계획서 2-1, 양보 불가)
    ///
    /// 왼쪽에 두면 배지가 떴다 사라질 때마다 **추천단어 전체가 매 타 54~78pt씩 옆으로 뛴다**
    /// (배지 폭 44.5~68.1pt + 간격 10pt). 오른쪽 끝이면 **1번 버튼의 왼쪽 모서리만** 그대로다 —
    /// *"추천단어의 시작 자리가 그대로다"* 는 그 한 점에 대해서만 참이다.
    ///
    /// ## ★ 자리 예약은 되돌렸다 (2026-09-21 저녁 → 밤)
    ///
    /// 낮에 **배지 자리를 항상 비워 두는** 안을 넣었다. **사용자가 실기에서 보고 판정했다:**
    ///
    /// > 「호산ㄴ 까지 타이핑 하면 맨 오른쪽이 빈 여백으로 나오는데 … **맨 오른쪽이 비어보여서
    /// >  이상하다** … 없을때에는 전에 처럼 여백을 없애라」
    ///
    /// 그래서 **배지가 없으면 아무것도 차지하지 않는다.** 추천단어는 배지가 뜰 때만 2개다.
    ///
    /// ## ★ 되살아난 위험 — 표는 남겨 둔다
    ///
    /// 배지가 뜨는 순간 추천단어 분배가 다시 계산된다.
    ///
    /// **★ 2026-09-21 정정 — 예전 표의 화면 폭이 틀렸다.** 「379pt(15 Pro)」로 적혀 있었는데
    /// 379는 **패널 폭**(padding 뺀 값)이고 **화면 폭은 393pt**다. 그 값을 툴바 계산에 쓰고
    /// padding을 **또** 뺐다(반론자1 A-4가 자기 값이었다고 정정). SE도 361이 아니라 **375pt**다.
    /// 배지 폭은 텍스트 계측이라 그대로 맞다.
    ///
    /// **계산 과정 — 숫자만 적으면 다음 사람이 또 틀린다:**
    ///
    /// ```
    /// 안쪽 폭  = 화면 폭 - padding(.horizontal, 10) × 2
    /// 나눌 폭  = 안쪽 폭 - 요소 사이 spacing(10) 합 - ✕(30) - 배지 폭
    /// 한 칸    = 나눌 폭 / 후보 수            (.frame(maxWidth: .infinity) 균등 분배)
    /// ```
    ///
    /// **iPhone 15 Pro — 화면 393pt, 안쪽 373pt. 배지 없을 때 한 칸 104.3pt:**
    ///
    /// | 배지 | 폭 | 1번 중심 이동 | 2번 중심 이동 | 3번 자리 겹침 |
    /// |---|---|---|---|---|
    /// | `[📖 9]` | 44.5pt | +15.0pt | **+44.9pt** | 44.5pt = **43%** |
    /// | `[📖 137]` | 60.1pt | +11.1 | +33.2 | 60.1pt = **58%** |
    /// | `[📖 999+]` | 68.1pt | +9.1 | +27.2 | 68.1pt = **65%** |
    ///
    /// **iPhone SE — 화면 375pt, 안쪽 355pt. 한 칸 98.3pt:** 겹침 45% / 61% / **69%**.
    ///
    /// ★ **배지 최소 폭을 44.0 → 44.5pt로 고쳤다** (2026-09-22, 검증자 실측).
    /// 두 파일이 44.0과 44.5로 갈려 있었다. 검증자가 실기에서 **두 번 독립 실행해 61.0pt**를
    /// 얻었고 같은 CoreText 계산이 **61.36pt**(517건)를 냈다 — 오차 0.36pt다.
    /// 그 모형이 한 자리 라벨에 주는 값이 **44.45pt**이므로 44.5 쪽이 맞다.
    /// 44.0은 출처가 적혀 있지 않은 값이었고, 같은 표를 만든 계산이 **배지를 균등 분배로**
    /// 보는 오류를 이미 한 번 냈다(검증자 0-1절).
    /// **결론은 안 바뀐다** — 위 세 칸이 +15.1 → +15.0 · +45.2 → +44.9 · 42% → 43%로 움직였을 뿐이다.
    ///
    /// **3번 추천단어를 누르려는 사이 배지가 그 자리에 와서 성경 패널이 열릴 수 있다.**
    ///
    /// ## ★★ 도구 행 겹침 — **구조가 바뀌어 표를 다시 냈다** (2026-09-21 밤)
    ///
    /// 반론자1 A-5가 잰 「배지가 마지막 도구를 79~100% 덮는다」는 **배지가 도구 행 *바깥*에
    /// 붙어 있던 때의 값**이다. 사용자가 실기에서 그것을 「답답함」으로 겪고 순서 편입을
    /// 요청하면서 구조가 바뀌었다 — 이제 배지는 도구 행 **안의 한 칸**이다.
    ///
    /// **그래도 자리는 여전히 움직였다.** 그때는 0건이면 칸을 없앴기 때문이다(아래 — 2026-12-07에 바뀌었다).
    /// 아래는 **기본 순서**(`◀ ▶ 클립 이모지 📖 내리기`)·15 Pro(393pt)·배지 `999+`에서
    /// 다시 계산한 값이다.
    ///
    /// **전체 접근 ON — 도구 칸 66.6 → 51.0pt:**
    ///
    /// | 도구 | 중심 이동 | 옛 자리를 배지가 덮는 양 |
    /// |---|---|---|
    /// | ◀ | -7.8pt | 0% |
    /// | ▶ | -23.4pt | 0% |
    /// | 클립보드 | -39.1pt | 0% |
    /// | **이모지** | **-54.7pt** | **79%** |
    /// | 키보드 내리기 | +7.8pt | **8%** |
    ///
    /// **전체 접근 OFF — 66.2pt:** 이모지 -48.8pt·**57%**, 내리기 +9.8pt·11%.
    ///
    /// ## 무엇이 나아졌고 무엇이 남았나
    ///
    /// - **나아짐:** 맨 오른쪽 도구가 **100% → 8%**다. 예전에는 「키보드 내리기」를 누르려다
    ///   성경 패널이 열렸다. 더 중요한 것은 **사용자가 자리를 옮길 수 있다**는 점이다 —
    ///   위험한 이웃이 싫으면 📖를 다른 데로 끌면 된다. 오른쪽 고정에는 그 길이 없었다
    /// - **남음(당시):** 배지 **바로 앞** 도구가 79%(FA ON) 덮였다. 자리만 옮겨 갔지 사라지지 않았다.
    ///   근본 원인은 **0건이면 칸을 없애는 것**이었고, 그것은 사용자가 같은 날 추천단어 줄에서
    ///   빈 칸을 직접 물린 결과였다(`bible-badge-slot-revert.md`).
    ///
    /// ★ **위 표는 화면에서 확인하지 않은 기하 계산이고, 칸이 생기고 사라지던 때의 값이다.**
    ///
    /// ## 2026-12-07부터 — 칸은 늘 있다
    ///
    /// 사장님 결정으로 구절 찾기를 켜 두면 도구 칸이 **늘** 있다(`bible-tool-always-visible.md`).
    /// 개수는 칸을 여닫지 않고 **배지냐 아이콘이냐만** 정한다 — 그래서 위 표의 「칸이 생기며 이웃이
    /// 밀리는」 이동은 없어졌다. 남은 것은 배지가 아이콘보다 넓어 이웃 아이콘이 몇 pt 옮겨지는 것뿐이다
    /// (SE2 실측 최대 약 4pt, `docs/v1.5.0/release/verify-bible-tool-always-visible.md`).
    ///
    /// ## 추천단어 쪽(오른쪽 끝 고정)은 위 표가 그대로다
    ///
    /// 후보가 있을 때는 도구 행이 없으므로 배지가 여전히 오른쪽 끝이고,
    /// 3번 추천단어 겹침 42~69%도 그대로다.
    private func bibleBadge(count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            badgeCapsule(symbol: ToolbarTool.bibleSearch.symbolName, label: BibleCountText.label(count))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // ## ★ 낭독 문장은 **도구 이름에서 시작한다** (검증자 #12, 2026-09-22)
        //
        // 전에는 「성경 구절 9건, 검색 열기」였다. 그런데 설정에서 켜는 기능의 이름은
        // **「단어로 구절 찾기」**다 — VoiceOver 사용자가 *자기가 켠 그것*과 화면의 이것을
        // **같은 것으로 못 알아본다.** 그래서 이름을 **문자열로 박지 않고** 도구 정의에서 가져온다.
        // 이름이 또 바뀌면 여기도 따라 바뀐다(이번에 이름이 두 번 바뀐 것이 그 근거다).
        //
        // ## 세 토막으로 끊은 이유
        //
        // 「단어로 구절 찾기, 9건, 목록 열기」 — **무엇 / 얼마나 / 누르면 무엇**이다.
        // 「단어로 구절 찾기 9건」처럼 붙이면 *「단어로 구절 찾기」가 9건*으로 들려 뜻이 뒤집힌다.
        // 쉼표가 그 오해를 끊는다.
        //
        // 「검색 열기」를 **「목록 열기」**로 바꿨다 — 이름에서 「검색」이 사라졌는데 동작 설명에만
        // 남기면 **세 번째 용어**가 된다. 실제로 열리는 것도 구절 **목록**이다.
        // 개수 표기(`spokenCount`)는 배지·패널 칩과 같은 규칙 그대로다.
        //
        // ★ 문장 조립은 `BibleCountText`에 있다 — **UITests가 같은 앞부분을 술어로 쓴다.**
        //   여기서 문자열을 직접 만들면 그 둘이 또 갈린다(그것이 이번 고장의 원인이었다).
        .accessibilityLabel(BibleCountText.badgeAccessibilityLabel(count: count))
    }

    /// 배지 캡슐 — 성경 배지(📖)와 이모지 배지(😊, v1.5.0), 채움글 찾기 배지(돋보기, v1.6.0)가 같은 꼴을 쓴다. 기호는 각 도구의 아이콘이다.
    private func badgeCapsule(symbol: String, label: String) -> some View {
        // 표기 규칙은 `BibleCountText` 한 곳에 있다 — 패널의 「전체」 칩과 **같은 규칙**을 써야
        // 둘이 다른 말을 하지 않는다(2026-09-21: 배지 999+ / 패널 전체(1000) 불일치를 닫았다).
        // 이모지 배지의 표기는 `EmojiToolBadge`(KeyboardCore) 한 곳이다.
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                // 숫자가 바뀔 때 폭이 흔들리지 않게 — 옆의 추천단어가 따라 흔들린다
                .monospacedDigit()
        }
        .foregroundStyle(theme.keyText)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(theme.functionKey, in: Capsule())
    }

    /// 도구 행(한 페이지) — 후보가 없을 때의 기본 툴바 내용 (PDR toolbar-tools). 아이콘·라벨은 `ToolbarTool`이 정한다
    /// (설정 앱 도구 행과 같은 아이콘·문구). 두 페이지면 `ToolPagesRow`가 페이지마다 부른다.
    /// 칸은 늘 6개(`KeyboardSettings.toolPages`) — nil은 **빈칸**이라 투명한 칸으로 자리만 차지한다(네이버식 고정 칸, 2026-12-07).
    @ViewBuilder
    private func toolButtons(_ slots: [ToolbarTool?]) -> some View {
        ForEach(slots.indices, id: \.self) { index in
            if let tool = slots[index] {
                toolButton(for: tool)
            } else {
                blankToolSlot
            }
        }
    }

    /// 빈칸 — 다른 도구 칸과 같은 몫의 폭을 차지하고, 누름·VoiceOver는 없다
    private var blankToolSlot: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// 도구 하나의 칸 — 배지(구절 찾기·이모지)·한 손 키보드는 따로 그린다
    @ViewBuilder
    private func toolButton(for tool: ToolbarTool) -> some View {
        if tool == .bibleSearch {
            bibleBadgeCell
        } else if tool == .emoji, let count = state.emojiBadgeCount, let onToolTap {
            emojiBadgeCell(count: count) { onToolTap(.emoji) }
        } else if tool == .snippetSearch, let count = state.snippetSearchCount, let onToolTap {
            snippetSearchBadgeCell(count: count) { onToolTap(.snippetSearch) }
        } else if tool == .oneHanded {
            // 한 손 키보드(v1.5.0 14절 R1·16절) — 아이콘은 누르면 갈 다음 위치(아이폰 세로는 가운데를 건너뛴다), 누르면 조립 지점이 그 위치로 옮긴다
            let placement = state.keypadPlacement
            toolButton(glyph: OneHandedToolIcon.buttonGlyph(for: placement), label: tool.displayName,
                       value: OneHandedToolIcon.accessibilityValue(for: placement),
                       hint: OneHandedToolIcon.accessibilityHint(for: placement)) {
                onToolTap?(.oneHanded)
            }
        } else {
            toolButton(tool.symbolName, label: tool.displayName) {
                switch tool {
                case .cursorLeft: onCursorMove?(-1)
                case .cursorRight: onCursorMove?(+1)
                case .dismiss, .clipboard, .emoji, .snippetSearch, .oneHanded: onToolTap?(tool)
                case .bibleSearch: break   // 위 분기가 잡는다
                }
            }
        }
    }

    /// 도구 행 **안**의 성경 배지 (v1.1.0).
    ///
    /// ## ★ 같은 뷰를 쓴다
    ///
    /// 오른쪽 끝 고정일 때와 **완전히 같은 `bibleBadge(count:action:)`** 이다.
    /// 999+ 표기(`BibleCountText`)도 접근성 라벨도 한 곳에서 나오므로 두 자리가 다른 말을 할 수 없다.
    ///
    /// ## ★ 왜 다른 도구처럼 `maxWidth: .infinity` 칸을 안 쓰나
    ///
    /// 아이콘 도구는 20pt 글리프라 칸이 좁아져도 멀쩡하지만, 배지는 캡슐이라 **글자가 들어가야 한다**
    /// (`999+`가 68.1pt). 6칸 균등 분배면 SE(375pt)에서 한 칸이 약 51pt라 캡슐이 잘린다.
    /// 그래서 배지는 **제 크기를 먼저 가져가고**(`layoutPriority`) 남은 폭을 아이콘 다섯이 나눈다 —
    /// 아이콘 쪽은 그래도 40pt대라 넉넉하다.
    ///
    /// ★ **SE에서 실제로 어떻게 보이는지는 확인하지 못했다**(실기·시뮬레이터 금지).
    ///
    /// ## ★ 개수가 없으면 아이콘으로 (2026-12-07 사장님 결정 — 늘 보임)
    ///
    /// 구절 찾기를 툴바에 두면 칸이 늘 있다(`KeyboardSettings.toolPages` — 2026-12-08부터 기능이 꺼져 있어도). 단어가 잡혀 개수가 있으면 배지,
    /// 없으면 다른 도구처럼 아이콘만 그린다. 누름은 **같은 콜백**이고 할 일은 조립 지점이 `BibleSearchToolTap`으로 가른다
    /// (개수 없음 = 자판 자리에 단어 없음 판, 기능 꺼짐 = 꺼짐 판).
    @ViewBuilder
    private var bibleBadgeCell: some View {
        if let count = state.bibleMatchCount, let onBibleBadgeTap {
            bibleBadge(count: count, action: onBibleBadgeTap)
                .frame(minHeight: 38)
                .layoutPriority(1)
        } else if let onBibleBadgeTap {
            toolButton(ToolbarTool.bibleSearch.symbolName, label: ToolbarTool.bibleSearch.displayName,
                       action: onBibleBadgeTap)
        } else {
            // 누를 곳이 없는 조립(시험·미리보기) — 칸 자리만 지킨다(고정 칸이라 뒤 칸이 당겨지면 안 된다)
            blankToolSlot
        }
    }

    /// 도구 줄 **이모지 도구 자리**의 배지 `[😊 20]` (v1.5.0, PDR `emoji-tool-badge.md`).
    ///
    /// 누르면 **이모지 도구 탭 그대로**다(`onToolTap(.emoji)`) — 배지는 그 도구를 다르게 그린 것일 뿐이고,
    /// 조립 지점이 열 때 배지가 있었는지 보고 '추천' 탭 목록을 넣는다. 판이 열려 있으면 닫는다(토글).
    /// 폭은 성경 배지와 같은 이유로 제 크기를 먼저 가져간다(`layoutPriority`) — 두 배지가 함께 떠도 캡슐이 잘리지 않게.
    /// 추천단어 줄에는 그리지 않는다(사장님 결정 — 그 줄은 이모지 칩 「+n」이 맡는다).
    private func emojiBadgeCell(count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            badgeCapsule(symbol: ToolbarTool.emoji.symbolName, label: EmojiToolBadge.label(count: count))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(EmojiToolBadge.accessibilityLabel(count: count, isPanelOpen: state.showsEmojiPanel))
        .frame(minHeight: 38)
        .layoutPriority(1)
    }

    /// 도구 줄 **채움글 찾기 자리**의 개수 `[돋보기 12]` (2026-12-21 사장님 결정, PDR `snippet-search-tool.md` '2026-12-21 개정').
    ///
    /// 이모지 배지와 같은 캡슐·같은 99+ 규칙(`SnippetSearchToolBadge`)이고, 누르면 **도구 탭 그대로**(`onToolTap(.snippetSearch)`) —
    /// 개수는 지금 누르면 열릴 목록 판의 '전체' 수다. 판이 열려 있으면 누르면 닫히므로 낭독도 닫기로 말한다.
    /// 폭은 다른 배지처럼 제 크기를 먼저 가져간다(`layoutPriority`). 추천단어 줄에는 그리지 않는다(2026-12-17 결정)
    private func snippetSearchBadgeCell(count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            badgeCapsule(symbol: ToolbarTool.snippetSearch.symbolName, label: SnippetSearchToolBadge.label(count: count))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SnippetSearchToolBadge.accessibilityLabel(count: count, isPanelOpen: state.snippetSearchPanel != nil))
        .frame(minHeight: 38)
        .layoutPriority(1)
    }

    private func toolButton(
        _ symbol: String, label: String, value: String? = nil, hint: String? = nil, action: @escaping () -> Void
    ) -> some View {
        toolButton(glyph: .symbol(symbol), label: label, value: value, hint: hint, action: action)
    }

    private func toolButton(
        glyph: ToolGlyph, label: String, value: String? = nil, hint: String? = nil, action: @escaping () -> Void
    ) -> some View {
        // 배경 없이 아이콘만 (애플 툴바와 같은 감각 — 2026-09-02 사용자 요청). 터치 영역은
        // contentShape로 셀 전체를 잡는다 (.plain은 라벨의 불투명 픽셀만 히트 테스트한다).
        Button(action: action) {
            ToolGlyphImage(glyph: glyph, symbolSize: 20)
                .foregroundStyle(theme.backdropText.opacity(0.85))
                .frame(maxWidth: .infinity, minHeight: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityHint(hint ?? "")
    }
}

/// 붙여넣기 칩 — 복사한 내용을 **한 줄**로 보여 주고, 탭하면 넣는다.
///
/// ## 두 모양이 한 칩을 쓴다
///
/// - **인증번호**: 번호만. 예전 모양 그대로다(고정폭 숫자, accent 색) — 회귀를 만들지 않는다.
/// - **일반 텍스트**: `복사됨` 라벨 + 내용 미리보기.
///   사용자가 준 예시는 `'복사했어요 맘에 드십니...'` 였고, **문구는 2026-09-15 사용자 지시로 `복사됨`으로 바꿨다.**
///
/// ## 왜 라벨을 붙이나
///
/// 사용자 예시를 **앞부분이 라벨이고 뒤가 내용**으로 읽었다(2026-09-15 구현자 판단).
/// 그 읽기는 사용자가 확인했다 — 문구만 `복사됨`으로 바꾸라고 했다.
/// 근거 둘 — (1) 라벨이 있으면 이 칩이 **왜 갑자기 떴는지**를 사용자가 안다.
/// (2) 바로 옆 `SnippetChip`이 이미 `[제목] 본문 미리보기` 구조라 시각적으로 일관된다.
/// 다만 **대괄호는 쓰지 않는다** — 사용자 예시에 없었다.
/// 틀렸으면 이 뷰 한 곳만 고치면 된다.
///
/// **보이는 것과 넣는 것이 다르다** — 미리보기는 잘리고 넣는 것은 원문 전체다.
/// 그래서 잘렸다는 사실을 말줄임표로 반드시 알린다(`PasteSuggestion.previewLine`).
private struct PasteChip: View {

    let suggestion: PasteSuggestion
    let theme: ResolvedTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 13, weight: .semibold))
                if suggestion.kind == .text {
                    Text("복사됨")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .fixedSize()
                }
                Text(suggestion.preview)
                    .font(suggestion.kind == .verificationCode
                          ? .system(size: 14, weight: .semibold).monospacedDigit()
                          : .system(size: 14))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            // ★ 글자색은 `keyText`다 — `accent`가 아니다 (2026-09-15 사용자 보고).
            //
            // **같은 실수가 두 번째다.** 바로 위 `SnippetChip`이 2026-09-03에 똑같은 피드백으로
            // 이미 고쳤는데("accent(파랑)는 배경과 대비가 약해 안 보인다"), 이 칩은 2026-09-15에
            // 새로 만들면서 그 교훈을 못 받고 `accent`로 갔다. 다크 테마에서 파란 글자가
            // `characterKey` 배경에 묻혀 안 보인다는 보고가 그대로 다시 왔다.
            //
            // **배경이 `characterKey`면 글자는 `keyText`다.** 팔레트가 배경 < 기능 키 < 문자 키
            // 3단계 대비를 보장하는 짝이 그 둘이고(CLAUDE.md), `accent`는 그 대비 보장 밖이다 —
            // 테마마다 값이 달라 어떤 테마에서는 우연히 보이고 어떤 테마에서는 묻힌다.
            // 칩을 구분하는 일은 색이 아니라 클립보드 아이콘과 「복사됨」 라벨이 한다.
            .foregroundStyle(theme.keyText)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(theme.characterKey, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    /// 화면에 잘려 보이더라도 **읽어 줄 때는 미리보기 전체**를 읽는다 — 잘린 곳에서 끊기면
    /// 무엇을 붙여넣는지 알 수 없다. (원문 전체가 아니라 미리보기다 — 문단을 다 읽지 않는다.)
    private var accessibilityLabel: String {
        switch suggestion.kind {
        case .verificationCode: "복사한 인증번호 \(suggestion.preview) 붙여넣기"
        case .text: "복사한 내용 \(suggestion.preview) 붙여넣기"
        }
    }
}

// 채움글 칩(`SnippetChip`)은 `SnippetChip.swift` — U7 길게 누르기·「+n」·누름 상태기계와 함께 있다.

/// 자판 그리드. LayoutDefinition을 그리기만 한다.
struct KeyboardLayoutView: View {

    let state: KeyboardViewState
    let theme: ResolvedTheme
    /// 지구본 단추 — 그림 색(키 글자색)을 받아 만든다. 만들어진 단추를 받으면 테마를 바꿔도 색이 안 따라온다
    let inputModeSwitchButton: ((Color) -> AnyView)?
    let onEvent: (KeyEvent) -> Void
    var onKeyPress: (() -> Void)? = nil
    /// 스페이스 트랙패드 모드의 문자 단위 커서 이동 (nil이면 기능 없음)
    var onCursorDrag: ((Int) -> Void)? = nil
    /// ⌫ 길게 누르기 단어 단계 — ⌫ 키캡에만 넘긴다(nil이면 현행 글자 반복만)
    var onBackspaceHoldBegan: ((UInt64) -> Bool)? = nil
    var onBackspaceHoldEnded: ((UInt64) -> Void)? = nil
    var onBackspaceTick: ((UInt64, BackspaceRepeatPhase) -> Void)? = nil
    /// 시스템 키보드 목록 통로 — 목록을 여는 키(`opensInputModeList`)의 키캡에만 넘긴다
    var inputModeList: InputModeListHandler? = nil
    /// 키가 닿을 때 그 누름을 받는지 — 모든 키캡에 넘긴다(판을 닫은 누름의 둘째 거르기, `PanelTapKeyGuard`, v1.6.0)
    var acceptsKeyPress: ((CGPoint?) -> Bool)? = nil

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 7) {
                ForEach(Array(state.layout.rows.enumerated()), id: \.offset) { _, row in
                    rowView(row, totalWidth: geometry.size.width)
                }
            }
        }
    }

    private func rowView(_ row: [LayoutDefinition.Key], totalWidth: CGFloat) -> some View {
        // 키 폭 계산은 `KeyboardMetrics.keyWidths(row:in:totalWidth:)` 한 곳 — 열 정렬 여부는 **배열이 들고 있다**
        // (`layout.alignsColumns`, 키패드·숫자 패드만). 여기서 boolean을 따로 넘기지 않는다(반론자2 M2 — 넘기던 시절엔 그 값을
        // 바꿔도 테스트가 녹색이었다). **음수 방어**(첫 패스 폭 0 → `Invalid frame dimension`, 2026-09-09)도 그 함수에 있다.
        // 그린 화면이 정말 정렬되는지는 `KeyboardRowRenderTests`가 픽셀로 본다.
        let widths = KeyboardMetrics.keyWidths(row: row, in: state.layout, totalWidth: totalWidth)
        return HStack(spacing: KeyboardMetrics.keySpacing) {
            ForEach(Array(zip(row, widths)), id: \.0.id) { key, width in
                keyView(key)
                    .frame(width: width)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func keyView(_ key: LayoutDefinition.Key) -> some View {
        if key.id == "globe" {
            // 시스템이 지구본을 요구하면 UIKit 버튼(다음 키보드 전환). 요구하지 않는 환경에서는
            // 조립 지점이 `layout(inputModeSwitchKey: false)`로 지구본 없는 하단 행을 넣으므로
            // 여기 오지 않는다 — 아래 빈 칸은 상태 갱신 사이의 과도기 방어용
            if state.needsInputModeSwitchKey, let button = inputModeSwitchButton {
                button(theme.keyText)
                    .modifier(KeyCapSurface(background: theme.functionKeySurface, cornerRadius: theme.keyCornerRadius))
            } else {
                Color.clear.frame(width: 0)
            }
        } else if key.event == .spacer {
            // 스페이서 — 자리만 차지하고 표면·터치 없음 (단모음 3행 가운데 정렬)
            Color.clear.accessibilityHidden(true)
        } else {
            KeyCapView(
                // 리턴 키는 입력란 returnKeyType 표시로 덮어쓴다 (배열 데이터는 그대로)
                key: (key.event == .return && state.returnKey != nil)
                    ? key.relabeled(label: state.returnKey?.label, symbol: state.returnKey?.symbol)
                    : key,
                isShifted: state.isShifted,
                isCapsLocked: state.isCapsLocked,
                theme: theme,
                showsPreview: state.showsKeyPreview,
                onEvent: onEvent,
                onPress: onKeyPress,
                onCursorDrag: key.event == .space ? onCursorDrag : nil,
                onBackspaceHoldBegan: key.event == .backspace ? onBackspaceHoldBegan : nil,
                onBackspaceHoldEnded: key.event == .backspace ? onBackspaceHoldEnded : nil,
                onBackspaceTick: key.event == .backspace ? onBackspaceTick : nil,
                inputModeList: key.opensInputModeList ? inputModeList : nil,
                acceptsPress: acceptsKeyPress
            )
        }
    }
}
