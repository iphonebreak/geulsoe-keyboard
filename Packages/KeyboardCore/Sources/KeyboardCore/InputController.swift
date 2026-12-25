import Foundation
import HangulEngine
import TadakDomain

/// 키 이벤트를 해석해 문서에 반영하는 입력 오케스트레이터. Phase 2의 심장.
///
/// **조합 교체 방식:** `UITextDocumentProxy`에는 marked text API가 없다. 조합 중인
/// 글자는 "직전 composing 글자 수만큼 지우고 새로 넣기"로 표현한다. 이 delete/insert
/// 시퀀스가 정확한지가 이 타입의 핵심 계약이고, 테스트가 그 시퀀스를 그대로 검증한다.
/// 천지인의 pending 문자(`ㆍ`/`ᆢ`)도 이 조합 영역의 일부다 — 오토마타 조합 글자
/// 뒤에 붙여 표시하고, 교체할 때 함께 지운다.
///
/// **백스페이스 두 방식:** 키 재생 자판(천지인)은 조합 run 동안의 키 로그를 유지하고
/// 백스페이스마다 마지막 키를 빼고 처음부터 재생한다 — 도깨비불 역행(가니 → 간)과
/// pending 복원(고 → ㄱㆍ)이 이 방식으로만 나온다. 나머지 자판은 오토마타의 자모
/// 단위 삭제를 쓴다. run은 확정 시점(공백·리턴·이동·자판 전환·sync)마다 끝난다.
///
/// 핫패스 규칙: 이 경로에는 계층간 DTO 변환을 두지 않는다 (PDR 참조).
@MainActor
public final class InputController {

    public private(set) var mode: InputMode
    public private(set) var shift: ShiftState = .off
    /// 기호 자판에 들어오기 직전의 문자 모드 — 기호에서 나갈 때 여기로 돌아간다.
    /// **읽기 전용 공개**(키패드 개정 2026-09-28): 조립 지점이 키패드 문자 복귀 키 라벨(「가」/「ABC」)을
    /// 여기서 정한다(`LayoutDefinition.layout(... letterMode:)`). 기호·키패드·숫자 패드에 있을 때만 뜻이 있다
    public private(set) var letterMode: InputMode = .hangul

    /// 지금 문자 자판의 언어 — 기호·키패드·숫자 패드에서는 나갈 때 돌아갈 언어
    public var letterLanguage: LetterLanguage {
        (mode.isLetter ? mode : letterMode) == .english ? .english : .hangul
    }

    /// 문서 쓰기는 전부 이 계수기를 지난다 — `documentRevision`(D17)
    private let revisionCounter: RevisionCountingOutput
    private var output: TextOutput { revisionCounter }
    /// 마지막 이모지 칩 삽입 직후의 `documentRevision` — 그 뒤 문서가 안 바뀐 채 온 이모지 칩 탭은 퇴장 중 더블탭이다
    /// (`replaceCurrentWord`의 둘째 층). 값은 정수뿐이다 — 넣은 글자는 기억하지 않는다
    private var revisionAfterEmojiChip: Int?
    /// 마지막 채움글 삽입 직후의 `documentRevision` — 문서가 그대로인 동안 채움글 칩·삽입을 보류한다(K1, `ReplacementGate.holdsSnippets`).
    /// 정수뿐이다 — 넣은 본문은 기억하지 않는다
    private var revisionAfterSnippetInsertion: Int?
    private var automaton = HangulAutomaton()
    private var hangulSource: JamoSource
    /// 문서에 들어가 있는 조합 중 글자 수 (교체 시 지울 개수). pending 문자 포함.
    private var composingCount = 0
    private var clock: () -> TimeInterval

    /// 백스페이스 재생용 키 로그 (`prefersKeystrokeReplayBackspace` 자판만 쌓는다)
    private var keystrokeLog: [(key: String, time: TimeInterval)] = []
    /// 로그 시작 이후 문서에 확정된 글자 수 — 재생 시 함께 걷어낼 범위
    private var runCommittedCount = 0
    /// 로그 상한. 넘으면 **이번 run이 끝날 때까지** 로그를 버리고 자모 단위
    /// 백스페이스로 폴백한다. run 중간부터 시작하는 부분 로그로 재생하면
    /// 걷어낼 범위와 재생 결과가 어긋나 확정된 텍스트까지 파괴된다.
    /// run은 공백마다 끝나므로 실사용에서 닿을 일이 거의 없다.
    private let keystrokeLogLimit = 128
    private var keystrokeLogOverflowed = false

    /// 채움글 단축어 매칭용 확정 텍스트 꼬리. 문서가 아니라 이 파이프라인이 직접 추적한다 —
    /// 300자 문맥 제한·호스트별 프록시 편차와 무관해진다 (PDR snippet-autocomplete).
    /// 메모리에만 있고 48자 상한. 로그·파일·네트워크로 내보내지 않는다 (보안 규칙).
    private var committedTail = ""
    private let committedTailLimit = 48
    /// `committedTail`의 **앞이 잘렸나**(48자 상한으로 줄 중간에서 시작하나) — 채움글 단어 경계가 꼬리 맨 앞 글자의 앞을 모르는 경우다.
    /// 앞을 버릴 때와 빈 꼬리에서 ⌫가 추적하지 않은 앞 글자를 지울 때(`deleteCommittedCharacter`) 참이 되고,
    /// 새 줄(리턴·여러 줄 본문 삽입)이나 문맥을 모르는 sync(nil)에서 거짓이 된다. 문맥이 있는 sync는 문서로 다시 적는다. 내용은 담지 않는다.
    private var committedTailIsTruncated = false
    /// 후보 선택·채움글 삽입 직후 참 — 꼬리 끝 단어는 이미 처리됐으므로 다음 공백/리턴이
    /// 같은 단어를 다시 학습으로 보내면 안 된다 (이중 카운트·스니펫 본문 학습 방지).
    /// 타이핑·백스페이스로 단어가 변하면 해제된다.
    private var suppressesNextWordCommit = false

    /// 외부 텍스트(붙여넣기·인증번호·이모지) 삽입 후 첫 단어 확정까지 학습을 막는다.
    /// `suppressesNextWordCommit`은 타이핑이 이어지면 풀리지만, 붙여넣은 텍스트에 한글을
    /// 이어 쳐 만들어진 run은 클립보드 유래 조각을 포함하므로 학습 저장소에 들어가면
    /// 안 된다 (보안 규칙 — 리뷰 반영). 공백/리턴에서 1회 소비된다.
    private var blocksLearningUntilSeparator = false
    /// 영어 학습만 막는 깃발(v1.5.0) — 문서에서 꼬리를 다시 세웠는데 꼬리가 **영어 run**으로 끝나면 켠다(그 run은 이 키보드로 친 것이
    /// 아닐 수 있다). 한글 깃발과 나눈 이유: 하나로 합치면 바깥 영어 바로 뒤에 친 한글 단어의 학습까지 막혀 한글 동작이 바뀐다
    /// (안드로이드 글쇠 `english-learning.md` 9-2절에서 실제로 난 구멍). 공백/리턴에서 한글 깃발과 함께 소비된다.
    private var blocksLatinLearningUntilSeparator = false

    /// 공백이 쓴 학습 깃발(리뷰 반영 2026-11-26) — 공백을 넣은 뒤 **문서가 그대로인 동안** 산다(시프트·한영처럼 문서를 안 바꾸는 키는
    /// 넘어간다). 다음 ⌫가 바로 그 공백을 지우면 공백 직전 상태를 되살린다: 막혔던 단어는 다시 막고, 이미 확정을 처리한 단어는 다음
    /// 구분자에서 다시 알리지 않는다(`suppressesNextWordCommit`). 없으면 공백 ⌫ 공백으로 한 번 친 단어가 두 번 확정되고(영어 「두 번
    /// 확정해야 저장」이 한 번 치기로 깨진다), 붙여넣거나 문서에서 온 단어의 막음이 풀려 학습에 들어갔다. 한글·영어 같은 규칙이다.
    /// 문서를 바꾼 입력이 끼면(글자를 치고 지움) 되살리지 않는다 — 사용자가 그 단어를 다시 확정한 것으로 본다
    private struct SpaceLearningMemo {
        let blocksLearning: Bool
        let blocksLatinLearning: Bool
        /// 공백을 넣은 직후의 꼬리와 문서 변경 번호 — ⌫ 직전이 둘 다 그대로이고 ⌫ 뒤 꼬리가 공백 하나 뺀 것일 때만 되살린다
        let tailAfterSpace: String
        let revisionAfterSpace: Int
    }
    private var spaceLearningMemo: SpaceLearningMemo?

    /// 스페이스 두 번 → ". " 치환. 조립 지점이 설정으로 갱신한다.
    public var doubleSpacePeriod = true
    /// 숫자·기호 자판 모양 — 「123」이 어느 자판으로 들어갈지만 정한다. 조립 지점이 설정으로 갱신한다
    /// (PDR `number-symbol-keypad.md` 4-2절). 네 자판의 「123」 키는 그대로 `.symbols`를 낸다.
    public var symbolKeyboardStyle: SymbolKeyboardStyle = .qwerty
    /// 더블스페이스 인정 시간. 고정값 — 시스템 키보드 체감에 맞췄다.
    private let doubleSpaceTimeout: TimeInterval = 0.35
    /// 마지막 키가 스페이스였을 때 그 시각. 다른 입력이 끼면 nil.
    private var lastSpaceTimestamp: TimeInterval?

    /// 연타 키(`KeyEvent.multiTap` — 키패드 숫자 페이지의 `.,*/`·`-+`) 인정 시간. **설정이 아닌 상수**다 —
    /// 천지인 연타 기본값(`KeyboardSettings.cheonjiinTimeout` 0.8초)과 같은 감각으로 맞췄다. 천지인 설정을 따라가게
    /// 묶지 않은 이유: 그 슬라이더는 천지인일 때만 보이고, 이 키는 자판 종류와 무관하게 키패드형에만 있다.
    private let multiTapTimeout: TimeInterval = 0.8
    /// 진행 중인 연타 — 그 키의 글자 목록, **지금 문서에 들어가 있는 글자**의 순번, 마지막 탭 시각.
    /// 끊기는 조건: 시간 초과 · 다른 이벤트 · 조합 확정 경로(툴바 도구·후보·붙여넣기) · 모드/입력란 변경 ·
    /// sync(단, **메아리**는 봐준다 — `syncWithDocument` 주석). 끊긴 뒤에는 첫 글자부터 새로 넣는다.
    private var multiTapState: (characters: [String], index: Int, time: TimeInterval)?

    /// 자동 대문자 규칙 — 조립 지점이 입력란 `autocapitalizationType`과 설정을 합쳐 넣는다
    /// (PDR auto-capitalization). 영어 모드에서만 동작하고, 바뀌면 즉시 다시 판정한다.
    public var autoCapitalization: AutoCapitalization = .none {
        didSet { if autoCapitalization != oldValue { updateAutoCapitalization() } }
    }
    /// 자동 대문자를 멈춰 둔다 — 새 칸의 정보를 기다리는 동안(`FieldTraitsTracker.isWaiting`)에는 새로 켜지도, 켜 둔 것을 끄지도 않는다.
    /// 그 사이 커서 앞 글이 비어 오는데 규칙은 아직 앞 칸의 것이라, 판정하면 대문자 자판이 스친다. 풀면 바로 다시 판정한다
    public var holdsAutoCapitalization = false {
        didSet { if oldValue, !holdsAutoCapitalization { updateAutoCapitalization() } }
    }
    /// 지금의 `.once`가 자동 규칙이 켠 것인가. 사용자가 켠 시프트는 규칙이 끄지 않고,
    /// 자동으로 켠 것은 시프트 한 번 탭으로 꺼진다(캡스락으로 가지 않는다) — Apple과 동일.
    private var isAutoShifted = false

    /// 입력란 리턴 키가 `.default`인가 — 조립 지점이 `returnKeyType == .default`로 넣는다(B2-A, PDR return-backspace-context).
    /// 참일 때만 ⏎ 직전 줄 끝을 자동 대문자용으로 기억한다. `.search`·`.go`·`.send`·`.done` 등은 ⏎가 줄바꿈이 아니라
    /// 제출일 수 있어 기억하지 않는다(= 지금 동작). 기본 거짓 — 조립 지점이 안 넣으면 B2-A는 꺼져 있다
    public var returnKeyIsDefault = false

    /// B2-A — ⏎ 직전 줄 끝(되살린 앞부분 + 꼬리, 48자). **⏎ 바로 다음 키 하나에만 산다** — 그 키가 빈 꼬리를 지우는 ⌫면
    /// `capitalizationPrefix`로 넘어가고, 다른 키·문맥 sync면 버린다. 메모리에만 있고 내보내지 않는다(보안 규칙)
    private var returnSnapshot: String?
    /// B2-A — ⏎⌫로 되살린 줄 앞부분. **자동 대문자 판정(`updateAutoCapitalization`)과 다음 ⏎의 스냅샷만 읽는다** — `committedTail`·
    /// `textTail`·잘림·추천단어·채움글 칩·학습은 읽지도, 이것을 꼬리로 되돌려 놓지도 않는다(불변식 C7). 제출형 입력란에서
    /// ⌫가 줄바꿈이 아닌 글자를 지웠어도 꼬리 길이로 문서를 지우는 경로(`completeWord`·칩)가 틀리지 않게 하려는 것이다.
    /// 같은 줄이 이어지는 동안 산다 — 문맥 sync·⏎·꼬리를 넘는 ⌫·꼬리 앞 버림·여러 줄 본문 삽입에서 버린다
    private var capitalizationPrefix: String?
    /// B2-C — ⏎가 줄바꿈을 넣었음이 문서로 보였을 때(G1 = G0+줄바꿈)의 ⏎ 직전 문맥 G0. **⏎ 바로 다음 키 하나에만** 산다(`returnSnapshot`과 같은
    /// 수명). 그 키가 빈 꼬리를 지우는 ⌫이고 ⌫ 직전 재읽기·직후 읽기가 맞으면 꼬리를 **문서 문맥으로** 다시 세운다 — 문서 근거 sync와 같은
    /// 취급이라 C7(스냅샷은 자동 대문자 전용) 대상이 아니다. 메모리에만 있고 내보내지 않는다(보안 규칙)
    private var newlineEvidence: String?
    /// ⌫ 길게 누르기 — 살아 있는 누름 세대(손 뗀 뒤 큐에 남은 박자를 막는다, PDR `backspace-word-acceleration.md` 3-4)
    private var backspaceHolds = BackspaceHoldGate()
    /// ⌫ 길게 누르기 — 살아 있는 누름의 단어 단계 상태(사슬·불일치 수·꺼짐). 문맥은 메모리에서 비교만 하고 누름이 끝나면 버린다
    private var backspaceSession: BackspaceHoldSession?

    public init(
        output: TextOutput,
        hangulSource: JamoSource = DubeolsikSource(),
        startsInHangul: Bool = true,
        clock: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }
    ) {
        self.revisionCounter = RevisionCountingOutput(base: output)
        self.hangulSource = hangulSource
        self.mode = startsInHangul ? .hangul : .english
        self.clock = clock
    }

    /// 이 컨트롤러가 문서에 글자를 넣거나 지운 횟수 — 조립 지점이 입력 하나 앞뒤로 비교해 **문서 글자가 실제로
    /// 바뀌었는가**를 안다(이모지 칩 탭 뒤 숨김 해제, PDR emoji-word-suggestion D17). ⇧·한영·123·페이지 전환·천지인
    /// 이동처럼 문서를 안 바꾸는 키는 세지 않는다 — 키 종류 목록이 아니라 실제 쓰기를 세므로 새 키가 생겨도 맞다.
    /// 호스트가 바꾼 문서(sync)는 세지 않는다(우리 쓰기가 아니다).
    public var documentRevision: Int { revisionCounter.revision }

    /// K1 — 채움글을 넣은 뒤 아직 문서가 안 바뀌었나(다음 사용자 편집 전). 참이면 채움글 칩·U7·성경 배지를 띄우지 않고
    /// `insertSnippet`도 거절한다 — 조립 지점의 표시와 이 거절이 같은 식(`ReplacementGate`)이다
    public var holdsSnippetsAfterInsertion: Bool {
        ReplacementGate.holdsSnippets(revisionAfterSnippetInsertion: revisionAfterSnippetInsertion, documentRevision: documentRevision)
    }

    /// K4 — 호스트 문서에 선택 영역이 있나(유무만). 조립 지점이 후보 표시를 가를 때도 이 값을 쓴다
    public var hasSelectedText: Bool { output.hasSelectedText }

    /// 지금 조합 중인가. 툴바 모드 전환(`ToolbarState.textDidChange`)의 입력이 된다.
    /// 천지인의 pending 점만 떠 있는 상태도 조합 중으로 본다.
    public var isComposing: Bool {
        automaton.isComposing || !hangulSource.pendingText.isEmpty
    }

    /// 채움글 매칭 대상 — 확정 꼬리 + 조합 중 글자 + pending 문자.
    /// "절"이 아직 조합 중일 때도 후보가 떠야 하므로 조합분을 포함한다.
    public var textTail: String {
        committedTail + automaton.composingText + hangulSource.pendingText
    }

    /// `textTail`의 앞이 잘렸나 — 참이면 꼬리 맨 앞 글자의 앞을 모른다. 조립 지점이 채움글 매처(칩·U7 목록)에 같은 값을 넘긴다
    /// (단어 경계, PDR `snippet-shortcut-terms.md` 7절).
    ///
    /// ★ **문맥을 모르는 경우(sync(nil) — 빈 입력란·커서 도구 이동)는 잘림으로 보지 않는다.** 빈 입력란에서
    /// `documentContextBeforeInput`이 nil로 와 같은 길을 타므로, 잘림으로 보면 입력란 첫 단축어(「주소」만 친 경우)가 막힌다.
    /// 커서 도구 이동 뒤에는 호스트가 곧 textDidChange로 실제 꼬리를 다시 세운다.
    /// ★ 반대로 **꼬리를 다 지운 뒤에도 참이 남고**(검증 ⓛ2), 빈 꼬리에서 ⌫가 앞 글자(줄바꿈 등)를 지우면 참이 된다(검증 ⓜ1) —
    /// 둘 다 앞 글자를 모르는 경우라 칩을 띄우지 않는 쪽이다. 「꼬리가 비면 잘림 아님」으로 줄이지 않는다.
    public var textTailIsTruncated: Bool { committedTailIsTruncated }

    /// 지금 조합을 확정했다면 될 꼬리와 그 잘림 표시 — `commitComposition()` 뒤의 `textTail`·`textTailIsTruncated`와 같다.
    /// 상태는 바꾸지 않는다(읽기만). 48자 상한 근처에서는 확정이 앞을 버리므로 `textTail`과 다를 수 있다 —
    /// 확정한 뒤 꼬리로 찾는 쪽(채움글 찾기 도구 누름)과 같은 수를 미리 세려면 이 값을 쓴다.
    public var tailAfterCommit: (text: String, isTruncated: Bool) {
        let next = Self.appending(automaton.composingText + hangulSource.pendingText, to: committedTail, limit: committedTailLimit)
        return (next.tail, committedTailIsTruncated || next.droppedFront)
    }

    /// 입력 중인 단어 — 꼬리 끝의 한글 음절 연속 run (조합 중 음절 포함).
    /// 추천단어 매칭의 입력이 된다. 천지인 pending 점(ㆍ)은 음절이 아니라 run을 끊는다.
    public var currentWord: String {
        Self.trailingHangulRun(of: textTail)
    }

    /// **영어 후보 문맥(B5 C4)** — 영어 모드이거나, 영어에서 들어간 기호·키패드 자판. 한글에서 「123」으로 들어간 경우는 아니다
    public var isEnglishSuggestionContext: Bool {
        mode == .english || ((mode.isSymbols || mode.isKeypadPad) && letterMode == .english)
    }

    /// 입력 중인 영어 단어 run(B5 E1·E2) — 영어 문맥이고 꼬리 끝이 한글 run이 아닐 때만(C8 — 한글 run 우선).
    /// 원본 그대로(대소문자·굽은 아포스트로피) — 지울 길이·탭 정합 검사의 기준이다
    public var currentLatinWord: String? {
        guard isEnglishSuggestionContext, currentWord.isEmpty else { return nil }
        return LatinWordRun.run(inTail: textTail, isTruncated: committedTailIsTruncated)
    }

    /// 공백·리턴·후보 선택으로 단어가 확정될 때 호출된다 (한글 2자 이상만).
    /// 조립 지점이 학습 엔진에 연결한다 — secure 필드 제외는 조립 지점 책임.
    public var onWordCommitted: ((String) -> Void)?
    /// 공백·**기본 리턴**(`returnKeyIsDefault`)으로 영어 run이 확정될 때(v1.5.0 영어 학습) — 원본 run 그대로(대소문자·굽은 아포스트로피).
    /// 제출형 리턴(검색·이동·보내기)·영어 후보 탭·붙여넣기/채움글 뒤 첫 구분자에서는 부르지 않는다.
    /// 거름망·사전 거름은 엔진, 막는 칸·비밀번호 칸은 조립 지점 책임
    public var onLatinWordCommitted: ((String) -> Void)?

    /// 활성 자판 변경 시 조립 지점이 호출한다. 진행 중인 조합은 확정된다.
    public func setHangulSource(_ source: JamoSource) {
        commitComposition()   // 연타도 여기서 끊긴다
        hangulSource = source
    }

    // MARK: - 입력란 특성 (PDR field-traits-and-live-settings)

    /// 숫자 전용 입력란 진입/이탈. `kind`가 있으면 숫자 패드 모드로, nil이면 들어오기 전
    /// 문자 모드로 돌아간다 (이미 문자 모드면 그대로). 조합은 확정된다.
    public func setNumberPad(_ kind: NumberPadKind?) {
        multiTapState = nil
        if let kind {
            guard mode != .numberPad(kind) else { return }
            commitComposition()
            if mode.isLetter { letterMode = mode }
            mode = .numberPad(kind)
            shift = .off
        } else if mode.isNumberPad {
            commitComposition()
            mode = letterMode
        }
        updateAutoCapitalization()
    }

    /// 문자 자판의 언어를 정한다 — 입력란이 영어를 요구하거나 기억한 언어로 되돌릴 때(판정은 `StartLanguageRule`).
    /// 숫자 패드·기호·키패드에서는 화면을 그대로 두고 나갈 때 돌아갈 언어만 바꾼다. 같은 언어면 조합을 끊지 않는다.
    /// 사용자는 이후 한영 키로 자유롭게 바꿀 수 있다.
    public func setLetterLanguage(_ language: LetterLanguage) {
        multiTapState = nil   // 입력란 특성이 바뀌었다 — 다른 입력란이다
        let target: InputMode = language == .english ? .english : .hangul
        if !mode.isLetter {
            letterMode = target
        } else if mode != target {
            commitComposition()
            mode = target
            shift = .off
        }
        updateAutoCapitalization()
    }

    // MARK: - 키 이벤트

    public func handle(_ event: KeyEvent) {
        // 한글 자판의 글자 키는 소스 판단을 **먼저** 받는다 — 「무동작」(나랏글 획·쌍이 바꿀 것이 없을 때)이면 여기서 끝내고
        // 더블스페이스 연쇄·연타·⏎ 기억·학습 억제·시프트·자동 대문자·문서 변경 번호를 건드리지 않는다(설계 naratgeul.md 3-3절).
        // 소스 판단은 문서를 건드리지 않으므로 순서를 앞당겨도 세 자판의 결과는 같다(`ThreeLayoutControllerGoldenTests`)
        var accepted: AcceptedHangulKey?
        if case .character(let key) = event, mode == .hangul {
            let result = acceptHangulKey(key)
            if result.isIgnored { return }
            accepted = result
        }
        // 스페이스가 아닌 모든 이벤트는 더블스페이스 연쇄를 끊는다
        if case .space = event {} else { lastSpaceTimestamp = nil }
        // 연타 키가 아닌 모든 이벤트는 연타를 끊는다(모드 전환·페이지 넘김·⌫ 포함)
        if case .multiTap = event {} else { multiTapState = nil }
        // B2-A ⏎ 직전 기억은 ⏎ 바로 다음 키 하나에만 산다 — ⌫면 아래에서 쓰고, 다른 키면 여기서 버린다
        let returnSnapshot = self.returnSnapshot
        self.returnSnapshot = nil
        let newlineEvidence = self.newlineEvidence
        self.newlineEvidence = nil
        switch event {
        case .character(let key): handleCharacter(key, accepted: accepted)
        case .backspace: handleBackspace(returnSnapshot: returnSnapshot, newlineEvidence: newlineEvidence)
        case .space: handleSpace()
        case .return:
            commitComposition()
            notifyWordCommitted(learnsLatin: returnKeyIsDefault)
            // B2-A — 리턴 키가 `.default`면 ⏎가 줄바꿈일 가능성이 높다. 줄 끝을 자동 대문자용으로만 기억한다(C7)
            let lineBeforeReturn = returnKeyIsDefault
                ? String(((capitalizationPrefix ?? "") + committedTail).suffix(committedTailLimit)) : nil
            // B2-C — ⏎ 직전 문맥 G0와 직후 G1. G1 = G0+줄바꿈이 **즉시** 보일 때만 증거로 둔다(제출형·비움·낡은 값·nil이면 없음)
            let contextBeforeReturn = returnKeyIsDefault ? output.documentContextBeforeInput : nil
            output.insertText("\n")
            let insertedNewline = contextBeforeReturn.map { output.documentContextBeforeInput == $0 + "\n" } ?? false
            // 단축어는 줄을 넘지 않는다 — 꼬리를 새 줄에서 다시 시작한다
            committedTail.removeAll()
            committedTailIsTruncated = false
            capitalizationPrefix = nil
            self.returnSnapshot = lineBeforeReturn
            self.newlineEvidence = insertedNewline ? contextBeforeReturn : nil
        case .shift: handleShift()
        case .toggleLanguage:
            commitComposition()
            if mode.isSymbols || mode.isKeypadPad {
                // 기호 자판의 한영 키(지구본을 한영에 합친 기기, 1.4.0) — 애플 지구본이 기호 화면에서 하듯 들어오기 전과
                // **다른 언어의 문자 자판**으로 간다. `letterMode`는 문자 자판에서는 뜻이 없고, 다음에 기호로 들어갈 때 다시 적힌다
                mode = (letterMode == .hangul) ? .english : .hangul
            } else {
                mode = (mode == .hangul) ? .english : .hangul
            }
            shift = .off
        case .symbols:
            commitComposition()
            // ★ 키패드형도 복귀 조건에 넣는다 — `isSymbols`(쿼티형 두 페이지)만 보면 키패드의 「ABC」가
            //   else로 빠져 **키패드를 `letterMode`에 적고 쿼티형 기호로** 가 버린다(반론자1 급소⑥-2).
            //   `isSymbols`의 뜻은 넓히지 않는다 — 쿼티형 경로도 그 술어를 지난다.
            if mode.isSymbols || mode.isKeypadPad {
                // 기호 자판(어느 페이지든)에서 누르면 들어오기 전 문자 모드로 돌아간다
                mode = letterMode
            } else {
                letterMode = mode
                // 들어갈 모드만 설정으로 고른다 — 조합 확정·천지인 리셋은 위 `commitComposition()` 한 곳이 맡는다
                mode = symbolKeyboardStyle == .keypad ? .keypadPad(page: 0) : .symbols
            }
            shift = .off
        case .symbolsAlternate:
            commitComposition()
            // 123 ↔ #+= 페이지 전환 — 문자 모드에서는 무의미하므로 무시
            if mode.isSymbols {
                mode = (mode == .symbolsAlternate) ? .symbols : .symbolsAlternate
            }
        case .keypadPageNext, .keypadPagePrevious:
            commitComposition()
            // 키패드형 한 키 순환 — 탭 = 다음(마지막 → 처음), 길게 = 이전(처음 → 마지막). 다른 모드에서는 무시
            if case .keypadPad(let page) = mode {
                let count = LayoutDefinition.keypadPageCount
                let step = event == .keypadPageNext ? 1 : -1
                mode = .keypadPad(page: ((page + step) % count + count) % count)
            }
        case .advance:
            // 천지인 이동(→) — 공백 없이 조합만 확정한다 (실측 스펙)
            commitComposition()
        case .spacer:
            break  // 스페이서 — 배열 정렬용, 입력 없음
        case .multiTap(let characters):
            handleMultiTap(characters)
        }
        // 시프트 탭은 사용자의 결정이라 다시 판정하지 않는다 — 판정하면 방금 끈 시프트가 도로 켜진다
        if event != .shift { updateAutoCapitalization() }
    }

    /// 커서 이동·필드 전환·앱 전환 시 호출한다 (`textDidChange` 경로).
    ///
    /// 문서 쪽 상태와 우리 조합 상태가 어긋났으므로, 조합을 **문서에 이미 있는 그대로**
    /// 확정 처리하고 내부 상태만 비운다. 지우거나 다시 넣지 않는다 — 커서가 이미
    /// 다른 곳에 가 있어 교체 방식이 오히려 문서를 훼손한다.
    ///
    /// - Parameter documentTail: 커서 앞 문서 텍스트(`documentContextBeforeInput`, 없으면 nil).
    ///   있으면 꼬리를 여기서 **다시 세운다** — 호스트가 우리 백스페이스에 반응해 보내는
    ///   textDidChange가 꼬리를 날려 "…3절"의 "절"을 지웠다 다시 치면 채움글이 안 뜨던 문제
    ///   (2026-09-03). 문서가 우리 조합 글자로 끝나 있으면(= 우리 편집의 메아리) 조합 상태도
    ///   유지한다 — 단 손으로 커서를 같은 줄 앞쪽의 같은 글자 뒤로 옮긴 것이면 끊는다(v1.5.0, `isCursorMove`).
    ///   문서에서 가져온 꼬리 끝 단어는 사용자가 이 키보드로 친 것이 아닐 수 있어
    ///   다음 구분자까지 학습을 막는다.
    public func syncWithDocument(documentTail: String? = nil) {
        // 연타는 **메아리만** 봐준다(사장님 결정 2026-09-28) — 연타 두 번째부터는 ⌫ 1 + 삽입이라, 우리 ⌫에 반응해
        // textDidChange를 보내는 호스트(아래 주석)에서 끊으면 세 번째 탭이 새 「.」가 된다. 문서가 **방금 넣은 연타
        // 글자로 끝나면** 우리 편집의 메아리로 보고 이어 간다(조합 글자 메아리 규칙과 같은 모양). nil(커서 도구)이나
        // 다른 끝이면 끊는다. 손으로 커서를 같은 줄 앞쪽의 **같은 기호 바로 뒤**로 옮겼으면 끊는다(v1.5.0 — 전에는 옮긴 자리의
        // 기호가 바뀌었다). 판정과 남은 한계는 `isCursorMove` 주석
        let keptMultiTap = multiTapState.flatMap { state -> (characters: [String], index: Int, time: TimeInterval)? in
            guard let documentTail, documentTail.hasSuffix(state.characters[state.index]),
                  !isCursorMove(documentTail: documentTail, tracked: committedTail) else { return nil }
            return state
        }
        defer { multiTapState = keptMultiTap }
        // B2-A — 문맥 sync가 오면(메아리·커서 이동·필드 전환·secure 진입·등장) 기억을 버린다. 문서가 오면 문서가 답이고,
        // 문맥이 없으면(nil) 커서가 어디 갔는지 모른다 — 기존 sync(nil) 계약(잘림 아님)은 아래 그대로다
        returnSnapshot = nil
        capitalizationPrefix = nil
        newlineEvidence = nil
        let composing = automaton.composingText + hangulSource.pendingText
        if let documentTail, !composing.isEmpty, documentTail.hasSuffix(composing) {
            // 문서 = 확정 + 우리 조합 그대로. 상태는 살리고 확정 꼬리만 문서 기준으로 보정한다.
            // ★ 단, 손으로 커서를 같은 줄 앞쪽의 **같은 글자 바로 뒤**로 옮긴 것이면 메아리가 아니다(v1.5.0) — 이어 가면 다음 자모가
            //   옮긴 자리의 앞 글자를 지우고 합쳐 넣는다(「나가 다 가」에서 첫 「가」 뒤로 옮기고 ㄴ → 「나간 다 가」). 그때는 아래 리셋 길로 간다
            if !isCursorMove(documentTail: documentTail, tracked: committedTail + composing) {
                (committedTail, committedTailIsTruncated) = Self.tailLine(of: String(documentTail.dropLast(composing.count)),
                                                                          limit: committedTailLimit)
                return
            }
        }
        // ★ 조합 글자가 없는 메아리(리뷰 반영 2026-11-26) — 문서 마지막 줄 끝이 **지금 추적 중인 꼬리와 같으면** 우리 편집의 메아리로 보고
        //   학습 상태(두 막음 깃발·`suppressesNextWordCommit`·공백 기억)를 **새로 계산하지 않고 그대로 둔다.** 영어 모드엔 조합 글자가 없어
        //   위 규칙이 안 걸리고, 글자마다·⌫마다 메아리를 보내는 호스트에서 꼬리가 영어로 끝날 때마다 막음 깃발이 켜져 영어 학습이 조용히
        //   꺼졌다. 이미 켜져 있던 막음은 그대로 남으므로 새는 쪽으로 바뀌지 않는다. 그 밖의 리셋(연타·더블스페이스·키 로그·자동 대문자)은
        //   예전 그대로다. 알려진 한계: 같은 줄 내용이 겹치는 자리로 커서를 옮기면(두 줄이 똑같음) 메아리로 본다 — 막음 쪽만 남는다
        let echoesTrackedTail = composing.isEmpty
            && documentTail.map { Self.tailLine(of: $0, limit: committedTailLimit).tail == committedTail } == true
        automaton.reset()
        hangulSource.reset()
        composingCount = 0
        keystrokeLog.removeAll()
        runCommittedCount = 0
        keystrokeLogOverflowed = false
        if !echoesTrackedTail { suppressesNextWordCommit = false }
        lastSpaceTimestamp = nil
        if let documentTail {
            (committedTail, committedTailIsTruncated) = Self.tailLine(of: documentTail, limit: committedTailLimit)
            if !echoesTrackedTail {
                // 커서 앞 단어는 이 키보드로 친 것이 아닐 수 있다 — 첫 구분자까지 학습 제외
                blocksLearningUntilSeparator = !Self.trailingHangulRun(of: committedTail).isEmpty
                blocksLatinLearningUntilSeparator = Self.endsWithLatinRun(committedTail)
                spaceLearningMemo = nil
            }
        } else {
            spaceLearningMemo = nil
            // 커서가 어디로 갔는지 모른다 — 추적해 온 꼬리도 문서와 어긋났으므로 버린다.
            // 잘림으로는 보지 않는다(`textTailIsTruncated` 주석 — 빈 입력란도 이 길이다)
            committedTail.removeAll()
            committedTailIsTruncated = false
            blocksLearningUntilSeparator = false
            blocksLatinLearningUntilSeparator = false
        }
        // 문맥을 모를 때는 시프트를 건드리지 않는다 — 커서 도구 이동 직후 nil sync가 오고 곧
        // textDidChange가 실제 꼬리를 가져오므로, 여기서 판정하면 시프트 키가 깜빡인다
        if documentTail != nil { updateAutoCapitalization() }
    }

    /// 꼬리가 잘렸을 때 「같은 줄 앞쪽」 증거로 보는 가장 짧은 겹침 — 새 커서 앞 줄 끝이 꼬리의 앞부분 이만큼 이상과 같아야 한다.
    /// 짧으면(1~2자) 거절·변형 뒤 문서 끝이 꼬리 첫머리와 우연히 같아 조합을 끊을 수 있다
    private static let truncatedMoveEvidenceLength = 3

    /// 문서 끝이 우리 조합·연타 글자로 끝나는데도 이 sync를 **손으로 커서를 옮긴 것**으로 볼까(v1.5.0, 리뷰 반영).
    /// `documentTail`은 새 커서 앞 문맥(그 글자로 끝남), `tracked`는 추적 중인 같은 자리의 글(확정 꼬리 + 조합 글자, 연타면 확정 꼬리).
    /// 둘 다 참일 때만 옮긴 것이다:
    /// ① **확실히 다르다** — 새 커서 앞 줄과 `tracked`가 서로의 끝이 아니다. 문서 쪽이 짧으면 호스트가 문맥을 짧게 준 것이고,
    ///    `tracked` 쪽이 짧으면 우리가 앞을 모르는 것이다(sync(nil)·잘림) — 옮겼다는 증거가 아니다.
    /// ② **같은 줄 앞쪽이라는 증거** — 꼬리 앞을 버리지 않았으면 새 커서 앞 줄이 `tracked`의 진짜 앞부분이고, 버렸으면 새 커서 앞 줄 끝이
    ///    `tracked`의 앞부분 `truncatedMoveEvidenceLength`자 이상과 같다.
    /// ②가 없는 어긋남은 호스트가 우리가 넣은 글을 **거절하거나 바꿔 넣은** 것일 수 있다(공백·이모지를 막는 입력란, 따옴표 변환) —
    /// 거기서 끊으면 거절될 때마다 다음 글자의 조합이 깨진다(천지인은 ㆍ가 글자로 남는다). 그래서 이어 가고 꼬리만 문서로 고친다.
    /// 알려진 한계(메아리로 본다): 다른 줄로 옮김, 옮긴 자리 앞이 `tracked`의 끝과 같은 꼴(「나가 나가」의 앞 「나가」 뒤), 앞을 모르는 꼬리,
    /// 잘린 꼬리의 첫 두 글자 안쪽. 안드로이드는 편집기의 조합 영역 보고로 가린다(`d7d76dd`) — iOS 프록시에는 그 보고가 없다
    private func isCursorMove(documentTail: String, tracked: String) -> Bool {
        let line = Self.lastLine(of: documentTail)
        if line.hasSuffix(tracked) || tracked.hasSuffix(line) { return false }
        if !committedTailIsTruncated { return tracked.hasPrefix(line) }
        let minimum = Self.truncatedMoveEvidenceLength
        guard tracked.count > minimum else { return false }
        return (minimum..<tracked.count).contains { line.hasSuffix(String(tracked.prefix($0))) }
    }

    private static func lastLine(of text: String) -> String {
        String(text.split(separator: "\n", omittingEmptySubsequences: false).last ?? "")
    }

    /// 문서 꼬리에서 마지막 줄의 끝 `limit`자 — 단축어는 줄을 넘지 않는다는 규칙과 일치.
    /// `truncated`는 마지막 줄이 `limit`자를 넘어 앞을 버렸는가(채움글 단어 경계).
    private static func tailLine(of text: String, limit: Int) -> (tail: String, truncated: Bool) {
        let line = lastLine(of: text)
        return (String(line.suffix(limit)), line.count > limit)
    }

    // MARK: - 문자

    private func handleCharacter(_ key: String, accepted: AcceptedHangulKey?) {
        suppressesNextWordCommit = false
        switch mode {
        case .hangul: handleHangulKey(key, accepted: accepted ?? acceptHangulKey(key))
        case .english: handleEnglishKey(key)
        case .symbols, .symbolsAlternate, .numberPad, .keypadPad:
            commitComposition()
            output.insertText(key)
            appendToTail(key)
        }
    }

    /// 한글 자판 키 하나를 소스에 넘긴 결과 — 시프트로 승격한 키·입력 시각·이벤트. 메모리에만 있고 내보내지 않는다(보안 규칙)
    private struct AcceptedHangulKey {
        let effectiveKey: String
        let timestamp: TimeInterval
        let events: [JamoEvent]

        /// 무동작 — 소스 계약상 `.ignored`는 다른 이벤트와 함께 오지 않는다
        var isIgnored: Bool { !events.isEmpty && events.allSatisfy { $0 == .ignored } }
    }

    /// 키를 소스에 넘긴다 — 넘기기 **직전마다** 지금 조합 문맥을 알려 준다(`JamoSource.onContext` — 나랏글만 쓴다, 다른 자판은 무시).
    /// 시프트는 여기서 소비하지 않는다(무동작 키가 시프트를 끄지 않게 — 소비는 `handleHangulKey`).
    private func acceptHangulKey(_ key: String) -> AcceptedHangulKey {
        // 시프트 once면 대문자 키로 승격 (두벌식 쌍자음/복모음 키. 한글 자모 키는 불변).
        // 다문자 키(문장부호 키 길게 누르기 ".com")는 그대로 — 자모가 아니라 아래에서 바로 들어간다
        let effectiveKey = (shift != .off && key.count == 1) ? key.uppercased() : key
        let timestamp = clock()
        hangulSource.onContext(JamoContext.of(automaton.composingText))
        return AcceptedHangulKey(effectiveKey: effectiveKey, timestamp: timestamp,
                                 events: hangulSource.accept(key: effectiveKey, at: timestamp))
    }

    private func handleHangulKey(_ key: String, accepted: AcceptedHangulKey) {
        if shift == .once { shift = .off }

        let events = accepted.events
        guard !events.isEmpty else {
            // 자모가 아닌 키 — 조합을 끝내고 그대로 넣는다
            commitComposition()
            output.insertText(key)
            appendToTail(key)
            return
        }
        if hangulSource.prefersKeystrokeReplayBackspace, !keystrokeLogOverflowed {
            if keystrokeLog.count >= keystrokeLogLimit {
                keystrokeLog.removeAll()
                keystrokeLogOverflowed = true
            } else {
                keystrokeLog.append((accepted.effectiveKey, accepted.timestamp))
            }
        }
        if hangulSource.coalescesKeyOutput {
            applyCoalesced(events)
            return
        }
        for event in events {
            switch event {
            case .emit(let jamo):
                apply(automaton.input(jamo))
            case .replaceLast(let jamo):
                apply(automaton.replaceLast(jamo))
            case .revertLastJamo:
                // 조합 중 글자의 마지막 자모를 오토마타의 기존 ⌫ 단계로 되돌린다(앉 → 안). 조합이 없으면 문서를 지우지 않는다
                if automaton.isComposing { apply(automaton.backspace()) }
            case .pendingChanged, .holdChanged:
                // 자모는 그대로, 표시(pending·보류 글자)만 갱신한다
                apply(AutomatonOutput(committed: "", composing: automaton.composingText))
            case .ignored:
                break
            }
        }
    }

    /// 한 키의 이벤트를 **모두 오토마타에 먹인 뒤** 「확정분 합계 + 마지막 조합」을 `apply` 한 번으로 낸다 — 지우기 묶음 ≤ 1 · 넣기 ≤ 1
    /// (`JamoSource.coalescesKeyOutput`인 자판만 온다 — 나랏글). 오토마타 연산 순서는 이벤트별 반영과 같아 최종 문서·꼬리·조합 상태가 같고,
    /// 줄어드는 것은 호스트가 보는 중간 상태다(보류 해제 `안ㅅ + ㅏ`: `⌫2 안ㅅ ⌫1 사` → `⌫2 안사`).
    /// 되돌리기는 조합 중에만 부르므로 문서 글자를 지우는 출력(`deletesBackward`)은 나오지 않는다.
    private func applyCoalesced(_ events: [JamoEvent]) {
        var committed = ""
        for event in events {
            let step: AutomatonOutput?
            switch event {
            case .emit(let jamo): step = automaton.input(jamo)
            case .replaceLast(let jamo): step = automaton.replaceLast(jamo)
            case .revertLastJamo: step = automaton.isComposing ? automaton.backspace() : nil
            case .pendingChanged, .holdChanged, .ignored: step = nil
            }
            guard let step else { continue }
            assert(!step.deletesBackward, "묶음 반영 계약 위반: 조합 중 단계가 문서 삭제를 냈다")
            committed += step.committed
        }
        apply(AutomatonOutput(committed: committed, composing: automaton.composingText))
    }

    private func handleEnglishKey(_ key: String) {
        // 시프트는 글자 하나짜리 키에만 적용한다 — ".com" 같은 다문자 키(문장부호 키 길게 누르기)는
        // 캡스락 중에도 그대로 들어간다. once는 그래도 소비된다 (단문자 문장부호와 같은 규칙)
        let capitalizable = key.count == 1
        let text: String
        switch shift {
        case .off: text = key
        case .once:
            text = capitalizable ? key.uppercased() : key
            shift = .off
            isAutoShifted = false
        case .capsLock:
            text = capitalizable ? key.uppercased() : key
        }
        output.insertText(text)
        appendToTail(text)
    }

    // MARK: - 기능 키

    /// - Parameters:
    ///   - returnSnapshot: 바로 앞 키가 ⏎였으면 그 직전 줄 끝(B2-A) — 빈 꼬리를 지울 때만 쓴다
    ///   - newlineEvidence: 바로 앞 ⏎가 줄바꿈을 넣었음이 보였으면 그 직전 문맥(B2-C)
    /// ⌫ 하나 — 바로 그 공백을 지우면 공백이 쓴 학습 깃발을 되살린다(`SpaceLearningMemo`). 기억은 ⌫ 한 번에 쓰고 버린다
    private func handleBackspace(returnSnapshot: String?, newlineEvidence: String?) {
        let spaceMemo = spaceLearningMemo
        spaceLearningMemo = nil
        let tailBefore = committedTail
        let revisionBefore = documentRevision
        performBackspace(returnSnapshot: returnSnapshot, newlineEvidence: newlineEvidence)
        if let spaceMemo, revisionBefore == spaceMemo.revisionAfterSpace, tailBefore == spaceMemo.tailAfterSpace,
           tailBefore.hasSuffix(" "), committedTail == String(tailBefore.dropLast()) {
            blocksLearningUntilSeparator = spaceMemo.blocksLearning
            blocksLatinLearningUntilSeparator = spaceMemo.blocksLatinLearning
            suppressesNextWordCommit = true   // 이 단어의 확정은 공백에서 이미 처리했다 — 글자를 이어 치면 풀린다
        }
    }

    private func performBackspace(returnSnapshot: String?, newlineEvidence: String?) {
        suppressesNextWordCommit = false
        guard mode == .hangul else {
            // 기호/영어 모드도 꼬리를 함께 걷는다 — 단축어의 숫자·콜론이 이 모드에서
            // 지워지므로, 빠뜨리면 문서에 없는 텍스트로 칩이 뜨고 탭 시 문서를 파괴한다
            deleteCommittedCharacter(returnSnapshot: returnSnapshot, newlineEvidence: newlineEvidence)
            return
        }
        if hangulSource.prefersKeystrokeReplayBackspace, !keystrokeLog.isEmpty {
            replayAfterRemovingLastKeystroke()
            return
        }
        if !hangulSource.pendingText.isEmpty {
            // pending 점만 되돌린다 (천지인: 자모 단위 폴백 경로 — 로그 상한 초과 시. 조합은 남긴다)
            let endsComposition = hangulSource.pendingBackspaceEndsComposition
            hangulSource.reset()
            apply(AutomatonOutput(committed: "", composing: automaton.composingText))
            // 나랏글 보류 자모의 ⌫ — 앞 글자 조합까지 끝낸다(안ㅅ ⌫ → 안, 다음 ㅅ+획은 병합하지 않는다 — 삼성 실측)
            if endsComposition { commitComposition() }
        } else if automaton.isComposing {
            apply(automaton.backspace())
            // 연타 상태를 끊는다 — 지워진 자모에 이어 승격되면 안 된다 (단모음)
            hangulSource.reset()
        } else {
            deleteCommittedCharacter(returnSnapshot: returnSnapshot, newlineEvidence: newlineEvidence)
        }
    }

    /// ⌫로 확정된 글자 하나를 지우고 꼬리도 함께 걷는다.
    ///
    /// ★ **꼬리가 이미 비어 있으면** 지운 것은 추적하지 않은 앞 글자(줄바꿈·앞 줄·48자 밖)다 — 이제 커서 앞 글자를 모르므로
    /// 잘림으로 적는다(채움글 단어 경계는 꼬리 맨 앞을 경계로 보지 않는다). 「서울」⏎⌫ 뒤 「주소」가 문서로는 「서울주소」인데
    /// 줄 처음으로 오판해 칩이 뜨던 경로다(검증 ⓜ1, 사장님 결정 2026-10-08). 다음 sync(textDidChange·등장)가 문서 문맥으로
    /// 바로잡는다 — 메아리를 보내는 호스트에선 바로 풀린다. 빈 입력란의 ⌫(지울 게 없음)도 여기서는 구별할 수 없어 같은 길이다.
    /// 꼬리를 다 지운 뒤에도 잘림이 남는 것(검증 ⓛ2)과 같은 쪽 — 모를 때는 칩을 띄우지 않는다.
    ///
    /// **B2-A(1.3.1)** — ⏎ 바로 다음 ⌫면(`returnSnapshot`) 지운 것을 우리가 넣은 줄바꿈으로 보고 ⏎ 직전 줄 끝을
    /// **자동 대문자 판정에만** 되살린다(`capitalizationPrefix`). 꼬리·잘림은 위 규칙 그대로다 — 칩은 1.3.0 동작(C7).
    /// 그 밖의 빈 꼬리 ⌫는 앞을 모른다 — 되살려 둔 앞부분도 버린다(자동 대문자 「모름」 = 지금 동작, 빈 꼬리 → 대문자).
    ///
    /// **B2-C(1.3.1, 조건부 채택 — 검증 `verify-v131-device-session-1.md` 2-3)** — ⏎ 직후 G1 = G0+줄바꿈이었고(`newlineEvidence`),
    /// **⌫ 직전 재읽기** G1′도 G0+줄바꿈이며(연락처형 가짜 줄바꿈은 여기서 사라진다), ⌫ 직후 G2 = G0이면(⌫ 반영이 늦은 낡은 값은 여기서 걸린다)
    /// 지운 것이 우리 줄바꿈임이 문서로 확인된 것이다 — 꼬리를 **문서 문맥 G2로** 다시 세운다(문서 근거 sync와 같은 취급, C7 대상 아님).
    /// 하나라도 nil이면 복원하지 않는다 — nil은 빈 문서의 증거가 아니다. 복원하지 않으면 위 1.3.0 규칙(잘림) 그대로다.
    private func deleteCommittedCharacter(returnSnapshot: String?, newlineEvidence: String?) {
        let beforeDelete = (newlineEvidence != nil && committedTail.isEmpty) ? output.documentContextBeforeInput : nil
        output.deleteBackward(1)
        if committedTail.isEmpty {
            if let contextBeforeReturn = newlineEvidence, beforeDelete == contextBeforeReturn + "\n",
               let afterDelete = output.documentContextBeforeInput, afterDelete == contextBeforeReturn {
                (committedTail, committedTailIsTruncated) = Self.tailLine(of: afterDelete, limit: committedTailLimit)
                // 문서에서 다시 세운 꼬리 끝 단어는 sync와 같이 다음 구분자까지 학습하지 않는다
                blocksLearningUntilSeparator = !Self.trailingHangulRun(of: committedTail).isEmpty
                blocksLatinLearningUntilSeparator = Self.endsWithLatinRun(committedTail)
                capitalizationPrefix = nil   // 꼬리가 줄 앞부분을 다 담았다 — B2-A 앞부분은 쓸 일이 없다
                return
            }
            committedTailIsTruncated = true
            capitalizationPrefix = returnSnapshot
        } else {
            committedTail.removeLast()
        }
    }

    // MARK: - ⌫ 길게 누르기 단어 단계 (PDR `docs/v1.3.2/design-reviews/backspace-word-acceleration.md`)

    /// 폴백·조합 박자에서 현행 ⌫를 되풀이하는 횟수 — ⌊350ms / 80ms⌋, 글자 단계와 같은 속도(D4·CW-03)
    static let backspacesPerRepeatFallback = 4

    /// 살아 있는 누름의 세션(문맥 사본)이 있나 — 누름이 끝나면 버렸는지 시험이 본다(검증 F2). 내용은 내지 않는다
    var hasBackspaceSession: Bool { backspaceSession != nil }

    /// 조합·천지인 pending·키 로그가 남았나 — 이 동안 단어 박자는 현행 ⌫ 의미를 먼저 쓴다(3-2)
    var hasBackspaceReplayState: Bool {
        isComposing || !keystrokeLog.isEmpty
    }

    /// ⌫ 터치다운 — 누름 세대와 그때의 문서 식별자를 둔다. 식별자는 VC가 읽어 넘긴다(내용은 담지 않는다)
    public func beginBackspaceHold(_ hold: UInt64, documentIdentifier: UUID?) {
        backspaceHolds.begin(hold)
        backspaceSession = BackspaceHoldSession(documentIdentifier: documentIdentifier)
    }

    /// 누름 끝 — **지금 살아 있는 누름과 같을 때만** 끝낸다(옛 터치의 늦은 끝냄이 새 누름을 끝내지 않는다)
    public func endBackspaceHold(_ hold: UInt64) {
        backspaceHolds.end(hold)
        if backspaceHolds.live == nil { backspaceSession = nil }
    }

    /// 키보드 퇴장 — 살아 있는 누름을 전부 끝낸다
    public func endAllBackspaceHolds() {
        backspaceHolds.endAll()
        backspaceSession = nil
    }

    /// 반복 박자를 받아도 되나 — 글자 박자도 이것을 본다(손 뗀 뒤 큐에 남은 박자 0, 폐기 조건 1)
    public func acceptsBackspaceTick(_ hold: UInt64) -> Bool {
        backspaceHolds.accepts(hold)
    }

    /// 반복 박자 하나(PDR 3-1). 터치다운 ⌫는 여기로 오지 않는다 — 짧은 탭이 먹히지 않게 세대를 보지 않는다
    public func handleBackspaceRepeat(_ hold: UInt64, phase: BackspaceRepeatPhase, documentIdentifier: UUID?) -> BackspaceRepeatOutcome {
        guard backspaceHolds.accepts(hold), var session = backspaceSession else { return .ignored }   // G0
        defer { if backspaceHolds.accepts(hold) { backspaceSession = session } }
        switch phase {
        case .character:
            handle(.backspace)
            return .backspaces(count: 1)
        case .anchor:
            return anchorBackspaceRepeat(&session, documentIdentifier: documentIdentifier)
        case .word:
            return wordBackspaceRepeat(&session, documentIdentifier: documentIdentifier)
        }
    }

    /// 2.30초 닻 — **읽기 전용**. 지우지 않고 사슬만 둔다(A1~A3)
    private func anchorBackspaceRepeat(_ session: inout BackspaceHoldSession, documentIdentifier: UUID?) -> BackspaceRepeatOutcome {
        if documentIdentifier != session.documentIdentifier { session.wordPhaseOff = true }
        guard !session.wordPhaseOff, !output.hasSelectedText, !hasBackspaceReplayState,
              let context = output.documentContextBeforeInput, !context.isEmpty else {
            session.freshness.clearChain()
            return .ignored
        }
        session.freshness.anchor(context)
        return .anchored
    }

    /// 단어 박자(G1~G10)
    private func wordBackspaceRepeat(_ session: inout BackspaceHoldSession, documentIdentifier: UUID?) -> BackspaceRepeatOutcome {
        if documentIdentifier != session.documentIdentifier { session.wordPhaseOff = true }   // G1 — 단어 단계만 끈다(CW-05)
        if session.wordPhaseOff {                                                            // G3
            return .backspaces(count: repeatBackspace(Self.backspacesPerRepeatFallback))
        }
        if output.hasSelectedText {                                                          // G4
            session.freshness.clearChain()
            handle(.backspace)
            return .backspaces(count: 1)
        }
        if hasBackspaceReplayState {                                                         // G5 — 오토마타 계약 불변, 최대 4회
            session.freshness.clearChain()
            var count = 0
            while count < Self.backspacesPerRepeatFallback, hasBackspaceReplayState {
                handle(.backspace)
                count += 1
            }
            return .backspaces(count: count)
        }
        guard let context = output.documentContextBeforeInput, !context.isEmpty else {     // G6
            session.freshness.clearChain()
            return .backspaces(count: repeatBackspace(Self.backspacesPerRepeatFallback))
        }
        guard session.freshness.hasChain else {                                              // G7 — 지우는 사슬로 다시 잡기
            return .backspaces(count: rechainBackspace(&session, context: context))
        }
        guard session.freshness.isFresh(context) else {                                      // G8 — 불일치는 누름 단위 누적
            // 단어 단계 바로 뒤 박자가 어긋나면 그 단계가 틀렸을 수 있다 — 한 번에 끈다(검증 반영 A)
            let afterWordStep = session.freshness.chainFromWordStep
            if session.freshness.noteMismatch() || afterWordStep {
                session.wordPhaseOff = true
                session.freshness.clearChain()
                return .backspaces(count: repeatBackspace(Self.backspacesPerRepeatFallback))
            }
            // 다시 잡기는 지우지 않는 닻(k = 0) — 지우는 사슬이 글자 진행과 우연히 맞아 낡은 문맥을 통과시키지 않게(검증 반영 D)
            session.freshness.anchor(context)
            return .anchored
        }
        switch BackspaceWordPlan.plan(context: context) {
        case .fallback:                                                                      // G9
            return .backspaces(count: rechainBackspace(&session, context: context))
        case .delete(let count):                                                             // G10
            deleteWords(count, readContext: context)
            session.freshness.record(context: context, deleted: count, wordStep: true)
            return .deletedWords(count: count)
        }
    }

    /// 현행 ⌫를 `count`회 — 조합·선택·확정 글자를 지금 규칙 그대로 지운다
    private func repeatBackspace(_ count: Int) -> Int {
        for _ in 0..<count { handle(.backspace) }
        return count
    }

    /// 아는 문맥에서 확정 글자를 폴백 개수만큼 지우고 그 사슬을 둔다 — 사슬이 없을 때(G7)·긴 단위(G9).
    /// 불일치 뒤에는 이것이 아니라 지우지 않는 닻을 쓴다(G8, 검증 반영 D)
    private func rechainBackspace(_ session: inout BackspaceHoldSession, context: String) -> Int {
        let count = repeatBackspace(min(Self.backspacesPerRepeatFallback, context.count))
        session.freshness.record(context: context, deleted: count)
        return count
    }

    /// 단어 단계 삭제 — 프록시 n회, 꼬리는 **방금 읽은 문서**로 다시 세운다(문서 근거라 C7 대상이 아니다).
    /// B2 스냅샷은 읽지 않고 `handle` 첫머리처럼 버린다
    private func deleteWords(_ count: Int, readContext context: String) {
        lastSpaceTimestamp = nil
        multiTapState = nil
        returnSnapshot = nil
        newlineEvidence = nil
        capitalizationPrefix = nil
        suppressesNextWordCommit = false
        output.deleteBackward(count)
        (committedTail, committedTailIsTruncated) = Self.tailLine(of: String(context.dropLast(count)), limit: committedTailLimit)
        // 문서에서 다시 세운 꼬리 끝 단어는 sync와 같이 다음 구분자까지 학습하지 않는다
        blocksLearningUntilSeparator = !Self.trailingHangulRun(of: committedTail).isEmpty
        blocksLatinLearningUntilSeparator = Self.endsWithLatinRun(committedTail)
        updateAutoCapitalization()
    }

    /// 마지막 키 입력 취소 — run 전체를 걷어내고 로그를 재생해 다시 넣는다.
    private func replayAfterRemovingLastKeystroke() {
        keystrokeLog.removeLast()
        let deleteCount = composingCount + runCommittedCount

        automaton.reset()
        hangulSource.reset()
        var committed = ""
        for entry in keystrokeLog {
            // 키를 넘기기 직전마다 문맥을 알려 준다 — 글자 키 경로와 같은 대칭(기본 구현은 무시해 천지인 결과는 같다)
            hangulSource.onContext(JamoContext.of(automaton.composingText))
            for event in hangulSource.accept(key: entry.key, at: entry.time) {
                switch event {
                case .emit(let jamo):
                    committed += automaton.input(jamo).committed
                case .replaceLast(let jamo):
                    committed += automaton.replaceLast(jamo).committed
                case .revertLastJamo:
                    if automaton.isComposing { committed += automaton.backspace().committed }
                case .pendingChanged, .holdChanged, .ignored:
                    break
                }
            }
        }

        if deleteCount > 0 {
            output.deleteBackward(deleteCount)
        }
        let composing = automaton.composingText + hangulSource.pendingText
        let text = committed + composing
        if !text.isEmpty {
            output.insertText(text)
        }
        composingCount = composing.count
        // 꼬리에서 run 확정분을 걷어내고 재생 결과로 다시 채운다 (문서 조작과 동일한 교체)
        committedTail.removeLast(min(runCommittedCount, committedTail.count))
        appendToTail(committed)
        runCommittedCount = committed.count
    }

    /// 연타 키 — 첫 탭은 첫 글자를 넣고, 제한 시간 안에 **같은 키**를 다시 누르면 방금 넣은 글자를 다음 글자로
    /// 바꾼다(`. → , → - → / → .`). 교체는 더블스페이스 마침표와 같은 모양 — ⌫ 1 + 삽입, 꼬리도 마지막 글자를
    /// 같이 바꿔 **문서와 어긋나지 않는다**. 꼬리가 그 글자로 끝나지 않으면(어긋났으면) 교체하지 않고 새로 넣는다.
    private func handleMultiTap(_ characters: [String]) {
        guard let first = characters.first else { return }
        suppressesNextWordCommit = false
        let now = clock()
        if let state = multiTapState, state.characters == characters, now - state.time <= multiTapTimeout,
           committedTail.hasSuffix(state.characters[state.index]) {
            let current = state.characters[state.index]
            let nextIndex = (state.index + 1) % characters.count
            let next = characters[nextIndex]
            output.deleteBackward(current.count)
            output.insertText(next)
            committedTail.removeLast(min(current.count, committedTail.count))
            appendToTail(next)
            multiTapState = (characters, nextIndex, now)
            return
        }
        commitComposition()   // 연타 상태도 여기서 비워진다 — 새 상태는 아래에서 선다
        output.insertText(first)
        appendToTail(first)
        multiTapState = (characters, 0, now)
    }

    private func handleSpace() {
        // 천지인: 조합 중 스페이스는 이동(확정만, 공백 없음) — Apple 10키. 배열에서 →(이동) 키를 뺀 대신이다
        // (2026-09-07). 이동 뒤의 공백은 첫 공백이라 더블스페이스 마침표 연쇄에 넣지 않는다.
        if mode == .hangul, hangulSource.spaceAdvancesWhileComposing, isComposing {
            commitComposition()
            lastSpaceTimestamp = nil
            return
        }
        let now = clock()
        // 더블스페이스 → ". ". 직전 공백의 앞이 문장 문자일 때만 — 연속 공백으로
        // 정렬하려는 의도를 마침표로 오변환하지 않는다 (PDR release-readiness 결정 4).
        if doubleSpacePeriod,
           let last = lastSpaceTimestamp, now - last <= doubleSpaceTimeout,
           committedTail.hasSuffix(" "),
           let beforeSpace = committedTail.dropLast().last,
           Self.isSentenceCharacter(beforeSpace) {
            output.deleteBackward(1)
            output.insertText(". ")
            committedTail.removeLast()
            appendToTail(". ")
            lastSpaceTimestamp = nil
            return
        }

        commitComposition()
        let memo = (blocksLearningUntilSeparator, blocksLatinLearningUntilSeparator)
        notifyWordCommitted()
        output.insertText(" ")
        appendToTail(" ")  // 단축어에 공백이 들어간다 ("창세기 1장 1절")
        lastSpaceTimestamp = now
        spaceLearningMemo = SpaceLearningMemo(blocksLearning: memo.0, blocksLatinLearning: memo.1,
                                              tailAfterSpace: committedTail, revisionAfterSpace: documentRevision)
    }

    /// 더블스페이스 마침표가 어울리는 직전 문자 — 한글 음절·영숫자·닫는 문장부호.
    private static func isSentenceCharacter(_ character: Character) -> Bool {
        if let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
           (0xAC00...0xD7A3).contains(scalar.value) {
            return true
        }
        if character.isLetter || character.isNumber { return true }
        return ")\"'”’」』〉]".contains(character)
    }

    private func handleShift() {
        switch shift {
        case .off: shift = .once
        case .once:
            // 영어만 캡스락. 한글에서 시프트 연타는 해제로 동작한다.
            // 자동 대문자가 켠 once는 탭 한 번에 꺼진다 — 캡스락이 아니다 (Apple 동일)
            shift = (mode == .english && !isAutoShifted) ? .capsLock : .off
        case .capsLock: shift = .off
        }
        isAutoShifted = false
    }

    // MARK: - 조합 반영

    /// 오토마타 출력 → 문서 반영. **조합 교체의 유일한 구현 지점.**
    /// 조합 영역 = 오토마타 조합 글자 + 자판의 pending 문자 (천지인 ㆍ).
    private func apply(_ result: AutomatonOutput) {
        if composingCount > 0 {
            output.deleteBackward(composingCount)
        }
        if result.deletesBackward {
            output.deleteBackward(1)
            // 확정됐던 글자가 문서에서 지워졌다 (도깨비불 역행) — 꼬리도 함께 걷는다
            if !committedTail.isEmpty { committedTail.removeLast() }
        }
        let composing = result.composing + hangulSource.pendingText
        let text = result.committed + composing
        if !text.isEmpty {
            output.insertText(text)
        }
        composingCount = composing.count
        runCommittedCount += result.committed.count
        appendToTail(result.committed)
    }

    /// 진행 중인 조합을 확정한다 (문서 텍스트는 그대로, 꼬리는 유지).
    /// 툴바 도구(이모지 패널 등)를 열 때 조립 지점이 호출한다 — 천지인 규칙
    /// "툴바 도구 사용 시 반드시 리셋"의 공개 진입점 (리뷰 반영).
    public func commitComposition() {
        // 툴바 도구·후보·붙여넣기가 여기를 지난다 — 그 사이에 문서가 바뀌므로 연타도 끊는다
        multiTapState = nil
        // 조합 글자(pending 포함)는 이미 문서에 들어가 있다 — 상태만 확정으로 바꾼다.
        // pending 점은 그대로 리터럴로 남는다 (PDR 결정).
        appendToTail(automaton.composingText + hangulSource.pendingText)
        keystrokeLog.removeAll()
        runCommittedCount = 0
        keystrokeLogOverflowed = false
        composingCount = 0
        if automaton.isComposing {
            _ = automaton.commit()
        }
        hangulSource.reset()
    }

    // MARK: - 채움글

    /// 채움글 삽입 — 단축어를 지우고 전문을 넣는다. `deleteBackward` + `insertText`만 쓰므로
    /// Full Access가 필요 없다. 매칭에 쓴 꼬리(`textTail`)와 문서 상태가 같아야 한다 —
    /// 키 입력 직후 조립 지점이 매칭·표시하므로 탭 시점에도 그대로다.
    ///
    /// **정합 검사(QA BLOCK-2).** 꼬리가 지금도 이 단축어로 끝날 때만 삽입한다. 검사가 없으면
    /// 같은 칩이 두 번 들어올 때(퇴장 애니메이션 0.28초 중 더블탭) 2회차가 방금 삽입한 본문 끝을
    /// `triggerLength`만큼 잘라냈다 — 절 범위(`창세기 1:1~13`)면 본문 1,444B가 다시 들어가고
    /// 앞의 10자가 사라진다. 어긋나면 **아무 것도 하지 않는다** (문서를 건드리는 쪽이 늘 더 나쁘다).
    ///
    /// **K1·K4(2026-10-08).** 꼬리 정합만으로는 본문이 자기 단축어로 끝날 때 2회차가 다시 통과한다 — 직전 채움글 삽입 뒤 문서가
    /// 그대로면 거절한다(`holdsSnippetsAfterInsertion`). 선택 영역이 있어도 거절한다(첫 `deleteBackward`가 선택 영역을 지운다).
    /// 거절은 조합 확정 **전**이다 — 문서도 조합 상태도 그대로 둔다.
    /// - Returns: 실제로 삽입했으면 true.
    @discardableResult
    public func insertSnippet(_ suggestion: SnippetSuggestion) -> Bool {
        guard !suggestion.trigger.isEmpty, textTail.hasSuffix(suggestion.trigger),
              ReplacementGate.allowsSnippetInsertion(isHeldAfterInsertion: holdsSnippetsAfterInsertion,
                                                     hasSelectedText: output.hasSelectedText)
        else { return false }
        lastSpaceTimestamp = nil
        commitComposition()  // 조합 확정 + 소스 리셋 (기존 규칙) — 문서 텍스트는 안 변한다
        output.deleteBackward(suggestion.triggerLength)
        // 머리말 + 본문. 머리말은 **사용자가 친 단축어 원문 그대로**다 — `창세기 1장 1절`을
        // 쳤으면 `[창세기 1장 1절] `이고 정규 표기로 바꾸지 않는다(2026-09-14,
        // PDR snippet-prefix-verbatim). 띄어 친 「삿 11 4」만 `[삿 11:4] `다(v1.6.0). 칩 제목만 정규 표기를 쓴다.
        let inserted = suggestion.insertedText
        output.insertText(inserted)

        committedTail.removeLast(min(suggestion.triggerLength, committedTail.count))
        settleAfterSnippetInsertion(inserted)
        return true
    }

    /// 훑어보기에서 고른 채움글(v1.6.0, PDR `snippet-search-tool.md` 5-2절) — **지우는 글 없이** 커서 자리에 넣는다.
    ///
    /// `insertSnippet`의 두 거절을 일부러 걸지 않는다: 방금 채움글을 넣은 뒤에도 이어 넣을 수 있고(지우는 글이 없어 본문을 깎지 못한다),
    /// 선택 영역이 있으면 호스트가 그 글을 바꾼다(붙여넣기와 같다 — 지우기 횟수가 어긋날 일이 없다). 같은 줄을 빨리 두 번
    /// 누르는 것은 판이 막는다(`SnippetSearchGate.rowTap` — 첫 누름이 판을 닫는다). 넣은 뒤 처리는 `insertSnippet`과 같은 함수다.
    /// - Returns: 본문이 비어 있지 않아 넣었으면 true.
    @discardableResult
    public func insertBrowsedSnippet(_ body: String) -> Bool {
        guard !body.isEmpty else { return false }
        lastSpaceTimestamp = nil
        commitComposition()
        output.insertText(body)
        settleAfterSnippetInsertion(body)
        return true
    }

    /// 채움글 본문을 넣은 **뒤** — 꼬리를 다시 세우고, 학습을 막고, 보류를 적는다. 두 넣기(`insertSnippet`·`insertBrowsedSnippet`)가 함께 쓴다.
    /// 지운 단축어는 부르는 쪽이 꼬리에서 이미 뺐다
    private func settleAfterSnippetInsertion(_ inserted: String) {
        // 본문 마지막 줄만 꼬리에 남긴다 — 단축어는 줄을 넘지 않는다는 규칙과 일치.
        // 본문에 줄바꿈이 있으면 문서의 마지막 줄은 본문 뒤쪽뿐이므로 **앞에 남아 있던 꼬리는
        // 버린다** — 남겨 두면 꼬리가 문서와 어긋나 다음 매칭이 엉뚱한 길이를 지운다
        // (절 범위·애국가처럼 여러 줄인 본문에서 드러난다, PDR bible-verse-range).
        if let newline = inserted.lastIndex(of: "\n") {
            committedTail.removeAll()
            committedTailIsTruncated = false   // 새 줄의 처음부터 — 본문 마지막 줄이 길면 아래 덧붙이기가 다시 잘림을 적는다
            capitalizationPrefix = nil         // B2-A — 새 줄이다
            appendToTail(String(inserted[inserted.index(after: newline)...]))
        } else {
            appendToTail(inserted)
        }
        // 본문 끝 한글 run은 사용자가 타이핑한 단어가 아니다 — 학습으로 보내지 않는다.
        // `suppressesNextWordCommit`은 다음 문자 입력에서 바로 풀리므로 한 글자만 이어 치면
        // "창조하시니라요"처럼 본문 조각이 학습 사전에 들어갔다 (QA N-2) — 붙여넣기와 같은
        // 규칙으로 **다음 구분자(공백·리턴)까지** 막는다 (`insertProvidedText`와 동일).
        suppressesNextWordCommit = true
        blocksLearningUntilSeparator = true
        blocksLatinLearningUntilSeparator = true
        // K1 — 이 삽입 뒤 문서가 바뀌기 전까지 다음 채움글을 보류한다(방금 넣은 글 끝에서 다시 맞은 구간)
        revisionAfterSnippetInsertion = documentRevision
        updateAutoCapitalization()
    }

    // MARK: - 추천단어

    /// 입력 중인 단어를 후보로 바꾼다 — 채움글과 같은 delete/insert 메커니즘.
    /// 후행 공백은 넣지 않는다 (교착어 — 조사·어미를 이어 치는 흐름, PDR word-suggestions).
    /// 선택 영역이 있으면 아무 것도 하지 않는다(K4 — 채움글과 같은 이유).
    ///
    /// **지금 낱말(`currentWord`)이 표시 당시의 낱말(`typedRun`)과 같을 때만** 바꾼다(v1.6.0, 사장님 결정 2026-12-18) — 칩과 글자 키를
    /// 함께 눌러 글자·스페이스·지우기가 먼저 들어가면 낱말이 바뀌어 거절한다(예전에는 꼬리 끝 한글 낱말이 있기만 하면 바꿔 친 글자가
    /// 추천단어에 묻혔다). 영어 `completeLatinWord`·이모지 `replaceCurrentWord`와 같은 정합 검사다. 거절은 **조합을 확정하기 전에**
    /// 하므로 문서도 조합 상태도 건드리지 않는다. 빈 낱말은 여기서 거르지 않고 옛 길(확정 뒤 빈 낱말 거절)을 그대로 탄다 — 칩은
    /// 낱말이 있을 때만 뜨므로 그 길은 시험 생성기만 밟고, 세 자판 고정 기대값(`ThreeLayoutControllerGoldenTests`)이 그 길을 고정한다
    /// - Returns: 실제로 바꿨으면 true.
    @discardableResult
    public func completeWord(_ word: String, expectingRun typedRun: String) -> Bool {
        guard currentWord == typedRun,
              ReplacementGate.allowsReplacement(hasSelectedText: output.hasSelectedText)
        else { return false }
        lastSpaceTimestamp = nil
        commitComposition()  // 조합 확정 + 소스 리셋 — 문서 텍스트는 안 변한다
        let current = Self.trailingHangulRun(of: committedTail)
        guard !current.isEmpty, !word.isEmpty else { return false }
        // 겹치는 앞부분은 실제 출력이 남긴다(v1.6.0 `ReplacementTrim`) — 여기 상태 계산은 통째로 바꾼 것과 같다
        output.replaceBackward(current, with: word)
        committedTail.removeLast(min(current.count, committedTail.count))
        appendToTail(word)
        onWordCommitted?(word)
        // 여기서 이미 알렸다 — 이어지는 공백/리턴이 같은 단어를 또 보내면 이중 카운트다
        suppressesNextWordCommit = true
        updateAutoCapitalization()
        return true
    }

    /// **영어 후보 탭(B5 C2·C5·C6)** — 지금 꼬리의 라틴 run이 **표시 당시의 run(`typedRun`)과 같을 때만** 그 run을 `word`로 바꾼다.
    /// 늦은·연속 탭·한글 전환·선택 영역이면 문서를 건드리지 않는다. 후행 공백은 넣지 않는다(N11).
    /// **학습 콜백을 부르지 않는다**(C2) — 한글 `onWordCommitted`도, v1.5.0 영어 `onLatinWordCommitted`도(후보는 사전 단어라 학습 대상이
    /// 아니다 — 바로 다음 구분자도 `suppressesNextWordCommit`로 넘긴다). 지울 길이는 추적 꼬리(`committedTail`) 기준이다 —
    /// B2-A 스냅샷(자동 대문자 전용)은 읽지 않는다(C7).
    @discardableResult
    public func completeLatinWord(_ word: String, expectingRun typedRun: String) -> Bool {
        guard !word.isEmpty, !typedRun.isEmpty, !isComposing, currentLatinWord == typedRun,
              committedTail.hasSuffix(typedRun),
              ReplacementGate.allowsReplacement(hasSelectedText: output.hasSelectedText)
        else { return false }
        lastSpaceTimestamp = nil
        commitComposition()   // 연타 상태를 끊는다 — 조합은 없다(위 가드)
        output.replaceBackward(typedRun, with: word)   // 겹치는 앞부분은 실제 출력이 남긴다(v1.6.0)
        committedTail.removeLast(typedRun.count)
        appendToTail(word)
        suppressesNextWordCommit = true
        updateAutoCapitalization()
        return true
    }

    /// 이모지 칩 탭 — 치던 단어를 지우고 `text`(`🚗 자동차` 또는 `🚗`)를 넣는다(PDR emoji-word-suggestion 1-2·1-3절).
    ///
    /// **정합 검사(채움글 칩과 같은 방어).** 꼬리 끝 한글 run이 **칩이 든 원본 단어와 같을 때만** 바꾼다 —
    /// 「큰자동차」에 「자동차」 칩이면 거절한다(세 글자만 지우면 「큰🚗 자동차」가 된다). **직전 문서 변경이 이모지 칩
    /// 삽입이면** 거절한다 — 혼합 칩 퇴장 중 더블탭(넣은 「자동차」가 다시 꼬리 끝 run이라 위 검사를 통과한다).
    /// 예전 「꼬리가 이미 `text`로 끝나면 거절」은 손으로 쳐 둔 「🚕 자동차」에 같은 🚕가 뽑힌 칩까지 죽였다
    /// (검증 ⑤-2b 참고 2) — 그때는 사용자가 누른 그대로 「🚕 🚕 자동차」가 맞다.
    /// 어긋나면 **아무 것도 하지 않는다.** 첫 층 방어는 조립 지점의 「지금 떠 있는 칩만」과 탭 뒤 숨김이다.
    ///
    /// **학습으로 보내지 않는다**(5-3절, 수용 기준 4) — `completeWord`와 달리 `onWordCommitted`를 부르지 않는다.
    /// 이모지가 섞인 삽입분은 사용자가 친 단어가 아니다. 다음 구분자가 넣은 「자동차」를 다시 보내지 않게
    /// `suppressesNextWordCommit`을 켜고, 이어 치면 풀려 「자동차는」처럼 사용자가 완성한 run은 학습된다.
    /// 선택 영역이 있으면 거절한다(K4 — `ReplacementGate.allowsReplacement`).
    /// - Returns: 실제로 바꿨으면 true.
    @discardableResult
    public func replaceCurrentWord(_ sourceWord: String, with text: String) -> Bool {
        guard !sourceWord.isEmpty, !text.isEmpty, currentWord == sourceWord,
              revisionAfterEmojiChip != documentRevision,
              ReplacementGate.allowsReplacement(hasSelectedText: output.hasSelectedText)
        else { return false }
        lastSpaceTimestamp = nil
        commitComposition()  // 조합 확정 + 소스 리셋 — 문서 텍스트는 안 변한다
        output.deleteBackward(sourceWord.count)
        output.insertText(text)
        committedTail.removeLast(min(sourceWord.count, committedTail.count))
        appendToTail(text)
        suppressesNextWordCommit = true
        revisionAfterEmojiChip = documentRevision
        updateAutoCapitalization()
        return true
    }

    // MARK: - 칩 확인 (v1.6.0, PDR `stale-field-guard.md` 4-2절)

    /// 지금 이 치환을 부르면 **문서에서 실제로 지울 글** — 커서로 확인할지 정하는 입력이다(`CursorCheckCoordinator.begin`).
    /// 거절될 치환이거나(위 네 함수와 같은 가드) 지울 글이 없으면 nil. 추천단어·영어 추천은 겹치는 앞부분을 뺀 뒤의 글이다
    /// (`ReplacementTrim` — 보통 빈 글이라 확인하지 않는다). 상태를 바꾸지 않는다. 글은 메모리에서 견주는 데만 쓴다(보안 규칙)
    public func plannedDeletion(for request: ReplacementRequest) -> String? {
        let deletion: String
        switch request {
        case .snippet(let suggestion):
            guard !suggestion.trigger.isEmpty, textTail.hasSuffix(suggestion.trigger),
                  ReplacementGate.allowsSnippetInsertion(isHeldAfterInsertion: holdsSnippetsAfterInsertion,
                                                         hasSelectedText: output.hasSelectedText)
            else { return nil }
            deletion = suggestion.trigger
        case .word(let word, let typedRun):
            guard currentWord == typedRun,
                  ReplacementGate.allowsReplacement(hasSelectedText: output.hasSelectedText)
            else { return nil }
            // `completeWord`가 조합을 확정한 뒤 볼 꼬리와 같다(`appendToTail`의 48자 상한까지)
            let current = Self.trailingHangulRun(of: tailAfterCommit.text)
            guard !current.isEmpty, !word.isEmpty else { return nil }
            deletion = ReplacementTrim.plan(deleting: current, inserting: word).deletedSuffix
        case .latinWord(let word, let typedRun):
            guard !word.isEmpty, !typedRun.isEmpty, !isComposing, currentLatinWord == typedRun,
                  committedTail.hasSuffix(typedRun),
                  ReplacementGate.allowsReplacement(hasSelectedText: output.hasSelectedText)
            else { return nil }
            deletion = ReplacementTrim.plan(deleting: typedRun, inserting: word).deletedSuffix
        case .emoji(let sourceWord, let text):
            guard !sourceWord.isEmpty, !text.isEmpty, currentWord == sourceWord,
                  revisionAfterEmojiChip != documentRevision,
                  ReplacementGate.allowsReplacement(hasSelectedText: output.hasSelectedText)
            else { return nil }
            deletion = sourceWord
        }
        return deletion.isEmpty ? nil : deletion
    }

    /// 외부에서 온 텍스트(인증번호 붙여넣기 등)를 그대로 삽입한다.
    /// 조합은 확정되고, 삽입분은 학습 대상이 아니다.
    public func insertProvidedText(_ text: String) {
        guard !text.isEmpty else { return }
        lastSpaceTimestamp = nil
        commitComposition()
        output.insertText(text)
        appendToTail(text)
        suppressesNextWordCommit = true
        blocksLearningUntilSeparator = true
        blocksLatinLearningUntilSeparator = true
        updateAutoCapitalization()
    }

    // MARK: - 자동 대문자 (PDR auto-capitalization)

    /// 텍스트가 바뀐 뒤마다 호출된다. 영어 모드에서 꼬리가 문장/단어 시작이면 시프트를 자동으로
    /// 켜고(`isAutoShifted`), 자동으로 켠 시프트가 더는 맞지 않으면 끈다. 사용자가 켠 시프트와
    /// 캡스락은 건드리지 않는다. 한글 모드는 대상이 아니다 (한글 시프트 = 쌍자음).
    private func updateAutoCapitalization() {
        if shift != .once { isAutoShifted = false }
        guard !holdsAutoCapitalization, mode == .english, shift != .capsLock else { return }
        // B2-A — ⏎⌫로 되살린 줄 앞부분이 있으면 꼬리 앞에 이어 붙여 판정한다. 판정에 앞부분을 쓰는 곳은 여기 하나다(C7)
        let context = capitalizationPrefix.map { $0 + committedTail } ?? committedTail
        let wantsCapital = Self.wantsCapital(after: context, rule: autoCapitalization)
        if wantsCapital, shift == .off {
            shift = .once
            isAutoShifted = true
        } else if !wantsCapital, shift == .once, isAutoShifted {
            shift = .off
            isAutoShifted = false
        }
    }

    /// 꼬리(커서 앞 텍스트, 줄 단위) 기준 판정. 꼬리가 비면 문서·줄 시작이다.
    static func wantsCapital(after tail: String, rule: AutoCapitalization) -> Bool {
        switch rule {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            return tail.last?.isWhitespace ?? true
        case .sentences:
            guard let last = tail.last else { return true }
            // 마침표 바로 뒤(공백 없음)는 아니다 — "e.g" 같은 입력을 대문자로 만들지 않는다
            guard last.isWhitespace else { return false }
            var body = Substring(tail)
            while let character = body.last, character.isWhitespace { body.removeLast() }
            // 닫는 따옴표·괄호는 문장 부호 뒤에 올 수 있다 — 건너뛴다
            while let character = body.last, Self.closingPunctuation.contains(character) { body.removeLast() }
            guard let terminator = body.last else { return true }  // 공백만 있었다 — 문서 시작
            return Self.sentenceTerminators.contains(terminator)
        }
    }

    private static let sentenceTerminators: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]
    private static let closingPunctuation: Set<Character> = [")", "\"", "'", "”", "’", "」", "』", "〉", "]"]

    /// - Parameter learnsLatin: 영어 학습 계기인가 — 공백은 참, 리턴은 기본 리턴(`returnKeyIsDefault`)일 때만(v1.5.0).
    ///   한글 학습은 리턴 종류를 가리지 않는다(그대로)
    private func notifyWordCommitted(learnsLatin: Bool = true) {
        // 공백/리턴 = 경계 통과. 외부 텍스트에 이어 친 run은 여기서 한 번 걸러지고 끝난다
        let blocked = blocksLearningUntilSeparator
        let latinBlocked = blocksLatinLearningUntilSeparator
        blocksLearningUntilSeparator = false
        blocksLatinLearningUntilSeparator = false
        guard !suppressesNextWordCommit, !blocked else { return }
        let word = Self.trailingHangulRun(of: committedTail)
        if word.count >= 2 {
            onWordCommitted?(word)
            return
        }
        guard learnsLatin, !latinBlocked, let onLatinWordCommitted, word.isEmpty,
              let run = LatinWordRun.run(inTail: committedTail, isTruncated: committedTailIsTruncated)
        else { return }
        onLatinWordCommitted(run)
    }

    /// 꼬리가 영어 run으로 끝나는가 — 영어 학습 막음 깃발(문서에서 꼬리를 다시 세울 때)
    private static func endsWithLatinRun(_ tail: String) -> Bool {
        tail.last.map(LatinWordRun.isRunCharacter) ?? false
    }

    /// 꼬리 끝의 한글 단어 run. 음절 연속이며, **맨 끝의 단독 자음 1개는 포함한다** —
    /// "안녕ㅎ"(초성만 조합 중)에서도 후보가 이어져야 음절 시작마다 툴바가 깜빡이지 않는다.
    private static func trailingHangulRun(of text: String) -> String {
        var word = ""
        var isLastCharacter = true
        for character in text.reversed() {
            guard let scalar = character.unicodeScalars.first,
                  character.unicodeScalars.count == 1 else { break }
            let isSyllable = (0xAC00...0xD7A3).contains(scalar.value)
            let isConsonantJamo = (0x3131...0x314E).contains(scalar.value)
            if isSyllable || (isLastCharacter && isConsonantJamo) {
                word.insert(character, at: word.startIndex)
            } else {
                break
            }
            isLastCharacter = false
        }
        return word
    }

    private func appendToTail(_ text: String) {
        guard !text.isEmpty else { return }
        let next = Self.appending(text, to: committedTail, limit: committedTailLimit)
        committedTail = next.tail
        if next.droppedFront {
            committedTailIsTruncated = true   // 앞을 버렸다 — 이제 꼬리 맨 앞은 줄 중간이다
            capitalizationPrefix = nil        // B2-A — 버린 글자 때문에 되살린 앞부분과 이어지지 않는다
        }
    }

    /// 꼬리 뒤에 글을 붙이고 상한을 넘은 앞을 버린다 — `appendToTail`(실제 확정)과 `tailAfterCommit`(미리 보기)이
    /// **같은 이 함수**로 꼬리를 만든다. 둘을 따로 만들면 48자 경계에서 갈린다(채움글 찾기 개수 검증, 2026-12-21).
    static func appending(_ text: String, to tail: String, limit: Int) -> (tail: String, droppedFront: Bool) {
        let joined = tail + text
        guard joined.count > limit else { return (joined, false) }
        return (String(joined.suffix(limit)), true)
    }
}

/// 문서 쓰기를 그대로 넘기면서 실제로 글자를 넣거나 지운 횟수만 센다 — `InputController.documentRevision`.
/// 빈 삽입·0개 지우기는 넘기되 세지 않는다(문서가 안 바뀐다). 내용은 기억하지 않는다(보안 규칙).
@MainActor
private final class RevisionCountingOutput: TextOutput {
    private let base: TextOutput
    private(set) var revision = 0

    init(base: TextOutput) {
        self.base = base
    }

    func insertText(_ text: String) {
        if !text.isEmpty { revision += 1 }
        base.insertText(text)
    }

    func deleteBackward(_ count: Int) {
        if count > 0 { revision += 1 }
        base.deleteBackward(count)
    }

    /// 세는 법은 「지우기 한 번 + 넣기 한 번」 그대로다 — 실제 출력이 겹치는 앞부분을 남겨도 문서는 바뀌었고, 세는 값이 같아야
    /// 이모지 칩 숨김(D17)·채움글 보류(K1)가 전과 같다
    func replaceBackward(_ deleted: String, with inserted: String) {
        if !deleted.isEmpty { revision += 1 }
        if !inserted.isEmpty { revision += 1 }
        base.replaceBackward(deleted, with: inserted)
    }

    var hasSelectedText: Bool { base.hasSelectedText }
    var documentContextBeforeInput: String? { base.documentContextBeforeInput }
}
