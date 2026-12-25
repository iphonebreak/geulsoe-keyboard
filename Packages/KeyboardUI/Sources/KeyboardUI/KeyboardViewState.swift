import Foundation
import Observation
import KeyboardCore
import TadakDomain

/// 자판 뷰가 구독하는 최소 상태.
///
/// 키 입력마다 바뀌는 것(조합 텍스트)은 여기 넣지 않는다 — 그건 문서로 바로 가고
/// 자판 뷰는 몰라도 된다. 여기 있는 값들은 드물게 바뀐다 (모드 전환, 시프트, 테마).
@Observable
public final class KeyboardViewState {

    public var layout: LayoutDefinition
    public var isShifted: Bool
    /// 캡스락 상태 — 시프트 키 아이콘(`capslock.fill`) 표시용. 조립 지점이 `refreshLayout`에서 넣는다.
    public var isCapsLocked: Bool = false
    public var themeSpec: ThemeSpec
    public var appearance: Appearance
    /// 설정 '키만 테마 색' — 배경을 칠하지 않고 키에만 테마 색을 쓴다(`backdrop`)
    public var themeColorsKeysOnly: Bool
    public var keyboardHeight: CGFloat
    public var showsKeyPreview: Bool
    public var needsInputModeSwitchKey: Bool
    /// 자판 영역(툴바·패널·자판)을 뷰 폭 끝까지 채울지 — 조립 지점이 **아이패드에서만** 켠다(v1.5.0 A1).
    /// 끄면 열 수에서 낸 폭 상한(`KeyboardMetrics.contentMaxWidth`)에서 잘리고 가운데 정렬된다(아이폰 가로·듀오).
    /// 조립 지점의 높이 계산이 같은 값으로 폭을 되짚는다(`KeyboardMetrics.areaWidth`).
    public var fillsAvailableWidth: Bool
    /// 툴바에 띄울 채움글 후보. 단축어 근처에서만 nil↔값이 바뀌고
    /// 구독자는 툴바뿐이라 키캡 뷰 리빌드를 일으키지 않는다 (성능 규율 유지).
    public var snippetSuggestion: SnippetSuggestion?
    /// 추천단어 후보 — 단어 칩 최대 3개, 이모지 칩이 뜨면 단어 2(배지 있으면 1) + `[🚗 자동차][🚗]`(v1.3.0 ⑤).
    /// 채움글 칩이 있으면 조립 지점이 비워 넣는다 (칩만 표시). 구독자는 툴바뿐 — 키캡 리빌드 없음.
    public var wordSuggestions: [WordSuggestionCandidate]
    /// 툴바 붙여넣기 칩 — **인증번호 또는 복사한 일반 텍스트** 하나. nil이면 칩 없음.
    ///
    /// 2026-09-15 이전에는 `pasteboardCode: String?`(인증번호 전용)였다. 사용자 요구로
    /// 일반 텍스트도 칩이 되면서 **무엇을 보여 주고 무엇을 넣을지가 달라졌다** —
    /// 일반 칩은 보이는 것(잘린 미리보기)과 넣는 것(원문 전체)이 다르다. 그 둘을 문자열 하나로는
    /// 표현할 수 없어 값 타입으로 올렸다 (`KeyboardCore.PasteSuggestion`).
    public var pasteSuggestion: PasteSuggestion?
    /// 툴바 도구 행의 **페이지들** — 조립 지점이 `KeyboardSettings.toolPages`(칸 배치 + 설정·권한 판정으로 접기)로 넣는다.
    /// 페이지마다 **6칸 고정**(nil = 빈칸, 네이버식 고정 칸 — 2026-12-07 사장님 결정). 보이는 도구가 있는 페이지만 담긴다(0·1·2개).
    /// 둘이면 옆으로 넘기는 행과 다른 페이지 쪽 가장자리 그림자를 그린다(v1.5.0, PDR `toolbar-pages.md`).
    /// 후보(칩·추천단어)가 하나라도 있으면 후보가 우선한다 (PDR toolbar-tools).
    public var toolPages: [[ToolbarTool?]]
    /// 툴바 도구 행이 두 페이지일 때 **지금 보이는 페이지**(0 = 1페이지). 넘김 행이 손을 뗄 때 고치고, 그리는 쪽은 이 번호만 본다
    /// (범위 밖이면 마지막 페이지로 본다 — `ToolPageSwipe.clamped`).
    ///
    /// - 키보드가 뜰 때 조립 지점이 0으로 되돌린다(`viewWillAppear` — 사장님 결정 2026-12-04 「항상 1페이지」).
    /// - 후보(추천단어·칩)가 도구 행을 가렸다 비켜도 **그대로**다(사장님 결정 2026-12-04 「보던 페이지 유지」) — 그래서 넘김 행의
    ///   `@State`가 아니라 여기 둔다. 행이 새로 만들어져도 이 번호로 그린다.
    /// - 행 안에 스크롤 위치 같은 숨은 상태가 없다 — 컨트롤러·이 상태는 뜰 때마다 새로 만들어지지만 SwiftUI 호스트는 재사용되는데,
    ///   예전 판(시스템 스크롤 뷰 + `.id` 토큰)은 그 사이에서 2페이지가 남았다(시뮬레이터 실측 2026-12-04, PDR 「키보드 표시 규칙」).
    public var toolPage: Int
    /// 자판 대신 이모지 그리드를 보여줄지.
    public var showsEmojiPanel: Bool
    /// 도구 줄 이모지 배지(`[😊 20]`, v1.5.0)에 띄울 개수 — **nil이면 배지 없음**(평소 이모지 도구 버튼).
    /// 조립 지점이 추천 막대를 다시 낼 때마다 넣는다. 뷰는 도구 줄의 이모지 도구 자리에서만 그린다(추천단어 줄에는 없다)
    public var emojiBadgeCount: Int?
    /// 배지로 연 이모지 그리드의 '추천' 탭 — 조립 지점이 **열 때 한 번** 넣는다. 비어 있으면 탭이 없다
    public var recommendedEmojis: [String]
    /// 이모지 그리드의 최근 사용 — 조립 지점이 **키보드 전용 컨테이너**에서 읽어 넣는다(v1.2.0 ⑤).
    public var recentEmojis: [String]
    /// 설정 「최근 사용 이모지 기억」 — 꺼져 있으면 최근 탭이 빈 이유를 다르게 말한다.
    public var recentEmojisEnabled: Bool
    /// 자판 대신 클립보드 기록 패널을 보여줄지.
    public var showsClipboardPanel: Bool
    /// 열린 클립보드 판에 **무엇을** 그리나 — 기록 판·전체 접근 안내 판(2026-12-09). `showsClipboardPanel`이 참일 때만 뜻이 있다.
    /// 조립 지점이 열 때마다 정한다(기록 판을 여는 `openClipboardPanel`은 `.history`, 안내 판을 여는 쪽은 `.fullAccessRequired`).
    /// 값 하나라 두 판이 동시에 켜질 수 없다(`bibleSearchPanelContent`와 같은 이유).
    public var clipboardPanelKind: ClipboardPanelKind = .history
    /// 클립보드 기록 (최근순) — 조립 지점이 App Group에서 읽어 넣는다.
    public var clipboardEntries: [String]
    /// 기록 설정이 켜져 있는지 — 패널 빈 상태 안내 문구 분기용.
    public var clipboardHistoryEnabled: Bool
    /// 입력란 `returnKeyType`에 따른 리턴 키 표시 (nil = 기본 ⏎). 배열은 그대로 두고 UI가 덮어쓴다.
    public var returnKey: ReturnKeyFace?

    // MARK: - 성경 검색 (v1.1.0 ①)

    /// 툴바 성경 배지에 띄울 결과 건수. **nil이면 배지 없음**(0건 포함).
    ///
    /// 조립 지점이 우선순위(붙여넣기 칩 > 채움글 칩 > 배지, D19)를 이미 적용해 넣는다 —
    /// 뷰는 이 값이 있으면 그린다. **추천단어 개수 분기도 조립 지점이 같은 값으로 한다**
    /// (계획서 2-1: 두 곳에서 따로 계산하면 "배지는 없는데 추천단어는 2개"가 된다).
    public var bibleMatchCount: Int?
    /// 자판 대신 성경 검색 패널을 보여줄지.
    public var showsBibleSearchPanel: Bool
    /// 열린 구절 판에 **무엇을** 그리나 — 결과 판·단어 없음 판(2026-12-07)·꺼짐 판(2026-12-08). `showsBibleSearchPanel`이 참일 때만 뜻이 있다.
    /// 조립 지점이 열 때 정하고 판을 닫을 때(`closeBibleSearchPanel`) `.results`로 되돌린다 — 열린 동안은 바꾸지 않는다(얼림).
    /// 플래그 둘(단어 없음·꺼짐)이 아니라 값 하나인 이유: 두 안내 판이 동시에 켜지는 뜻 없는 상태를 만들 수 없게.
    public var bibleSearchPanelContent: BibleSearchPanelContent = .results
    /// 패널 머리 칩에 보이는 검색어 — 캐스케이드가 실제로 맞춘 구절이다.
    public var bibleSearchQuery: String
    /// 패널에 그릴 결과 행들 (랭킹 순). 조립 지점이 본문을 읽어 미리보기까지 만들어 넣는다.
    public var bibleSearchRows: [BibleSearchRow]
    /// 판 위 줄의 「처음 찾은 말 + 낱말들」 고르기(v1.6.0, PDR `bible-search-word-chips.md`). nil이면 칩 없음 — 판은 낱말 칩 전과 같다.
    /// 판을 열 때 조립 지점이 주 스레드 밖에서 세어 **한 번에** 넣고(그동안 nil), 판을 닫으면 비운다. 고른 칩 번호도 이 값이 쥔다
    /// (넣는 길이 칩마다 달라 조립 지점이 알아야 한다). 낱말·수는 사용자 입력에서 나온다 — 화면에만 쓴다.
    public var bibleSearchWordChips: BibleSearchWordChoices?

    // MARK: - 채움글 후보 고르기 (U7 — 칩 길게 누르기)

    /// 자판 대신 겹치는 후보 패널을 보여줄지 — 다른 패널과 동시에 켜지 않는다(조립 지점이 닫고 연다).
    public var showsSnippetCandidatesPanel: Bool
    /// 패널 행 — 조립 지점이 **열 때 한 번** `SnippetMatcher.candidates(...)`로 만들어 넣고, 닫으면 비운다
    /// (칩은 개수만 들고 본문은 들지 않는다 — 10-6 ① · ⑧ 메모리). 첫 행 = 칩 후보(순서 계약).
    public var snippetCandidates: [SnippetCandidate]

    // MARK: - 이모지 칩 고르기 (v1.5.0 — 칩 길게 누르기, PDR `emoji-chip-alternatives.md`)

    /// 자판 대신 이모지 고르는 패널 — nil이면 닫힘. 조립 지점이 **열 때 한 번** 만들어 넣고 닫으면 비운다.
    /// 다른 패널과 동시에 켜지 않는다(조립 지점이 닫고 연다)
    public var emojiAlternatives: EmojiAlternativesPanel?

    // MARK: - 채움글 찾기 (v1.6.0, PDR `snippet-search-tool.md`)

    /// 자판 대신 채움글 찾기 판 — nil이면 닫힘. 판 종류·고른 칩·줄이 모두 이 값 안에 있다. 다른 패널과 동시에 켜지 않는다(조립 지점이 닫고 연다).
    /// ★ 찾은 말은 사용자 입력에서 왔다 — 화면에만 쓰고 저장·기록하지 않는다
    public var snippetSearchPanel: SnippetSearchPanel?
    /// 도구 줄 채움글 찾기 자리의 개수(2026-12-21 사장님 결정) — **nil이면 개수 없음**(평소 아이콘). 지금 누르면 목록 판 '전체' 칩에 보일 수다.
    /// 조립 지점이 예약된 찾기(`TailSearchScheduler`)의 결과를 넣는다. 뷰는 도구 줄에서만 그린다(추천단어 줄에는 없다 — 2026-12-17 결정)
    public var snippetSearchCount: Int?

    // MARK: - 자판 위치 (v1.5.0 W·P)

    /// 키패드를 어디에 그릴지 — 조립 지점이 `KeypadPlacementRule`(화면 판정)과 기억한 위치로 정해 넣는다.
    /// `keypadWidth`가 있으면 키패드만 그 폭으로 한쪽에 붙이고 반대쪽을 비워 둔다(가운데면 양쪽을 비워 가운데에 — 14절 R2. 빈자리에 버튼은 없다 — PDR 15절).
    /// 툴바·패널은 화면 폭 그대로다. 툴바 「한 손 키보드」 도구 아이콘은 이 값이 **누르면 갈 위치**(`toolDestination` — 2026-12-07부터, 아이폰 세로는 가운데를 건너뜀 — 16절)를 그리고,
    /// VoiceOver 값은 `position`(지금 위치)을 읽는다.
    /// 높이(`keyboardHeight`)는 조립 지점이 **같은 값**으로 다시 건다 — 넓은 화면 작은 키패드면 216 × 폭 / 393(PDR 4-2·14절 R6).
    public var keypadPlacement: KeypadPlacement

    // MARK: - 배경 모양 (v1.6.0 펼친 듀오, PDR `duo-unfolded.md`)

    /// 펼친 듀오인가 — 조립 지점이 높이·안전 여백과 같은 판정으로 넣는다(바뀔 때만)
    public var isUnfoldedPhone: Bool = false
    /// 배경을 어떤 모양으로 칠하나 — 펼침·테마·모드·'키만 테마 색'에서 바로 낸다. 따로 담지 않아 하나만 바뀌어도 어긋나지 않는다
    public var backdrop: KeyboardBackdrop {
        .style(isUnfoldedPhone: isUnfoldedPhone, themeID: themeSpec.id, appearance: appearance, keysOnly: themeColorsKeysOnly)
    }

    public init(
        layout: LayoutDefinition,
        isShifted: Bool = false,
        themeSpec: ThemeSpec,
        appearance: Appearance = .system,
        themeColorsKeysOnly: Bool = false,
        keyboardHeight: CGFloat = 216,
        showsKeyPreview: Bool = true,
        needsInputModeSwitchKey: Bool = false,
        fillsAvailableWidth: Bool = false,
        snippetSuggestion: SnippetSuggestion? = nil,
        wordSuggestions: [WordSuggestionCandidate] = [],
        pasteSuggestion: PasteSuggestion? = nil,
        toolPages: [[ToolbarTool?]] = [],
        toolPage: Int = 0,
        showsEmojiPanel: Bool = false,
        emojiBadgeCount: Int? = nil,
        recommendedEmojis: [String] = [],
        recentEmojis: [String] = [],
        recentEmojisEnabled: Bool = true,
        showsClipboardPanel: Bool = false,
        clipboardEntries: [String] = [],
        clipboardHistoryEnabled: Bool = true,
        returnKey: ReturnKeyFace? = nil,
        bibleMatchCount: Int? = nil,
        showsBibleSearchPanel: Bool = false,
        bibleSearchQuery: String = "",
        bibleSearchRows: [BibleSearchRow] = [],
        showsSnippetCandidatesPanel: Bool = false,
        snippetCandidates: [SnippetCandidate] = [],
        emojiAlternatives: EmojiAlternativesPanel? = nil,
        keypadPlacement: KeypadPlacement = KeypadPlacement(position: .full, kind: .full, keypadWidth: nil)
    ) {
        self.layout = layout
        self.isShifted = isShifted
        self.themeSpec = themeSpec
        self.appearance = appearance
        self.themeColorsKeysOnly = themeColorsKeysOnly
        self.keyboardHeight = keyboardHeight
        self.showsKeyPreview = showsKeyPreview
        self.needsInputModeSwitchKey = needsInputModeSwitchKey
        self.fillsAvailableWidth = fillsAvailableWidth
        self.snippetSuggestion = snippetSuggestion
        self.wordSuggestions = wordSuggestions
        self.pasteSuggestion = pasteSuggestion
        self.toolPages = toolPages
        self.toolPage = toolPage
        self.showsEmojiPanel = showsEmojiPanel
        self.emojiBadgeCount = emojiBadgeCount
        self.recommendedEmojis = recommendedEmojis
        self.recentEmojis = recentEmojis
        self.recentEmojisEnabled = recentEmojisEnabled
        self.showsClipboardPanel = showsClipboardPanel
        self.clipboardEntries = clipboardEntries
        self.clipboardHistoryEnabled = clipboardHistoryEnabled
        self.returnKey = returnKey
        self.bibleMatchCount = bibleMatchCount
        self.showsBibleSearchPanel = showsBibleSearchPanel
        self.bibleSearchQuery = bibleSearchQuery
        self.bibleSearchRows = bibleSearchRows
        self.showsSnippetCandidatesPanel = showsSnippetCandidatesPanel
        self.snippetCandidates = snippetCandidates
        self.emojiAlternatives = emojiAlternatives
        self.keypadPlacement = keypadPlacement
    }
}

/// 리턴 키 표시 — 라벨(검색·보내기…) 또는 심볼(✓). 둘 다 nil이면 기본.
public struct ReturnKeyFace: Equatable, Sendable {
    public let label: String?
    public let symbol: String?

    public init(label: String? = nil, symbol: String? = nil) {
        self.label = label
        self.symbol = symbol
    }

    public static let done = ReturnKeyFace(symbol: "checkmark")
    public static func text(_ label: String) -> ReturnKeyFace { ReturnKeyFace(label: label) }
}
