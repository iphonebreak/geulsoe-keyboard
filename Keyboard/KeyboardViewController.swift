import UIKit
import SwiftUI
import AVFoundation
import HangulEngine
import KeyboardCore
import KeyboardUI
import TadakDomain
import TadakData

/// 키보드 익스텐션 진입점이자 **조립 지점** — TadakData 구현을 도메인 프로토콜에
/// 주입하는 유일한 곳이다. Core/UI는 TadakData를 모른다.
final class KeyboardViewController: UIInputViewController {

    private var hostingController: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?
    /// SwiftUI 호스트의 높이 제약 — 입력 뷰가 시스템 기본 높이로 잡히는 패스에서도
    /// 자판이 같은 크기·같은 자리에 그려지게 한다.
    private var hostHeightConstraint: NSLayoutConstraint?
    /// F1 — 이번 등장에서 첫 렌더 전에 레이아웃을 강제해야 하는가.
    private var needsFreshHostPresize = false
    /// 백로그 14 (가) 종료 흔적 — 판정·기록은 KeyboardCore `ExitTraceRecorder`, 여기는 생명주기 지점에서 부르기만 한다(N21)
    private let exitTrace = ExitTraceHooks.makeRecorder()
    private let exitTraceMemoryWatcher = ExitTraceMemoryPressureWatcher()

    private let settingsRepository: SettingsRepository = AppGroupSettingsRepository()
    private let themeRepository: ThemeRepository = BundledThemeRepository()
    /// 조회·검색이 **같은 인스턴스(같은 mmap)** 를 쓴다. 둘로 나누면 4.4MB 매핑과
    /// 바이트 빈도표가 두 벌 생긴다.
    private let bibleRepository = BundledBibleRepository()
    /// 성경 검색 캐스케이드 — **낱말 창만** 쓴다(계획서 3-1).
    /// 말끝 떼기는 2026-09-21 제거 — `docs/v1.1.0/design-reviews/bible-suffix-strip-removal.md`.
    ///
    /// ★ **`makeSearcher()`가 여기서 처음 불린다** — 그 순간 본문 4.4MB를 훑어 바이트 빈도표가
    /// 만들어진다. 이 `lazy`가 **꺼 둔 사용자에게 그 비용을 안 내게 하는 자리**다(반론자1 A-6).
    /// 아래 `bibleSearchScheduler`를 **게이트가 참일 때만** 건드려야 이 lazy가 의미를 갖는다.
    private lazy var bibleSearchCascade = BibleSearchCascade(searcher: bibleRepository.makeSearcher())

    /// 120ms 디바운스 — **키를 칠 때마다가 아니라 손이 멈출 때마다** 캐스케이드를 돈다
    /// (계획서 3-2가 「필수」로 정한 항목, 반론자2 F-1).
    ///
    /// 만료 시점에 `isStillValid`로 **꼬리와 게이트를 다시 본다** — 지연 동안 사용자가 더 쳤거나
    /// secure로 바뀌었거나 칩이 떴을 수 있다. 결과가 갱신되면 `updateSuggestionBar()`를 한 번
    /// 다시 돌려 **배지와 추천단어 개수를 함께** 낸다(둘이 같은 값을 쓰는 규율, 계획서 2-1).
    /// ★ **게이트가 참일 때만 만든다.** `lazy var`로 두면 꺼진 경로의 `cancel()` 한 번에
    /// 캐스케이드·스캐너·빈도표가 전부 만들어져 A-6이 되살아난다.
    private var bibleSearchScheduler: BibleSearchScheduler?

    /// 검색이 필요해진 순간 스케줄러를 만들어 들고 있는다 — **여기서 처음 빈도표가 생긴다.**
    private func bibleSearchSchedulerMakingIfNeeded() -> BibleSearchScheduler {
        if let bibleSearchScheduler { return bibleSearchScheduler }
        let scheduler = BibleSearchScheduler(
            cascade: bibleSearchCascade,
            isStillValid: { [weak self] tail in
                guard let self, let inputController else { return false }
                // 사용자가 계속 쳤으면 옛 꼬리다 — 버린다
                guard inputController.textTail == tail else { return false }
                return canSearchBibleNow(tail: tail)
            },
            onResultChanged: { [weak self] in self?.updateSuggestionBar() }
        )
        bibleSearchScheduler = scheduler
        return scheduler
    }

    /// 마지막 스캔 결과. 배지 건수·패널 내용·✕ 삭제 길이가 전부 여기서 나온다.
    /// **스케줄러가 들고 있는 그 값 하나**다 — 조립 지점은 읽기만 한다.
    private var bibleSearchResult: BibleSearchResult? { bibleSearchScheduler?.result }

    /// 구절 찾기 판의 낱말 수 세기(v1.6.0, PDR `bible-search-word-chips.md` 3절) — 판을 처음 열 때 만든다(꺼진 사용자에게 만들지 않는다).
    /// 낱말·수는 사용자 입력에서 나온다 — 화면에만 싣고 저장·로그·분석에 넣지 않는다
    private var bibleWordCounter: BibleSearchWordCounter?
    /// 채움글 찾기 판의 낱말 수 세기(v1.6.0, 2026-12-22) — 판을 연 뒤 주 스레드 밖에서. 판을 닫으면 취소
    private let snippetWordCounter = SnippetSearchWordCounter()
    private let bundledSnippetRepository: SnippetRepository = BundledSnippetRepository()
    private let greetingsSnippetRepository: SnippetRepository = BundledSnippetRepository(resourceName: "Greetings")
    private let userSnippetRepository: SnippetRepository = AppGroupSnippetRepository()
    /// 외부 채움글 snapshot 세대(읽기만) — 매처 재구성 키(9-5, AC-9)
    private let packGenerations = AppGroupPackGenerations()
    /// 지금 매처를 만든 키 — 같으면 다시 만들지 않는다(테마·슬라이더 같은 다른 설정 알림에서 0회, AC-9)
    private var snippetMatcherKey: SnippetRebuildKey?
    /// 외부 채움글 읽기 결과 — **프로세스 수명**이다(VC는 등장마다 새로 만들어진다). 세대·켜진 내장이 같으면 snapshot을 다시 읽지
    /// 않는다(최대 3MB 디코드를 등장마다 하지 않게). 매처는 성경 저장소가 VC마다라 VC마다 만든다
    private static var snippetSourcesCache: (key: SnippetSourcesKey, result: PackSnapshotLoader.Result)?

    private var settings: KeyboardSettings = .default
    private var inputController: InputController?
    private var viewState: KeyboardViewState?
    private var snippetMatcher: SnippetMatcher?
    /// 채움글 찾기(v1.6.0)의 재료 — 매처와 같은 자리에서 만들고 같은 자리에서 놓는다(`rebuildSnippetMatcher`). 채움글이 꺼져 있으면 nil
    private var snippetSearchCatalog: SnippetSearchCatalog?
    /// 채움글 찾기 도구 개수(2026-12-21 사장님 결정)를 세는 예약 — 구절 찾기 배지와 같은 120ms 디바운스, 찾기는 주 스레드 밖.
    /// 재료를 붙들고 만들므로 재료를 놓을 때(`rebuildSnippetMatcher`) 함께 놓는다. 도구가 도구 줄에 보일 때만 만든다
    private var snippetSearchCountScheduler: TailSearchScheduler<SnippetSearchTail, Int>?
    /// 날짜·시간 채움글의 달력 — 그레고리력·`autoupdatingCurrent`·월요일 시작(PDR `date-snippet-pack.md` 4-5·4-6·6-2절).
    /// 계산(파서)과 탭 시점 신선도 판정(`handleSnippetTap`)이 **같은 달력**을 쓴다.
    private let dateSnippetCalendar = DateSnippetParser.makeCalendar()
    /// 추천단어 엔진. 익스텐션 프로세스 수명 동안 유지한다 — 매 등장마다 다시 만들면
    /// Full Access 없는 기기의 세션 학습이 필드 전환마다 날아간다.
    private var suggestionEngine: SuggestionEngine?
    /// 영어 추천단어 엔진(B5 C1) — `englishEngine()`으로만 연다(필요할 때, mmap이라 가볍다). v1.5.0부터 영어 학습 저장소를 받는다
    private var englishSuggestionEngine: SuggestionEngine?
    /// 영어 후보 게이트가 보는 입력란 특성(B5 C13) — `applyFieldTraits`가 서명 가드 **앞**에서 매번 채운다(autocorrectionType은 서명에 없다)
    private var englishFieldTraits = EnglishFieldTraits.default
    /// ✕로 내린 영어 후보의 정규화 키(E10) — 모드 전환 때 비운다(C4)
    private var dismissedLatinKey: String?
    /// 엔진을 만들 때의 학습 초기화 토큰. 설정 앱이 토큰을 올리면 엔진을 재생성해
    /// 세션 메모리째 버린다 (저장소만 비우면 다음 학습이 옛 단어를 되살린다).
    private var appliedLearningResetToken: Int?
    /// 이모지 칩 후보 묶음 — 역색인(`emoji.tde` mmap)·손질 목록을 **프로세스에서 한 번** 만들고 재사용한다
    /// (VC는 등장마다 새로 만들어진다). `static let`은 처음 쓸 때 만들어지므로 이모지 칩이 꺼진 사용자는
    /// 리소스를 열지 않는다. 번들 읽기뿐이라 전체 접근과 무관하다(PDR emoji-word-suggestion 7절).
    private static let emojiCandidateResolver = EmojiCandidateResolver(
        index: BundledEmojiAnnotationIndex(), curation: BundledEmojiCurationRepository().curation())
    /// 이모지 칩 뽑기·탭 뒤 숨김(D9·Q10·D17) — 규칙은 `EmojiChipState`.
    ///
    /// ## ★ 인스턴스가 아니라 타입에 둔다 (D16, 2026-10-02 — `dismissedSnippetTail`과 같은 이유)
    ///
    /// 키보드 등장마다 이 VC가 새로 만들어진다. 인스턴스면 키보드를 내렸다 띄우는 순간 뽑은 값을 잊어 칩이 사라졌다
    /// (검증 ⑤-2b 주의 1 — PDR 8-2절 9번 「키보드 재표시에서도 바뀌지 않는다」와 부딪혔다). 등장 sync는 `peek`이라
    /// 같은 단어면 같은 값을 다시 보여 주고 새로 뽑지 않는다. 탭 뒤 숨김도 함께 이어진다. secure 입력란이면 비운다.
    /// **기억은 단어 하나·이모지 하나·숨김 여부뿐이고 메모리에만 있다** — 저장·로그 없음(사용자 입력 유래 값).
    private static var emojiChipState = EmojiChipState()
    /// 툴바 붙여넣기 칩 — 인증번호 또는 복사한 일반 텍스트 (사용자 결정 2026-09-15).
    private var pasteSuggestion: PasteSuggestion?
    /// 이번 등장에서 쓴 재시도 횟수 — 등장마다 0으로 되돌린다. `Self.pasteboardRetryDelays`가 상한.
    private var pasteboardRetryCount = 0
    /// 빈손으로 돌아온 **등장 1회 읽기**를 다시 시도하는 간격(초).
    ///
    /// **주기 폴링이 아니다**(`.claude/rules/security.md`). 폴링은 "바뀌었나" 보려고 계속 들여다보는
    /// 것이고, 이것은 **이미 허락된 그 한 번의 읽기가 실패해서 같은 읽기를 마저 끝내는 것**이다.
    /// 등장당 최대 4회, 약 1초 안에 끝나고 타이머도 반복도 없다. 성공하면 즉시 멈춘다.
    /// 화면에서 내려가면(`view.window == nil`) 남은 시도는 버린다.
    private static let pasteboardRetryDelays: [TimeInterval] = [0.12, 0.3, 0.6, 1.0]
    /// 이번 등장의 프로브가 **실제로 본** changeCount — 게이트 통과 여부와 무관하게 적힌다.
    /// `viewDidAppear`에서 값이 달라져 있으면 클립보드가 등장 도중 갱신된 것이라 한 번 더 읽는다.
    private var seenPasteboardChangeCount: Int?
    /// 프로브한 클립보드의 changeCount와 지문 — ✕·탭 시 **이 값**을 소비로 기록한다
    /// (탭 시점 값을 쓰면 프로브 후 새로 복사된 내용까지 소비돼 버린다 — 리뷰 반영).
    ///
    /// **불변식: 지금 살아 있는 칩(`pasteSuggestion`)이 있을 때만 값을 갖는다.** 칩을 지우는
    /// 곳은 전부 이 값도 함께 지운다(프로브 진입·`viewWillDisappear`·탭 처리). 칩은 없는데
    /// 이 값만 남아 있으면 늦게 도착한 탭이 **화면에 없던 클립보드를 소비**한다 — 2026-09-15
    /// "복사하고 돌아오면 칩이 안 뜬다"의 직접 원인이었다.
    private var probedPasteboardConsumption: PasteboardConsumption?
    /// ✕로 내리거나 탭해서 **소비한** 클립보드(changeCount + 지문) — 그 클립보드는 다시 제안하지 않는다.
    ///
    /// ## ★ 인스턴스가 아니라 타입에 둔다 (2026-09-15 사양 변경)
    ///
    /// 실기 계측상 **키보드 등장마다 이 VC가 새로 만들어지고 이전 것은 해제된다**
    /// (`docs/v1.0.0/release/flicker-evidence/device-frameprobe-2026-09-11.csv`). 인스턴스 변수였을 때는
    /// ✕ 억제가 그 등장 한 번만 살아서, 키보드를 내렸다 올리면 같은 칩이 그대로 되살아났다.
    /// 채움글 칩이 `dismissedSnippetTail`을 `static`으로 올려 피한 함정을 이쪽만 밟고 있었다.
    ///
    /// **이건 버그 수정이 아니라 사용자가 사양을 바꾼 것이다.** 옛 문서
    /// (`toolbar-tools.md` 2026-09-03, `paste-chip-plan.md:488` 수용 기준 3번)는 정반대로
    /// **"키보드를 내렸다 올리면 칩이 다시 뜬다"**를 약속했고, 2026-09-04 개정은 채움글 칩만
    /// 일부러 영구화하며 인증번호 칩은 **의도적으로 제외**했다. 2026-09-15 사용자 요구
    /// ("x버튼 누르면 그 이후로 안뜨도록")로 뒤집었고, 두 문서도 함께 고쳤다.
    ///
    /// **경계는 「같은 클립보드」다.** 새로 복사하면 `changeCount`가 바뀌므로 칩이 다시 뜬다 —
    /// 복사했는데 안 뜨는 쪽이 훨씬 나쁜 버그다.
    ///
    /// ## ★ 키보드 전용 저장소에 남긴다 (2026-11-25 사장님 보고)
    ///
    /// 예전에는 메모리에만 두고 「프로세스가 죽으면 클립보드도 대개 바뀌어 있어 실제 차이가 없다」고 보았다.
    /// **틀렸다** — ✕로 내린 뒤 나중에 키보드를 다시 열면 같은 클립보드의 칩이 또 떴다(프로세스만 내려갔다).
    /// 그래서 값이 바뀔 때마다 `pasteboardConsumptionStore`(전용 컨테이너, 전체 접근 무관)에 쓰고, 프로세스가
    /// 새로 뜨면 거기서 읽는다.
    ///
    /// ## ★ 번호만으로는 못 막는다 — 지문을 함께 둔다 (2026-11-25 맥 기록 실측, 사장님 결정)
    ///
    /// 번호만 저장한 뒤에도 같은 칩이 5분 뒤 「맥북에서 붙여넣기함」 알림과 함께 또 떴다. 맥 클립보드 번호를 기록해 보니
    /// 아이폰 복사가 맥으로 넘어간 지 8초 만에 맥이 예전 항목으로 되돌아갔고(1072 → 1071), 그 항목이 아이폰으로 **새 번호로**
    /// 다시 넘어왔다. 그래서 번호가 달라도 기록을 버리지 않고(`PasteboardProbe.reconciled` — 재부팅만 예외), 읽은 글의
    /// 지문(`PasteboardFingerprint`)이 기록과 같으면 칩을 띄우지 않는다(`PasteboardProbe.resentConsumption`).
    /// 그때도 내용은 읽으므로 맥 알림은 한 번 뜬다 — 다음 등장은 번호를 옮겨 두어 읽지도 않는다.
    /// 담는 값은 정수(`changeCount`)와 지문(기기 열쇠를 섞은 FNV-1a 16바이트, 암호 API 없음)뿐이다 — 원문·길이는 담지 않는다(`.claude/rules/security.md` 클립보드 절).
    private static var pasteboardConsumption: PasteboardConsumption? = pasteboardConsumptionStore.load() {
        didSet {
            guard pasteboardConsumption != oldValue else { return }
            pasteboardConsumptionStore.save(pasteboardConsumption)
        }
    }
    private static let pasteboardConsumptionStore: PasteboardConsumptionStore = KeyboardOwnPasteboardConsumptionStore()
    /// 지문 열쇠 — 처음 지문을 만들 때 한 번 읽는다(없으면 저장소가 무작위로 만든다)
    private static let pasteboardFingerprintKey: Data = pasteboardConsumptionStore.fingerprintKey()
    /// 클립보드 기록 — 키보드가 쓰는 App Group 데이터 (FA 필요, PDR clipboard-history).
    /// 메모리에 들고 있지 않고 필요할 때 읽는다 — 설정 앱이 끄기/지우기로 비운 것을 놓치지 않게.
    private let clipboardHistoryRepository: ClipboardHistoryRepository = AppGroupClipboardHistoryRepository()
    /// 이모지 「최근 사용」 — **키보드 전용 컨테이너**(App Group 아님, 전체 접근 무관, v1.2.0 ⑤).
    /// ★ 실기에서 재시작 뒤 값이 남지 않는 것으로 밝혀지면 **이 한 줄만** `InMemoryEmojiHistoryRepository.shared`로
    ///   바꾼다(PDR `emoji-recent-persist.md` 6-3절 후퇴안 — 판정·테스트는 그대로 쓴다).
    ///   확인 절차: `docs/v1.2.0/release/v1.2.0-emoji-recent-device-check.md`
    private let emojiHistoryRepository: EmojiHistoryRepository = KeyboardOwnEmojiHistoryRepository()
    /// 자판 위치(v1.5.0 W·P) — 기억은 키보드 전용 컨테이너, 거울은 전체 접근일 때만 App Group(PDR `wide-screen-keypad.md` 5절)
    private lazy var keypadPositionCoordinator: KeypadPositionCoordinator = {
        let coordinator = KeypadPositionCoordinator(memoryStore: KeyboardOwnKeypadPositionStore(),
                                                    mirrorStore: AppGroupKeypadPositionMirrorStore())
        coordinator.onChange = { [weak self] in
            guard let self else { return }
            self.syncKeypadPlacement()
            self.applyKeyboardHeight()
        }
        return coordinator
    }()
    /// 마지막으로 한영 키로 고른 언어(v1.6.0, PDR `docs/v1.6.0/design-reviews/last-language.md`) — 키보드 전용 컨테이너에 값 하나(App Group 아님, 전체 접근 무관).
    /// 언제 바꾸고 언제 저장하는지는 `StartLanguageRule`이 정한다 — 여기는 읽어 넘기고, 돌려받은 것을 걸고 적기만 한다
    private let lastLanguageStore: LastLanguageStore = KeyboardOwnLastLanguageStore()
    private var startLanguageRule = StartLanguageRule(remembered: nil)
    /// 기록에 넣은 마지막 클립보드 changeCount — 등장마다 읽어도 같은 복사를 두 번 읽지 않는다.
    ///
    /// **위 `pasteboardConsumption`와 같은 이유로 타입에 둔다** (2026-09-15).
    /// 인스턴스 변수였을 때는 이 가드도 등장 경계를 못 넘어서, 사용자가 클립보드 기록에서
    /// ✕로 지운 항목이 **키보드를 다시 열 때마다 되살아났다** — PDR clipboard-history가
    /// "✕로 지운 현재 클립보드가 재오픈마다 되살아나지 않게"라고 못박은 가드가 사실상 죽어 있었다.
    private static var recordedPasteboardChangeCount: Int?
    /// 이번 등장에서 사용자가 키를 눌렀나 — **일반 붙여넣기 칩만** 이걸 보고 내려간다.
    ///
    /// 인증번호 칩은 예전부터 `textTail.isEmpty` 게이트(입력란이 비어 있을 때만)를 쓴다.
    /// 그런데 **일반 붙여넣기는 문장 중간에 붙여넣는 경우가 훨씬 흔하다** — 메일을 쓰다 링크를
    /// 붙여넣는 상황에서 같은 게이트를 걸면 칩이 영영 안 뜬다(설계 C-3의 쟁점).
    /// 그래서 일반 칩은 **입력란에 글자가 있어도 뜨고, 사용자가 키를 누르는 순간 내려간다.**
    /// 등장할 때마다 초기화된다(`probePasteboard`).
    private var pasteChipSuppressedByTyping = false
    /// 직전 등장에서 본 자판 폭. 창이 붙기 전 `presizeFreshHostIfNeeded`가 프레임을 미리 잡을 때 쓴다
    /// (익스텐션이 프로세스로 상주하므로 두 번째 등장부터는 항상 안다).
    nonisolated(unsafe) private static var lastKnownHostWidth: CGFloat = 0
    /// 마지막에 화면을 알았을 때 펼친 듀오였나(v1.6.0) — 등장이 시작되기 전에는 화면을 믿을 수 없어 이 값으로 높이를 정한다.
    /// 없으면 펼친 화면에서 뜰 때마다 266pt로 시작했다 244pt로 바로잡힌다. 듀오가 아니면 늘 거짓이라 아무것도 바뀌지 않는다
    private static var lastKnownUnfoldedPhone = false
    /// 마지막으로 본 펼친 화면(짧은 변과 키보드 폭) — 펼쳐서 뜰 때 폭이 올 때까지 한 손 키보드 배치와 추천단어 개수를 이 값으로 정한다
    private static var lastUnfoldedScreen: KeypadScreen?
    /// 이번 등장에서 `viewWillAppear`가 왔는가 — 그 전의 레이아웃은 화면 크기가 틀리게 온다(펼친 듀오에서도 접은 화면 값, 실측 2026-12-18)
    private var hasBegunAppearing = false
    /// 판을 닫은 누름의 둘째 누름 거르기(v1.6.0, PDR `docs/v1.6.0/design-reviews/key-after-panel-tap.md`) — 판 안 누름의 시각과 자리.
    /// 판정은 KeyboardCore `PanelTapKeyGuard`, 여기는 시계·자리만 댄다. **호스트가 아니라 이 인스턴스에 둔다** — 나타날 때·사라질 때 비운다.
    /// 자리는 메모리에만 둔다(저장·로그·분석에 넣지 않는다)
    private var panelTapKeyGuard = PanelTapKeyGuard()
    /// 칩 확인(v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md`) — 칩·줄이 지우기 전에 커서를 한 칸 갔다 오게 해
    /// 지울 글이 정말 커서 앞에 있는지 본다. 판정은 KeyboardCore `CursorCheckCoordinator`, 여기는 커서 옮기기·알림 넘기기·시간 재기만
    private lazy var cursorCheck: CursorCheckCoordinator = {
        let coordinator = CursorCheckCoordinator(host: cursorCheckHost)
        coordinator.replayKey = { [weak self] event, time in self?.replayQueuedKey(event, pressedAt: time) }
        coordinator.onDeferredSettings = { [weak self] in self?.applySettingsLive() }
        return coordinator
    }()
    private lazy var cursorCheckHost = ProxyCursorCheckHost(controller: self)
    /// 확인 중에 줄 선 키를 처리하는 동안만 — 그 키를 **누른 시각**(연타·띄어쓰기 두 번 판정이 누른 때 기준이 되게)
    private var replayedKeyTime: TimeInterval?

    override func viewDidLoad() {
        super.viewDidLoad()
        // 종료 흔적 — 이전 표시 판정 → 새 표시. 설정 로드·입력 뷰 설치보다 **먼저**다(여기서 죽는 경우도 센다, C5)
        exitTrace.didLoad(idiom: ExitTraceHooks.currentIdiom())
        exitTraceMemoryWatcher.start(recording: exitTrace)
        // 클릭음 요건: inputView가 UIInputViewAudioFeedback을 채택해야 playInputClick이 난다
        // (Apple 문서). 서브뷰를 얹기 전에 루트 뷰를 교체한다.
        //
        // **스타일은 `.default`다 — `.keyboard`가 아니다.** 애플 문서(Context7 확인, 2026-09-10):
        // `.keyboard`는 "blur **and tinting**을 적용해 키보드 배경을 흉내 낸다", `.default`는 "blur만".
        // 그 틴트는 `backgroundColor`가 아니라 **뷰가 스스로 그리는 것**이라 배경색 계측에 잡히지 않는다 —
        // 우리가 "우리는 아무것도 안 칠한다(pbgA=0)"고 결론 낸 구멍이 정확히 여기였다.
        // 등장 직후 입력 뷰가 852pt로 잡히는 구간에서 그 틴트가 **자판 위 555pt까지** 깔리고,
        // 퓨어 다크에서는 그것이 사용자가 본 "어두운 남색·검정 띠"가 된다.
        // 최종 화면에서 이 백드롭은 어차피 보이지 않는다 — SwiftUI 루트가 자판 사각형 전체를
        // 테마색으로 불투명하게 덮기 때문이다. 그래서 틴트를 버려도 잃는 것이 없다.
        //
        // **설정을 먼저 읽고 높이를 아는 채로 입력 뷰를 만든다.** 시스템은 입력 뷰가 붙는 순간부터
        // 크기를 묻는데, 그때 우리가 답을 못 하면 제 기본값(실기 852pt = 화면 전체)으로 컨테이너를
        // 만들고 그 둥근 회색 판이 우리 자판이 뜰 때까지 노출된다(사용자 확인 2026-09-10).
        // (`allowsSelfSizing` + `intrinsicContentSize`로 답해 보았으나 852 구간이 그대로여서 되돌렸다 —
        //  실측 없이 동작만 바꾸는 코드는 남기지 않는다. 2026-09-10)
        settings = settingsRepository.load()
        exitTrace.applySettings(exitTraceEnabled: settings.keyboardExitTraceEnabled)
        let clickable = ClickableInputView(frame: .zero, inputViewStyle: .default)
        clickable.preferredHeight = totalKeyboardHeight   // 창이 없어도 세로 기준값은 지금 알 수 있다
        inputView = clickable
        // SwiftUI 호스트를 붙이거나 무거운 준비 작업을 하기 전에 크기 응답부터 준비한다.
        updateHeight()

        // 컨트롤러를 만들기 **전에** 읽는다 — 아래 첫 배열이 컨트롤러의 언어로 만들어져 한글이 한 번 보였다 바뀌지 않는다
        startLanguageRule.remember(lastLanguageStore.load())
        let controller = InputController(
            output: ProxyTextOutput(controller: self),
            hangulSource: Self.makeHangulSource(for: settings),
            startsInHangul: startLanguageRule.startLanguage == .hangul,
            // 칩 확인 중에 줄 선 키는 누른 시각으로 처리한다 — 그 밖에는 지금 시각(기본값과 같다)
            clock: { [weak self] in self?.replayedKeyTime ?? Date().timeIntervalSinceReferenceDate }
        )
        controller.doubleSpacePeriod = settings.doubleSpacePeriod
        // 「123」이 들어갈 자판(쿼티형/키패드형) — 컨트롤러는 들어갈 모드만 고른다(PDR number-symbol-keypad 4-2절)
        controller.symbolKeyboardStyle = settings.symbolKeyboardStyle
        inputController = controller

        let state = KeyboardViewState(
            layout: .layout(for: controller.mode, hangulLayout: settings.activeHangulLayout,
                            numberRow: settings.numberRowEnabled,
                            inputModeSwitchKey: needsInputModeSwitchKey,
                            longPressSymbols: settings.longPressSymbolsEnabled,
                            mergesGlobeIntoLanguageKey: Self.mergesGlobeIntoLanguageKey),
            themeSpec: themeRepository.theme(id: settings.selectedThemeID),
            appearance: settings.appearance,
            themeColorsKeysOnly: settings.themeColorsKeysOnly,
            keyboardHeight: keyboardAreaHeight,
            showsKeyPreview: showsKeyPreview,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            fillsAvailableWidth: fillsAvailableWidth,
            clipboardHistoryEnabled: settings.clipboardHistoryEnabled
        )
        viewState = state
        // 매처·추천 엔진과 등장 상태는 viewWillAppear에서 한 번 준비한 뒤 호스트에 싣는다.
        // 여기서 기본 상태를 먼저 렌더하면 입력란 특성·툴바가 확정될 때 다시 그리게 된다.
        // 학습 연결 — secure 필드·막는 칸(아이디·비밀번호·이름·주소 등, v1.5.0)은 학습에서 뺀다 (보안 규칙)
        // 추천단어가 꺼져 있으면 엔진을 만들지도 배우지도 않는다(v1.6.0 — 예전엔 여기서 엔진이 되살아났다, `WordLearningGate`)
        controller.onWordCommitted = { [weak self] word in
            guard let self, !self.isSecureField,
                  LearningFieldGate.allowsLearning(textContentType: self.textDocumentProxy.textContentType?.rawValue,
                                                   isEmailOrURLField: self.englishFieldTraits.isEmailOrURL),
                  self.wordLearningStep() == .learn else { return }
            self.suggestionEngine?.learn(word: word)
        }
        // 영어 학습(v1.5.0) — 영어 추천을 끄는 입력란·막는 칸에서는 0이고, 그 사이의 메모리 관측도 버린다(두 번 확정 규칙이 칸을 건너 합쳐지지 않게)
        controller.onLatinWordCommitted = { [weak self] run in
            guard let self else { return }
            let secure = self.isSecureField
            guard EnglishLearningGate.allows(
                field: self.englishFieldTraits, textContentType: self.textDocumentProxy.textContentType?.rawValue,
                settingEnabled: self.settings.allowsEnglishSuggestions(isSecureTextEntry: secure))
            else {
                self.englishSuggestionEngine?.discardPendingObservations()
                return
            }
            // 사전에 있는 단어·거름망에 걸리는 run은 저장소를 읽기 전에 거른다 — 영어 단어 확정마다 App Group 설정을 읽지 않게
            let engine = self.englishEngine()
            guard engine.isLatinLearningCandidate(run: run), self.wordLearningStep() == .learn else { return }
            engine.learnLatin(run: run)
        }
        clearSystemContainerBackground()   // 조상이 이미 붙어 있으면 여기서 먼저 잡는다
        applyBackdropColor()
        // 설정 앱이 값을 저장하면 Darwin 알림이 온다 — 키보드가 떠 있는 채로 즉시 반영
        // (PDR field-traits-and-live-settings). 값은 App Group에서 다시 읽는다 (FA 불필요).
        settingsChangeObserver = SettingsChangeObserver { [weak self] in
            DispatchQueue.main.async { self?.scheduleLiveSettingsReload() }
        }
    }

    /// 지구본 필요 여부는 레이아웃 시점에 확정된다 (Apple 문서 — `viewWillLayoutSubviews`에서 읽으라).
    /// viewDidLoad·viewWillAppear에서 읽은 값이 stale하면 첫 프레임 뒤 하단 행이 다시 흘러 깜빡인다
    /// (실기 피드백 2026-09-04) — 첫 레이아웃 패스(첫 프레임 전)에서 맞춰 넣고, 이후에도 바뀌면 따라간다.
    /// 우리 입력 뷰를 담고 있는 **시스템 컨테이너를 투명하게 만든다.**
    ///
    /// 등장 직후 시스템은 키보드 컨테이너를 화면 전체 높이(실기 852pt)로 만들고, 우리 자판은 그
    /// 아래쪽 일부만 덮는다. 우리 뷰는 자판 사각형 밖을 칠하지 않지만(마스크 실기 확인 2026-09-10),
    /// **그 조상 뷰들이 `isOpaque = true`인데 배경색이 없어** 남는 자리가 시스템 기본 판
    /// (둥근 모서리 회색)으로 합성된다 — 사용자가 본 것이 그것이다.
    ///
    /// 조상들을 투명하게 바꾸면 그 자리는 **호스트 앱이 그대로 비친다** = 키보드가 아직 안 올라온
    /// 상태와 같은 그림이 된다. 우리가 만든 뷰는 아니지만 **우리 프로세스 안의 평범한 `UIView`** 이고,
    /// 바꾸는 것도 공개 속성 두 개뿐이다. 최종 상태에서는 우리 뷰가 창을 꽉 채우므로 영향이 없다.
    private func clearSystemContainerBackground() {
        var node: UIView? = view.superview
        var depth = 0
        while let current = node, depth < 6 {
            if current.isOpaque { current.isOpaque = false }
            if current.backgroundColor != nil, current.backgroundColor != .clear {
                current.backgroundColor = .clear
            }
            node = current.superview
            depth += 1
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        clearSystemContainerBackground()
        let needs = needsInputModeSwitchKey
        if let viewState, viewState.needsInputModeSwitchKey != needs {
            viewState.needsInputModeSwitchKey = needs
            refreshLayout()
        }
        // 자판 위치 — 회전·Split View·플로팅으로 화면 판정이 바뀌면 배치도 바뀐다(높이도 — 아래에서 같이 건다)
        syncKeypadPlacement()
        // 접고 펴면 화면이 바뀐다 — 아래 높이 판정과 강제 레이아웃보다 **먼저** 맞춘다
        syncUnfoldedPhone()
        // 높이를 다시 걸어야 하는 두 경우를 **계산 결과로** 판정한다 —
        //  (1) `viewDidLoad`에서는 창이 없어 화면 높이·폭을 몰라 보수값으로 걸어 뒀다.
        //      창이 붙는 이 시점이 첫 프레임 **전**이라, 여기서 바로잡으면 사용자는 못 본다.
        //  (2) 회전·Split View로 폭이 바뀌면 아이패드 기준 높이가 달라진다.
        // 폭만 보면 (1)에서 폭이 그대로인 채 화면 높이만 확정되는 경우를 놓친다.
        if heightConstraint == nil || heightConstraint?.constant != totalKeyboardHeight {
            applyKeyboardHeight(layoutNow: false)   // 이미 레이아웃 패스 안이다 (재진입 금지)
        }
        // F1 — 폭은 여기서야 확정된다. 첫 렌더 전이므로 지금 밀면 사용자는 못 본다.
        presizeFreshHostIfNeeded(tag: "willLayout")
        applyBackdropColor()  // 다크/라이트 트레이트는 여기서 확정된다 (키 캐시로 매 레이아웃 비용 없음)
    }

    // MARK: - 등장 첫 프레임 배경 (실기 피드백 2026-09-04, pure-dark 테마)

    /// SwiftUI 루트가 테마 배경을 그리기 전 프레임에는 시스템 키보드 블러(라이트 호스트에선 밝은 회색)나
    /// 투명 호스팅 뷰가 보여, 어두운 테마에서 키보드가 뜰 때마다 밝게 번쩍였다. UIKit 배경을 같은 테마 색으로
    /// 미리 칠해 어느 프레임에도 밝은 면이 없게 한다. 팔레트 선택 규칙은 `ResolvedTheme`과 같다.
    private var appliedBackdropKey: String?

    private func applyBackdropColor() {
        let style = traitCollection.userInterfaceStyle
        // 펼친 듀오와 '키만 테마 색'은 배경 모양이 달라진다(v1.6.0, PDR `duo-unfolded.md`·`keys-only-theme-color.md`) —
        // 띄운 채 접거나 펴도, 설정을 켜고 꺼도 다시 칠하게 둘 다 열쇠에 넣는다
        let unfolded = isUnfoldedPhone
        let key = "\(settings.selectedThemeID)/\(settings.appearance)/\(style.rawValue)/\(unfolded)/\(settings.themeColorsKeysOnly)"
        guard key != appliedBackdropKey else { return }
        appliedBackdropKey = key
        let spec = viewState?.themeSpec ?? themeRepository.theme(id: settings.selectedThemeID)
        let theme = ResolvedTheme(spec: spec, appearance: settings.appearance,
                                  systemColorScheme: style == .dark ? .dark : .light)
        let color = UIColor(theme.keyboardBackground)
        // 배경 모양 — SwiftUI 루트는 이 상태에서, 입력 뷰는 같은 함수에서 낸다. 한 겹만 바뀌면 네모가 그대로 남는다
        if let viewState, viewState.isUnfoldedPhone != unfolded { viewState.isUnfoldedPhone = unfolded }
        let backdrop = KeyboardBackdrop.style(isUnfoldedPhone: unfolded, themeID: spec.id, appearance: settings.appearance,
                                              keysOnly: settings.themeColorsKeysOnly)
        // 호스트 뷰 배경.
        //
        // **2026-09-11 정정:** 예전 주석은 "호스트 뷰는 **자판 사각형 그 자체**라 언제나 테마 색으로
        // 칠한다"였다. 14차(`fillInputViewWithHost`)가 그 전제를 깼다 — 호스트는 이제 **상자 전체**
        // (실기 852pt)다. 그런데 이 줄이 갱신되지 않아 **호스트 혼자서도 852pt 단색**을 만들고 있었다
        // (A/B 실측: `hbgA=1.00, hOpq=1`). 검증자가 잰 555pt 단색의 다른 한 축이 이것이다.
        //
        // 16차: 호스트가 상자 전체를 덮는 구성에서는 여기서 칠하지 않는다 — 자판 사각형 뒤 칠은
        // `KeyboardRootView`가 맡는다(`transparentAbove`). 그 대신 2026-09-04의 "등장 첫 프레임
        // 밝은 번쩍임 방어"는 이 경로에서 사라진다 — 그 자리에 시스템 백드롭이 보이는 것이
        // 16차가 의도하는 정상 동작이다.
        let hostPaintsWholeBox = Self.fillInputViewWithHost && Self.transparentAboveContent
        hostingController?.view.backgroundColor = hostPaintsWholeBox ? .clear : color
        // **칠하지 않으면 불투명이라고 선언해서도 안 된다.** `isOpaque = true`인 뷰는 컴포지터에게
        // "내 bounds를 내가 전부 덮는다"고 말하는 것이라, 칠이 없으면 뒤를 그리지 않아도 되는
        // 상태가 된다(15차에서 입력 뷰에 같은 모순이 있었다 — 첫 계측이 `opq=1, bgA=-1`이었다).
        hostingController?.view.isOpaque = !hostPaintsWholeBox
        // 입력 뷰는 시스템이 화면 전체 높이로 잡는 구간이 있다(실기 852pt·30~70ms).
        // 그 구간에 이 색을 칠하면 화면을 덮는 판이 된다 — 색을 넘겨만 두고 **칠할지 말지는
        // 크기를 아는 쪽(`layoutSubviews`)이 정한다.**
        // 칠하지 않는 배경도 완전히 투명하게 두지 않는다 — 누름이 사라진다(`KeyboardBackdrop.inputViewColor`).
        let inputView = view as? ClickableInputView
        inputView?.themeBackground = UIColor(backdrop.inputViewColor(theme: theme.keyboardBackground))
        inputView?.backgroundCornerRadius = backdrop.cornerRadius
        inputView?.isBackdropOpaque = backdrop.isOpaque
        inputView?.backdrop = backdrop
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasBegunAppearing = true   // 여기부터 화면 크기가 맞다 — 아래 높이·안전 여백·배경이 이 값을 본다
        panelTapKeyGuard.reset()   // 키보드를 내렸다 올린 직후의 키는 받는다(지난 등장의 판 누름이 남지 않게)
        cursorCheck.resetForAppearance()   // 칩 확인 — 옮기기에 답을 준 적이 있는지는 뜰 때마다 새로 센다
        // 최초 등장·재등장 모두 화면을 붙이기 전에 설정과 입력란 상태를 준비한다.
        // 재사용 호스트는 viewWillDisappear에서 떼어 둔 채로 갱신해 중간 상태를 렌더하지 않는다.
        clearSystemContainerBackground()
        reloadSettingsIfChanged()
        // 자판 위치 — 설정 앱 값과 키보드 기억 중 마지막으로 고른 쪽(높이는 아래 `applyKeyboardHeight`가 함께 건다)
        keypadPositionCoordinator.reconcile(settings: settings, hasFullAccess: hasFullAccess)
        syncKeypadPlacement()
        // 툴바 두 페이지 — 키보드가 뜰 때는 항상 1페이지부터(사장님 결정 2026-12-04, PDR `toolbar-pages.md`)
        // (후보가 도구 행을 가렸다 비킬 때는 그대로 — 페이지는 뷰 상태가 쥔다, `KeyboardViewState.toolPage`)
        if viewState?.toolPage != 0 { viewState?.toolPage = 0 }
        exitTrace.willAppear(fullAccess: hasFullAccess, mode: exitTraceMode, panel: exitTracePanel,
                             width: view.bounds.width, screenWidth: ExitTraceHooks.screenWidth(of: view))
        // 키보드 크래시 보고(스위치·기본 켜짐, 백로그 14 (나)) — 판정은 KeyboardCore, SDK 호출은 `KeyboardDiagnostics` 한 파일(N4′)
        KeyboardDiagnostics.update(optedIn: settings.keyboardCrashReportEnabled, hasFullAccess: hasFullAccess)
        // 이모지 최근 사용 — 저장소에서 다시 읽고, 설정 앱이 껐으면 여기서 비운다(설정이 그대로여도 매번)
        refreshEmojiHistory()
        // 사용자 문구·외부 팩이 설정 앱에서 바뀌었으면 세대가 올라 있다 — 재구성 키가 다를 때만 다시 만든다(AC-9)
        rebuildSnippetMatcher()
        rebuildSuggestionEngineIfNeeded()
        // 같은 값 대입도 Observation에 통지되므로 바뀐 경우에만 갱신한다.
        // 최종 확인은 기존대로 viewWillLayoutSubviews에서 한다.
        let needs = needsInputModeSwitchKey
        if let viewState, viewState.needsInputModeSwitchKey != needs {
            viewState.needsInputModeSwitchKey = needs
        }
        // 키보드가 내려갔다 다시 뜨는 사이 앱이 텍스트를 바꿨을 수 있다 —
        // 이전 세션의 꼬리·후보를 문서 기준으로 다시 세운다 (textDidChange가 안 오는 호스트 방어)
        readFieldTraits(isAppearing: true)   // 문서를 읽기 전 — 비밀번호 칸이면 읽지 않는다
        inputController?.syncWithDocument(documentTail: documentTailForSync)
        // 함께 살아 있던 다른 컨트롤러가 그 사이 언어를 저장했을 수 있다 — 화면을 붙이기 전에 한 번 더 읽는다
        startLanguageRule.remember(lastLanguageStore.load())
        // 입력란 특성(숫자 패드·리턴 라벨·시작 언어)은 등장마다 다시 적용한다
        applyFieldTraits(force: true)
        applyKeyboardHeight(layoutNow: false)
        // 새 필드에서는 자판부터 (@Observable은 같은 값 대입도 통지하므로 가드)
        if viewState?.showsEmojiPanel == true { viewState?.showsEmojiPanel = false }
        if viewState?.showsClipboardPanel == true { viewState?.showsClipboardPanel = false }
        // 검색 패널도 같은 줄에 포함한다 (계획서 2-8) — 안 닫으면 앱 전환 뒤
        // 자판 없이 패널만 떠 있는 상태가 남는다
        if viewState?.showsBibleSearchPanel == true { closeBibleSearchPanel() }
        closeSnippetCandidatesPanel()   // U7 후보 패널도 같은 이유(열린 상태·목록을 다음 등장으로 넘기지 않는다)
        closeEmojiAlternativesPanel()   // v1.5.0 이모지 고르는 패널도 같다
        closeSnippetSearchPanel()       // v1.6.0 채움글 찾기 판도 같다
        dismissedSuggestionWord = nil  // ✕ 억제는 그 표시 세션에서만 (채움글 칩은 예외 — 편집 전까지 유지)
        suppressesWordSuggestionsAfterCursorMove = false
        updateVisibleTools()
        pasteboardRetryCount = 0        // 등장마다 재시도 예산을 새로 준다
        // probePasteboard의 defer가 후보 행을 갱신한다 — 프로브 직전의 중간 상태는 싣지 않는다.
        probePasteboard()
        if hostingController == nil, let viewState {
            installKeyboardView(state: viewState)
        }
        // 첫 진동·첫 클릭음이 지연·약화되지 않게 미리 준비한다 (Apple 권고)
        if settings.hapticEnabled, hasFullAccess { hapticGenerator.prepare() }
        prepareClickPlayerIfNeeded()
    }

    // MARK: - 입력란 특성 (PDR field-traits-and-live-settings)

    /// 마지막으로 적용한 `keyboardType·returnKeyType·autocapitalizationType` 서명 — 같은 앱 안에서 필드만 바뀌면
    /// viewWillAppear가 오지 않으므로 textDidChange에서 서명 변화로 감지한다.
    private var appliedFieldSignature: String?

    /// 앱이 알려 준 칸 정보 한 벌
    private struct FieldTraits {
        var kind: UIKeyboardType?
        var returnKey: UIReturnKeyType?
        var capitalization: UITextAutocapitalizationType?
        var autocorrection: UITextAutocorrectionType?
        var isSecure = false
    }

    /// 화면에 보일 칸 정보 — 칸을 옮기는 사이(문서 번호가 빈 동안)에는 앞 칸의 것이다(판정은 KeyboardCore `FieldTraitsTracker`)
    private var fieldTraits = FieldTraitsTracker(FieldTraits())
    private var fieldTraitsWaitTask: Task<Void, Never>?

    /// 지금 칸이 비밀번호 칸인가 — 칸을 옮기는 사이에는 앞 칸의 답도 남긴다(확대 미리보기·문서 읽기가 그 사이 풀리지 않게)
    fileprivate var isSecureField: Bool { textDocumentProxy.isSecureTextEntry == true || fieldTraits.shown.isSecure }

    /// 칸 정보를 읽는다 — **문서와 맞추기(`syncWithDocument`) 전에** 부른다. 새 칸을 기다리면 거기서부터 자동 대문자를 멈춘다
    private func readFieldTraits(isAppearing: Bool) {
        let proxy = textDocumentProxy
        fieldTraits.update(FieldTraits(kind: proxy.keyboardType, returnKey: proxy.returnKeyType, capitalization: proxy.autocapitalizationType,
                                       autocorrection: proxy.autocorrectionType, isSecure: proxy.isSecureTextEntry == true),
                           hasDocument: documentIdentifier != nil, isAppearing: isAppearing)
        if fieldTraits.isWaiting {
            inputController?.holdsAutoCapitalization = true
            scheduleFieldTraitsWaitLimit()
        } else {
            fieldTraitsWaitTask?.cancel()
            fieldTraitsWaitTask = nil
            if isAppearing { inputController?.holdsAutoCapitalization = false }
        }
    }

    /// 떠 있는 채로 칸과 문서를 따라간다 — 자동 대문자는 새 칸의 규칙을 **건 뒤에** 푼다(먼저 풀면 앞 칸의 규칙으로 판정한다)
    private func followField() {
        readFieldTraits(isAppearing: false)
        inputController?.syncWithDocument(documentTail: documentTailForSync)
        // 같은 앱 안에서 필드가 바뀌면 여기로만 온다 — 입력란 특성 서명이 바뀐 경우만 적용
        applyFieldTraits(force: false)
        inputController?.holdsAutoCapitalization = fieldTraits.isWaiting
        refreshLayout()  // sync·칸 정보가 자동 대문자 시프트를 바꿨을 수 있다 (바뀐 경우만 통지)
        updateSuggestionBar()
        // 칩 확인 중 칸이 바뀌어 붙들어 둔 키 — 새 칸 정보를 기다리는 중이 아니면 이제 처리한다(`FieldTraitsTracker`와 같은 때)
        cursorCheck.fieldSettled(isWaitingForField: fieldTraits.isWaiting)
    }

    /// 새 칸이 끝내 안 오면 그만 기다린다. 기다리는 동안 한 번만 돈다(주기 확인 아님)
    private func scheduleFieldTraitsWaitLimit() {
        guard fieldTraitsWaitTask == nil else { return }
        fieldTraitsWaitTask = Task { [weak self] in
            try? await Task.sleep(for: FieldTraitsWait.limit)
            guard !Task.isCancelled, let self else { return }
            self.fieldTraitsWaitTask = nil
            guard self.view.window != nil else { return }   // 내려갔으면 다음 등장이 새로 읽는다
            self.fieldTraits.stopWaiting()
            self.followField()
        }
    }

    /// - Parameter force: 키보드가 새로 떴다(`viewWillAppear`) — 서명이 같아도 다시 적용하고, 시작 언어도 새로 정한다
    private func applyFieldTraits(force: Bool) {
        guard let inputController, let viewState else { return }
        // 칸을 옮기는 사이에는 앞 칸의 값이다 — 그래서 아래 서명도 그대로라 문장부호 키·리턴 키·숫자 패드가 안 바뀐다
        let shown = fieldTraits.shown
        let keyboardType = shown.kind ?? .default
        let returnKeyType = shown.returnKey ?? .default
        let autocapitalizationType = shown.capitalization ?? .sentences
        // secure도 서명에 넣는다 — 같은 앱 안에서 아이디 → 비밀번호로 필드만 바뀌면
        // viewWillAppear가 오지 않는데, 확대 미리보기는 그 즉시 꺼져야 한다 (QA N-4)
        let signature = "\(keyboardType.rawValue)/\(returnKeyType.rawValue)"
            + "/\(autocapitalizationType.rawValue)/\(isSecureField)"
        // B2-A — ⏎ 직전 줄 끝을 자동 대문자용으로 기억해도 되는 입력란인가(PDR return-backspace-context). nil은 「모름」 → 거짓.
        // 서명 가드 **앞**에서 매번 넣는다 — 서명은 nil을 `.default`로 채운 값이라 nil ↔ `.default` 필드 전환을 못 본다(검증 R2)
        inputController.returnKeyIsDefault = shown.returnKey == .default
        // B5 C13 — 영어 후보 입력란 끔(제품 선택: 이메일·URL·ASCII 전용·secure·자동 교정 끔). 판정식은 `EnglishSuggestionGate`
        englishFieldTraits = EnglishFieldTraits(
            isEmailOrURL: keyboardType == .emailAddress || keyboardType == .URL,
            isASCIICapable: keyboardType == .asciiCapable || keyboardType == .asciiCapableNumberPad,
            isSecure: isSecureField,
            autocorrectionDisabled: shown.autocorrection == .no)
        // v1.5.0 영어 학습 — 막는 칸에 들어오면 메모리 관측(한 번 본 단어)을 버린다. 칸을 건너 「두 번」이 합쳐지지 않게
        if !EnglishLearningGate.allows(field: englishFieldTraits, textContentType: textDocumentProxy.textContentType?.rawValue, settingEnabled: true) {
            englishSuggestionEngine?.discardPendingObservations()
        }
        // 시작 언어 — 서명 가드 **앞**에서 `keyboardType` 원래 값으로 묻는다. 서명은 nil을 `.default`로 채운 값이라 이메일 → nil → `.default`로
        // 오면 같은 칸으로 보고 돌아가 영어로 남는다. 화면 반영은 아래 `refreshLayout`이나 부르는 쪽(`followField`)의 `refreshLayout`이 한다.
        if let language = startLanguageRule.language(entering: Self.startLanguageField(for: shown.kind), isAppearing: force) {
            inputController.setLetterLanguage(language)
        }
        guard force || signature != appliedFieldSignature else { return }
        appliedFieldSignature = signature
        if viewState.showsKeyPreview != showsKeyPreview { viewState.showsKeyPreview = showsKeyPreview }

        // 숫자 전용 입력란 → 숫자 패드 모드. 그 외 → 들어오기 전 문자 모드로 복귀
        let numberPad: NumberPadKind? = switch keyboardType {
        case .numberPad, .asciiCapableNumberPad: .plain
        case .decimalPad: .decimal
        case .phonePad: .phone
        default: nil
        }
        inputController.setNumberPad(numberPad)
        // 스페이스 오른쪽 문장부호 키 — 입력란 종류를 따른다 (PDR punctuation-key).
        // Safari 주소창은 `.webSearch`다
        fieldPunctuation = switch keyboardType {
        case .emailAddress: .email
        case .URL, .webSearch: .url
        case .twitter: .twitter
        default: .standard
        }

        // 자동 대문자 — 입력란 규칙(.sentences 기본, 이메일·URL·비밀번호는 .none)과 설정을 합친다
        // (PDR auto-capitalization). 시프트 변화는 아래 refreshLayout이 반영한다.
        // 이메일·URL 칸에서는 앱이 규칙을 끄지 않았거나 다음 칸의 규칙이 먼저 와도 첫 글자 대문자를 하지 않는다(v1.6.0)
        fieldAutoCapitalization = Self.autoCapitalization(for: autocapitalizationType)
            .inField(isEmailOrURL: englishFieldTraits.isEmailOrURL)
        applyAutoCapitalizationPolicy()

        let returnKey = Self.returnKeyFace(for: returnKeyType)
        if viewState.returnKey != returnKey { viewState.returnKey = returnKey }
        refreshLayout()
    }

    /// 시작 언어 판정이 보는 입력란 종류 — 이메일·URL·영문 전용은 영어로 시작하고, 종류를 모르면 nil(아무것도 하지 않는다)
    private static func startLanguageField(for type: UIKeyboardType?) -> StartLanguageField? {
        guard let type else { return nil }
        return switch type {
        case .emailAddress: .email
        case .URL: .url
        case .asciiCapable: .asciiCapable
        case .numberPad, .asciiCapableNumberPad, .decimalPad, .phonePad: .numeric
        default: .general
        }
    }

    /// 마지막으로 읽은 입력란의 자동 대문자 규칙. 설정이 바뀌어도 다시 합칠 수 있게 보관한다.
    private var fieldAutoCapitalization: AutoCapitalization = .sentences
    /// 마지막으로 읽은 입력란의 문장부호 키 내용 (`refreshLayout`이 배열에 넣는다)
    private var fieldPunctuation: PunctuationKeySpec = .standard

    /// 입력란 규칙 ∧ 설정 → 컨트롤러. 입력란이 거부하면(`.none`) 설정이 켜져 있어도 동작하지 않는다.
    private func applyAutoCapitalizationPolicy() {
        inputController?.autoCapitalization = settings.autoCapitalization ? fieldAutoCapitalization : .none
    }

    private static func autoCapitalization(for type: UITextAutocapitalizationType) -> AutoCapitalization {
        switch type {
        case .none: .none
        case .words: .words
        case .sentences: .sentences
        case .allCharacters: .allCharacters
        @unknown default: .sentences
        }
    }

    /// 리턴 키 표시 — `.done`은 ✓(사용자 요청 "체크 버튼"), 나머지는 Apple 한국어 키보드 관례의 텍스트
    private static func returnKeyFace(for type: UIReturnKeyType) -> ReturnKeyFace? {
        switch type {
        case .done: .done
        case .search, .google, .yahoo: .text("검색")
        case .go: .text("이동")
        case .send: .text("보내기")
        case .next: .text("다음")
        case .join: .text("연결")
        case .continue: .text("계속")
        case .route: .text("경로")
        case .emergencyCall: .text("긴급")
        case .default: nil
        @unknown default: nil
        }
    }

    /// 현재 모드·설정에 맞는 배열을 뷰에 반영한다 (바뀐 경우에만 통지)
    private func refreshLayout() {
        guard let inputController, let viewState else { return }
        let layout = LayoutDefinition.layout(
            for: inputController.mode, hangulLayout: settings.activeHangulLayout,
            numberRow: settings.numberRowEnabled,
            inputModeSwitchKey: viewState.needsInputModeSwitchKey,  // 지구본 불필요 시 하단 행 재배치
            punctuation: fieldPunctuation,                          // 입력란 종류별 문장부호 키
            longPressSymbols: settings.longPressSymbolsEnabled,     // 문자 키 길게 → 기호 (설정)
            letterMode: inputController.letterMode,                 // 키패드 문자 복귀 키 「가」/「ABC」
            mergesGlobeIntoLanguageKey: Self.mergesGlobeIntoLanguageKey)  // 지구본 필요 시 한영에 합침
        if viewState.layout != layout {
            // 자판이 바뀌면 **기준 열 수가 바뀔 수 있다**(두벌식 10 ↔ 천지인 4 ↔ 숫자 패드 3).
            // 높이는 그 열 수에서 나오므로 여기서 다시 걸지 않으면 이전 자판의 높이가 남는다.
            let unitsChanged = viewState.layout.referenceUnits != layout.referenceUnits
            viewState.layout = layout
            if unitsChanged { applyKeyboardHeight() }
        }
        exitTrace.observe(mode: exitTraceMode, panel: exitTracePanel)
        let shifted = inputController.shift != .off
        if viewState.isShifted != shifted { viewState.isShifted = shifted }
        let capsLocked = inputController.shift == .capsLock
        if viewState.isCapsLocked != capsLocked { viewState.isCapsLocked = capsLocked }
    }

    // MARK: - 설정 즉시 반영 (PDR field-traits-and-live-settings)

    private var settingsChangeObserver: SettingsChangeObserver?
    private var liveSettingsReloadTask: Task<Void, Never>?

    /// Darwin 알림 → 120ms 디바운스 → 설정 재적용. 슬라이더 드래그처럼 연속 저장을 한 번으로 합친다.
    private func scheduleLiveSettingsReload() {
        liveSettingsReloadTask?.cancel()
        liveSettingsReloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            // 칩 확인 중이면 결론 뒤로 미룬다 — 자판이 바뀌면 조합이 끊긴다(4-4절)
            guard !self.cursorCheck.deferSettingsIfChecking() else { return }
            self.applySettingsLive()
        }
    }

    private func applySettingsLive() {
        reloadSettingsIfChanged()
        exitTrace.settingsReloaded()
        KeyboardDiagnostics.update(optedIn: settings.keyboardCrashReportEnabled, hasFullAccess: hasFullAccess)  // 끄면 그 자리에서 수집 정지
        rebuildSnippetMatcher()            // 내 채움글·외부 팩 저장도 같은 알림 — 키(세대·채움글 설정)가 같으면 0회(AC-9)
        rebuildSuggestionEngineIfNeeded()  // 학습 초기화 토큰
        keypadPositionCoordinator.reconcile(settings: settings, hasFullAccess: hasFullAccess)  // 설정 앱에서 자판 위치를 골랐다
        syncKeypadPlacement()
        // 제약과 SwiftUI 높이를 **함께** 건다 — 위 `reloadSettingsIfChanged`가 넣은 `viewState.keyboardHeight`는 위치를 맞추기 전 값이라
        // 아이패드에서 한쪽 ↔ 끔(꽉 채움)을 바꾸면 216 ↔ 325가 갈라진다(제약만 바꾸면 다음 레이아웃도 같다고 보고 넘어간다)
        applyKeyboardHeight()
        refreshLayout()
        updateVisibleTools()
        updateSuggestionBar()
        if settings.hapticEnabled, hasFullAccess { hapticGenerator.prepare() }
        prepareClickPlayerIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        hasBegunAppearing = false
        panelTapKeyGuard.reset()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasBegunAppearing = true   // 지난 등장의 `viewDidDisappear`가 `viewWillAppear` 뒤에 늦게 와 꺼 놓았을 수 있다
        reprobePasteboardIfChanged()
    }

    /// 등장 **직후** 클립보드가 갱신돼 보이면 한 번만 다시 읽는다.
    ///
    /// ## 왜 필요한가 (2026-09-15)
    ///
    /// `probePasteboard()`의 호출 지점은 `viewWillAppear` **하나뿐**이라, 그 한 번이 빗나가면
    /// **영영 다시 읽지 않는다.** 다른 앱에서 복사하고 돌아왔을 때 익스텐션이 보는
    /// `UIPasteboard.general.changeCount`가 아직 갱신 전이면 칩이 끝내 안 뜬다
    /// (사용자 보고: "홈 → 다른 앱에서 복사 → 복귀 → 칩이 안 뜸", 같은 앱에서는 잘 뜬다).
    ///
    /// ## 왜 이래도 되는가 (`.claude/rules/security.md`)
    ///
    /// **`changeCount`는 정수 프로퍼티 읽기라 붙여넣기 확인 창을 띄우지 않고 내용도 건드리지
    /// 않는다.** 값이 그대로면 여기서 끝난다 — 평소에는 읽기가 **늘지 않는다.** 달라졌을 때만,
    /// 즉 사용자가 방금 새로 복사했을 때만 `probePasteboard()`가 평소와 같은 1회 읽기를 한다.
    /// 주기 폴링이 아니다(등장당 최대 한 번, 타이머 없음).
    private func reprobePasteboardIfChanged() {
        guard hasFullAccess, !isSecureField else { return }
        guard settings.verificationCodeSuggestionsEnabled
                || settings.pasteSuggestionEnabled
                || settings.clipboardHistoryEnabled else { return }
        let now = UIPasteboard.general.changeCount
        guard now != seenPasteboardChangeCount else { return }
        probePasteboard()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 칩 확인 중이면 그 자리에서 끝낸다 — 앞 조합은 문서를 고치지 않고 놓아두고, 왼쪽만 보냈으면 오른쪽을 보내고, 칩은 버리고,
        // 줄 선 키는 새 글자로 넣는다(4-4절). 내려가는 순간의 쓰기가 칸에 닿는지는 기기에서 볼 일이다
        if cursorCheck.isChecking { inputController?.commitComposition() }
        cursorCheck.keyboardWillHide()
        releaseHostForNextAppearance()      // 수정 C — stolen 재부착을 등장 밖으로 옮긴다
        // 클립보드 파생 값의 체류 최소화 — 다음 등장에서 프로브·패널 열기가 다시 채운다 (리뷰 반영)
        pasteSuggestion = nil
        probedPasteboardConsumption = nil   // 칩과 수명을 같이한다 (위 불변식) — 늦게 온 탭이
                                            // 사라진 칩의 클립보드를 소비하지 못하게 한다
        viewState?.pasteSuggestion = nil
        if viewState?.clipboardEntries.isEmpty == false { viewState?.clipboardEntries = [] }
        fieldTraitsWaitTask?.cancel()       // 내려가는 도중 일반 칸 모양으로 바뀌지 않게
        fieldTraitsWaitTask = nil
        // 예약된 성경 검색은 버린다 — 내려간 키보드를 위해 본문을 훑을 이유가 없고,
        // 다음 등장에서 꼬리가 다시 서면 그때 새로 예약된다.
        bibleSearchScheduler?.cancel()
        snippetSearchCountScheduler?.cancel()   // v1.6.0 채움글 찾기 개수도 같다
        // U7 후보 패널 — 내려갈 때 닫고 목록(채움글 본문)을 놓는다. 등장(`viewWillAppear`)에서도 한 번 더 닫는다
        closeSnippetCandidatesPanel()
        closeEmojiAlternativesPanel()   // v1.5.0 이모지 고르는 패널도 같다
        closeSnippetSearchPanel()       // v1.6.0 채움글 찾기 판 — 찾은 말·목록을 놓는다
        // ⌫ 길게 누르기 — 내려간 키보드에 큐로 남은 반복 박자가 지우지 않게 누름을 끝낸다(PDR backspace-word-acceleration 3-4)
        inputController?.endAllBackspaceHolds()
        exitTrace.willDisappear()           // 끝에서 지운다 — 퇴장 처리 중 크래시도 센다
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        exitTrace.memoryWarning()
    }

    deinit {
        // 퇴장 콜백 없이 해제되면(호스트 크래시 등) 표시에 orphaned를 붙인다(C3). 둘 다 Sendable·락 보호
        exitTrace.deinitialized()
        exitTraceMemoryWatcher.cancel()
    }

    /// 종료 흔적용 자판 종류·패널 — 글자·입력란 종류는 담지 않는다
    private var exitTraceMode: ExitTraceMode {
        inputController.map { ExitTraceMode(inputMode: $0.mode, hangulLayout: settings.activeHangulLayout) } ?? .unknown
    }

    private var exitTracePanel: ExitTracePanel {
        ExitTracePanel(emoji: viewState?.showsEmojiPanel == true, clipboard: viewState?.showsClipboardPanel == true,
                       other: viewState?.showsBibleSearchPanel == true || viewState?.showsSnippetCandidatesPanel == true
                           || viewState?.emojiAlternatives != nil || viewState?.snippetSearchPanel != nil)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // 칩 확인 중이면 알림은 확인 장치에만 넘긴다 — 칸 정보·후보 갱신은 결론 뒤에 한 번 한다(우리가 옮긴 커서를
        // '커서가 옮겨졌다'로 읽어 조합을 버리지 않게, 4-1절)
        guard cursorCheck.textChanged() != .consumed else { return }
        // 커서 이동·필드 전환 — 조합 상태를 문서와 맞춘다. 호스트에 따라 우리 백스페이스의
        // 메아리로도 오므로 꼬리는 문서 문맥에서 다시 세운다 (버리면 "…3절" 재입력이 안 잡힌다)
        followField()
    }

    /// 칩 확인 중의 커서 옮기기 답이 이쪽으로만 오는 앱도 있을 수 있어 같은 확인 장치에 넘긴다. 확인 중이 아니면 하는 일이 없다(전과 같다)
    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        if cursorCheck.textChanged() == .abandoned { followField() }
    }

    /// 커서 앞 문서 텍스트 — 꼬리 재구성용. secure 필드에서는 읽지 않는다 (추천·학습·기록
    /// 제외 규칙). 메모리에만 머물고 로그·파일·네트워크로 나가지 않는다 (보안 규칙).
    private var documentTailForSync: String? {
        guard !isSecureField else { return nil }
        return textDocumentProxy.documentContextBeforeInput
    }

    // MARK: - 이벤트

    private func handle(_ event: KeyEvent) {
        guard let inputController else { return }
        // 칩 확인 중 — 한영·123은 확인을 끝낸 뒤 처리하고, 다른 키는 누른 시각과 함께 줄을 세워 결론 뒤에 처리한다(4-4절).
        // 소리·진동·확대 미리보기는 누를 때 이미 났다 — 늦는 것은 글뿐이다
        if cursorCheck.isBusy {
            switch event {
            case .toggleLanguage, .symbols, .symbolsAlternate:
                cursorCheck.finishEarly()
            default:
                if cursorCheck.enqueue(event, at: Date().timeIntervalSinceReferenceDate) { return }
            }
        }
        let revision = inputController.documentRevision
        switch event {
        case .toggleLanguage, .symbols, .symbolsAlternate: dismissedLatinKey = nil   // B5 C4 — 모드 전환은 영어 ✕ 상태를 남기지 않는다
        default: break
        }
        inputController.handle(event)
        if event == .toggleLanguage { saveToggledLanguage() }
        // 드물게 바뀌는 상태만 뷰에 반영한다 (모드·시프트)
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false  // 다시 타이핑 — 추천 재개
        releaseEmojiChipSuppressionIfDocumentChanged(since: revision)  // ⇧·한영·123으로는 안 풀린다(D17)
        updateSuggestionBar(userEdited: true)
    }

    /// 한영 전환 직후 — 다음에 키보드가 뜰 때 시작할 언어를 적는다. 영문 칸·비밀번호 칸이면 판정이 nil을 준다.
    /// 시스템의 짧은 탭 판정으로 온 한영도 `handle(_:)`을 지나므로 저장은 여기 한 곳이다
    private func saveToggledLanguage() {
        guard let inputController,
              let language = startLanguageRule.languageToSave(afterTogglingTo: inputController.letterLanguage,
                                                              isSecure: isSecureField)
        else { return }
        lastLanguageStore.save(language)
    }

    /// 커서가 있는 문서의 번호 — 칸에 이어지지 않은 동안에는 nil. **프록시에서 바로 읽지 않는다**(비어 있으면 키보드가 죽는다)
    private var documentIdentifier: UUID? {
        DocumentIdentifier.read(from: textDocumentProxy, getter: #selector(getter: UITextDocumentProxy.documentIdentifier))
    }

    // MARK: - 판을 닫은 누름의 둘째 누름 (v1.6.0, PDR `docs/v1.6.0/design-reviews/key-after-panel-tap.md`)

    /// 판 안을 손가락으로 눌렀다 — 그 누름의 자리는 입력 뷰 히트 테스트가 적어 둔 마지막 터치 자리다
    private func recordPanelTap() {
        let touch = (view as? ClickableInputView)?.lastTouchLocation
        panelTapKeyGuard.recordPanelTap(at: ProcessInfo.processInfo.systemUptime,
                                        location: touch.map { PanelTapKeyGuard.Location(x: $0.x, y: $0.y) })
    }

    /// 지금 `location`(창 좌표)에 닿은 키 누름을 받나 — 키캡·지구본 단추가 닿을 때 한 번 묻는다
    fileprivate func acceptsKeyPress(at location: CGPoint?) -> Bool {
        panelTapKeyGuard.acceptsKeyPress(
            at: ProcessInfo.processInfo.systemUptime,
            location: location.map { PanelTapKeyGuard.Location(x: $0.x, y: $0.y) },
            assistiveTechnologyRunning: UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning)
    }

    // MARK: - 칩 확인 (v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md`)

    /// 확인하지 않고 지금처럼 하는 때 — 비밀번호 칸(앞 글을 읽지 않는다), VoiceOver·스위치 제어(커서가 움직이면 글자를 읽는다, 4-1절)
    private var skipsCursorCheck: Bool {
        isSecureField || UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
    }

    /// 지우고 넣는 칩·줄 탭 — 지울 글이 있으면 커서로 확인한 뒤 `commit`을 부른다. 확인하지 않는 때는 바로 부른다(지금과 같다).
    /// `commit`은 넣기 직전의 검사(꼬리 정합·채움글 보류·선택 영역·날짜 칩 낡음)를 **다시** 한다 — 확인하는 사이 바뀌었을 수 있다(6절).
    /// 다르거나 바쁜 앱이 답하지 않으면 넣지 않고 진짜 값으로 꼬리를 다시 세운 뒤 후보를 다시 낸다(`followField`)
    private func replaceAfterCursorCheck(_ request: ReplacementRequest, commit: @escaping () -> Void) {
        let deletion = inputController?.plannedDeletion(for: request)
        let start = cursorCheck.begin(deletion: deletion, skipsCheck: skipsCursorCheck) { [weak self] outcome in
            switch outcome {
            case .replace: commit()
            case .refuse: self?.followField()
            case .drop: break
            }
        }
        if start == .skipped { commit() }
    }

    /// 칩 확인 장치가 보는 문서 번호 — 안전한 읽기 한 곳(`documentIdentifier`)을 그대로 넘긴다
    fileprivate func cursorCheckDocumentIdentifier() -> UUID? {
        documentIdentifier
    }

    /// 확인 중에 줄 선 키 — 누른 시각으로 처리한다
    private func replayQueuedKey(_ event: KeyEvent, pressedAt time: TimeInterval) {
        replayedKeyTime = time
        defer { replayedKeyTime = nil }
        handle(event)
    }

    // MARK: - ⌫ 길게 누르기 단어 단계 (PDR `docs/v1.3.2/design-reviews/backspace-word-acceleration.md`)

    /// ⌫ 터치다운(동기) — 누름 세대와 문서 식별자를 둔다. 돌려주는 값 = 이 누름에서 단어 단계를 써도 되나:
    /// secure면 문맥을 읽지 않고(글자 반복만), VoiceOver·스위치 제어 중에는 끈다(D2), 출시 상수가 꺼져 있으면 끈다(C2W-04).
    /// 식별자·접근성 값은 여기서만 읽어 값으로 넘긴다
    private func beginBackspaceHold(_ hold: UInt64) -> Bool {
        guard let inputController else { return false }
        inputController.beginBackspaceHold(hold, documentIdentifier: documentIdentifier)
        return BackspaceWordPhasePolicy.allows(
            isSecureTextEntry: isSecureField,
            isVoiceOverRunning: UIAccessibility.isVoiceOverRunning,
            isSwitchControlRunning: UIAccessibility.isSwitchControlRunning)
    }

    /// ⌫ 반복 박자 — 끝난 누름의 박자는 버린다(손 뗀 뒤 0건). 글자 박자는 현행 `handle(.backspace)` 그대로,
    /// 닻·단어 박자는 컨트롤러가 판정하고 **문서가 실제로 바뀐 박자에만** 피드백·화면 갱신을 한다
    private func handleBackspaceTick(_ hold: UInt64, _ phase: BackspaceRepeatPhase) {
        guard let inputController, inputController.acceptsBackspaceTick(hold) else { return }
        guard phase != .character else {
            handle(.backspace)   // 칩 확인 중이면 줄에 선다
            return
        }
        // 칩 확인 중의 닻·단어 박자는 이번 박자만 건너뛴다 — 다음 박자가 이어 간다(문서에 쓰지 않는다)
        guard !cursorCheck.isBusy else { return }
        let revision = inputController.documentRevision
        _ = inputController.handleBackspaceRepeat(hold, phase: phase, documentIdentifier: documentIdentifier)
        guard inputController.documentRevision != revision else { return }
        playKeyFeedback()
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false
        releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
        updateSuggestionBar(userEdited: true)
    }

    /// 사용자 입력 하나가 **문서 글자를 실제로 바꿨으면** 이모지 칩 탭 뒤 숨김을 푼다(PDR emoji-word-suggestion D17).
    /// ⇧·한영·123·페이지 전환처럼 문서를 안 바꾸는 키로는 풀리지 않는다 — 풀리면 넣은 「자동차」에 새로 뽑은 칩이 떠
    /// 다시 누를 때 `🚕 🚗 자동차`가 된다(검증 ⑤-2b 참고 1). 키 종류 목록이 아니라 실제 쓰기 횟수를 비교하므로
    /// 새 키가 생겨도 맞고, 거절된 삽입(꼬리 정합 실패)도 풀지 않는다.
    private func releaseEmojiChipSuppressionIfDocumentChanged(since revision: Int?) {
        guard let revision, inputController?.documentRevision != revision else { return }
        Self.emojiChipState.documentDidChange()
    }

    // MARK: - 채움글 · 추천단어

    /// 설정이 켜져 있을 때만 매처를 만든다. 순서(10-3): U1 순서 목록(내 채움글·외부 문구형 팩) → 내장 팩 → 날짜·시간 → 외부 팩
    /// 템플릿 → 성경. 끈 팩(`disabledSnippetPacks`)은 구성에서 뺀다.
    ///
    /// ★ **재구성 키가 같으면 아무것도 하지 않는다**(외부 채움글 9-5·AC-9) — 키 = 사용자 문구·팩 세대 + 채움글 관계 설정.
    /// 테마·진동·슬라이더 알림에서는 다시 만들지 않는다. 내 채움글 저장은 `PackStore`가 세대를 올리므로 키가 바뀐다.
    ///
    /// ★ R17 채택(P-2 6-3b) — 다시 만들 때는 새로 읽기 **전에** 옛 매처와 옛 읽기 결과(정적 캐시)를 놓는다. 옛·새가 함께 사는
    /// 피크(9-5 「옛 + 새 + 디코드」)가 실측 1.81MB 줄었다. 재구성은 메인 스레드 동기라 그사이 칩 공백이 화면에 나오지 않는다
    /// (P-2 6-6 ③ — PDR 9-5의 「수 ms 동안 칩 없음」은 비동기를 가정한 문장이다).
    private func rebuildSnippetMatcher() {
        let key = SnippetRebuildKey(settings: settings, userSnippetsGeneration: packGenerations.userSnippetsGeneration,
                                    packsGeneration: packGenerations.packsGeneration)
        guard key != snippetMatcherKey else { return }   // 같은 키 — 아무것도 놓지도 만들지도 않는다(AC-9)
        snippetMatcher = nil   // R17 — 키가 바뀌어 실제로 다시 만들 때만 여기 온다. 옛 매처부터 놓는다
        // U7 — 열린 후보 목록은 옛 매처가 만든 것이다(꺼진 팩·바뀐 순서의 행이 남을 수 있다). 매처를 갈 때만 닫는다(같은 키면 위에서 끝)
        closeSnippetCandidatesPanel()
        // v1.6.0 채움글 찾기 — 판과 재료도 옛 배열을 함께 쥐고 있다. 새로 읽기 전에 놓아야 R17이 그대로다
        closeSnippetSearchPanel()
        snippetSearchCatalog = nil
        snippetSearchCountScheduler?.cancel()   // 개수 예약도 옛 재료를 쥐고 있다 — 다음 갱신이 새 재료로 다시 만든다
        snippetSearchCountScheduler = nil
        guard settings.snippetsEnabled else {
            snippetMatcherKey = key
            Self.snippetSourcesCache = nil   // 채움글을 끄면 읽어 둔 외부 팩(최대 약 3.5MB)도 놓는다(검증 F6)
            return
        }
        let disabled = settings.disabledSnippetPacks
        // 내장 팩은 **팩 단위**로 받는다 — 후보 목록 행의 출처(「국가 상징문」/「인사·상용구」, U7). 로더에는 지금처럼 이어 붙인 배열
        let builtInGroups = BuiltInSnippetEntries.enabledGroups(
            disabled: Set(disabled), anthem: bundledSnippetRepository, greetings: greetingsSnippetRepository)
        let builtIn = builtInGroups.flatMap(\.entries)
        let sources = loadSnippetSources(builtIn: builtIn, disabled: Set(disabled))
        // ★ 키는 **캐시해도 되는(성공) 결과일 때만** 기록한다(검증 C4 · F1과 같은 판정 `Result.isCacheable`). 일시 실패(세대 불일치·
        //   소실)면 키를 비워 두어 다음 알림·등장이 다시 읽는다 — 키를 먼저 기록하면 세대가 바뀔 때까지 같은 VC가 다시 읽지 않았다
        snippetMatcherKey = sources.isCacheable ? key : nil
        let composed = SnippetSourceComposer.compose(
            order: sources.order, userEntries: sources.userEntries, packs: sources.packs,
            builtInGroups: builtInGroups.map { SnippetSourceComposer.BuiltInGroup(packID: $0.packID, entries: $0.entries) })
        snippetMatcher = SnippetMatcher(
            bible: disabled.contains(SnippetPack.bible) ? nil : bibleRepository,
            entries: composed.entries,
            biblePrefix: settings.bibleSnippetPrefixEnabled,
            // 날짜·시간 팩 — 문구 JSON이 없는 **계산 팩**이다. 끄면 파서를 아예 싣지 않는다(세 갈래 전부 빠진다).
            // 값은 미리 계산하지 않는다 — 매처가 적중한 순간 `now()`를 읽는다(PDR 1절).
            dates: disabled.contains(SnippetPack.date)
                ? nil
                : DateSnippetParser(style: settings.dateSnippetStyle, calendar: dateSnippetCalendar),
            templates: composed.templates,
            // U7 — 후보 목록 행의 출처(줄 구간 표). 칩 판정에는 쓰이지 않는다. 화면 표시 전용 — 로그·분석 금지(10-6 ⑧)
            origins: composed.origins
        )
        snippetSearchCatalog = composed.searchCatalog   // 매처와 같은 배열을 나눠 쓴다(복사 없음)
    }

    /// 외부 채움글 순차 로드(9-4) — 사용자 문구·snapshot을 **일관되게** 읽고(8절), 예산 안의 팩만 돌려준다. 세대와 켜진 내장이
    /// 같으면 프로세스 캐시를 쓴다. App Group이 없으면(있을 수 없는 구성) 사용자 문구만 — 지금과 같은 동작.
    private func loadSnippetSources(builtIn: [SnippetEntry], disabled: Set<String>) -> PackSnapshotLoader.Result {
        let builtInDisabled = disabled.intersection([SnippetPack.anthem, SnippetPack.greetings])
        let wanted = SnippetSourcesKey(userSnippetsGeneration: packGenerations.userSnippetsGeneration,
                                       packsGeneration: packGenerations.packsGeneration, builtInDisabled: builtInDisabled)
        if let cached = Self.snippetSourcesCache {
            if cached.key == wanted { return cached.result }   // 새 VC(키 nil)·채움글 무관 설정 변경은 다시 읽지 않는다
            // R17 — 옛 읽기 결과는 새로 읽기 **전에** 놓는다. 이 뒤 읽기가 일시 실패하면(F1) 캐시는 빈 채로 남고 매처 키도 비어(C4)
            // 다음 알림·등장이 다시 읽는다 — 놓은 옛 결과로 되돌아가지 않는다
            Self.snippetSourcesCache = nil
        }
        guard let loader = PackSnapshotLoader.live() else { return .userOnly(userSnippetRepository.entries()) }
        let result = loader.load(builtIn: builtIn)
        // ★ 일시적 실패(세대 불일치·소실)로 외부 팩을 뺀 결과는 캐시하지 않는다 — 판정은 `Result.isCacheable`(테스트됨, 검증 F1).
        //   매처 키는 부르는 쪽이 같은 값으로 비운다(C4)
        guard result.isCacheable else {
            Self.snippetSourcesCache = nil
            return result
        }
        // 캐시 키는 **실제로 읽은** 세대 — 그사이 바뀌었으면 다음 재구성이 다시 읽는다
        Self.snippetSourcesCache = (SnippetSourcesKey(userSnippetsGeneration: result.userSnippetsGeneration,
                                                      packsGeneration: result.packsGeneration,
                                                      builtInDisabled: builtInDisabled), result)
        return result
    }

    /// iPad 병렬 사용(Split View 등)에서는 키보드가 떠 있는 채로 설정 앱이 학습을
    /// 초기화할 수 있다 — viewWillAppear가 안 와서 토큰 변화를 모르는 상태로 learn이
    /// 저장하면 세션 메모리의 옛 단어가 비워진 저장소를 도로 채운다. 저장이 일어나는
    /// 지점(한글·영어 학습 콜백)에서만 토큰을 재확인한다 (단어 확정당 1회 — 핫패스 아님).
    /// 바뀌었으면 두 엔진을 다시 만들고 **이번 단어는 버린다**.
    ///
    /// v1.6.0 — 판정은 KeyboardCore `WordLearningGate` 하나다. **추천단어가 꺼져 있으면 건너뛴다**(엔진을 만들지도 배우지도 않는다).
    /// 꺼진 채 뜬 키보드는 맞춘 표시가 nil이라 예전엔 여기서 엔진이 되살아나 추천단어가 뜨고 학습했다.
    /// 같은 번에 읽은 설정의 '추천단어'도 함께 본다 — 떠 있는 채로 설정 앱이 끈 경우(재반영 120ms 전)도 막는다. 읽기는 예전처럼 한 번이다.
    private func wordLearningStep() -> WordLearningGate.Step {
        let latest = settingsRepository.load()
        let step = WordLearningGate.step(
            suggestionsEnabled: settings.suggestionsEnabled, latestSuggestionsEnabled: latest.suggestionsEnabled,
            appliedResetToken: appliedLearningResetToken, latestResetToken: latest.learningResetToken)
        if case .rebuildEngineDroppingWord(let token) = step { rebuildSuggestionEngine(token: token) }
        return step
    }

    /// 영어 엔진 — 필요할 때 만든다(사전 mmap이라 가볍다). v1.5.0부터 영어 학습 저장소(`keyboard.userWords.en`)를 받는다
    private func englishEngine() -> SuggestionEngine {
        if let englishSuggestionEngine { return englishSuggestionEngine }
        let engine = SuggestionEngine.english(
            dictionary: BundledWordDictionary(resource: "words-en"),
            userWordRepository: AppGroupUserWordRepository.english())
        englishSuggestionEngine = engine
        return engine
    }

    /// 켬/끔 또는 학습 초기화 토큰이 바뀔 때만 만들고 버린다 — 유지 이유는 프로퍼티 주석 참조.
    private func rebuildSuggestionEngineIfNeeded() {
        // 영어 엔진은 꺼졌을 때 놓는다(켜지면 첫 후보·첫 학습 때 다시 연다). 학습 초기화 토큰은 아래 재생성이 함께 본다
        if !settings.suggestionsEnabled { englishSuggestionEngine = nil }   // v1.5.0 — 「추천단어」 하나가 영어도 켜고 끈다
        guard settings.suggestionsEnabled else {
            suggestionEngine = nil
            return
        }
        if suggestionEngine == nil || appliedLearningResetToken != settings.learningResetToken {
            rebuildSuggestionEngine(token: settings.learningResetToken)
        }
    }

    /// 엔진을 새로 만든다 — 세션 메모리는 버려지고 저장소에서 다시 로드한다.
    /// 영어 엔진은 버리기만 한다(학습 단어·메모리 관측째) — 다음 후보·학습 때 저장소에서 다시 연다
    private func rebuildSuggestionEngine(token: Int) {
        suggestionEngine = SuggestionEngine(
            dictionary: BundledWordDictionary(),
            userWordRepository: AppGroupUserWordRepository()
        )
        englishSuggestionEngine = nil
        appliedLearningResetToken = token
    }

    /// 툴바 후보 갱신 — 채움글 칩이 있으면 칩만, 없으면 추천단어 최대 3개(넓은 화면 4개). ✕로 내린 후보는 억제.
    /// - Parameter userEdited: 사용자가 키·후보 탭으로 텍스트를 바꿨는가. 참일 때만 추천단어 ✕ 억제의
    ///   해제 조건(접두 이탈)을 평가한다. 커서 이동·textDidChange 같은 sync 경로는 꼬리가 바뀌어도 억제를
    ///   유지한다 — ✕ 뒤 ◀로 커서를 옮기면 단어가 짧아져 억제가 풀리고 후보가 되살아나던 문제
    ///   (사용자 피드백 2026-09-04). 호스트의 textDidChange 메아리가 억제를 푸는 것도 막는다.
    ///   채움글 칩의 ✕도 같은 규칙 — 사용자 편집으로 꼬리가 바뀔 때만 해제(재표시·sync로는 유지).
    /// - Parameter documentContextKnown: 거짓이면 커서 도구 이동 직후라 꼬리를 비운 채다(문맥 모름) — 이모지 도구 배지는
    ///   앞 값을 그대로 둔다(`EmojiToolBadge.nextBadgeCount`). 곧 오는 `textDidChange`가 다시 계산한다
    private func updateSuggestionBar(userEdited: Bool = false, documentContextKnown: Bool = true) {
        guard let viewState, let inputController else { return }
        exitTrace.observe(mode: exitTraceMode, panel: exitTracePanel)   // 패널 열기·닫기 뒤에 불린다 — 바뀐 경우만 기록
        // 비밀번호 필드에서는 매칭·표시·학습 모두 하지 않는다 (보안 규칙)
        let secure = isSecureField

        // secure 게이트는 매처 안에 있다 — 날짜 팩 수용 기준 8을 `swift test`로 잠그려고 옮겼다(규칙은 같다).
        // 꼬리 잘림은 단어 경계용 — 후보 목록(`openSnippetCandidatesPanel`)에도 같은 값을 넘긴다
        let matched = snippetMatcher?.suggestion(
            forTail: inputController.textTail, isSecureTextEntry: secure, tailIsTruncated: inputController.textTailIsTruncated)
        // ✕로 내린 추천단어는 같은 단어를 이어 치는 동안(접두 유지) 다시 띄우지 않는다.
        // 해제 판정은 사용자 편집 때만 — 커서 이동으로 꼬리가 바뀐 것은 "이어 치기"가 아니다.
        let currentWord = inputController.currentWord
        if userEdited, let dismissedWord = dismissedSuggestionWord,
           currentWord.isEmpty || !currentWord.hasPrefix(dismissedWord) {
            dismissedSuggestionWord = nil
        }
        // ✕로 내린 채움글 칩은 사용자가 편집해 꼬리가 바뀌기 전까지 숨긴다 — 재표시·커서 이동·메아리로는
        // 되살아나지 않고, 지웠다 다시 치면(꼬리 변화) 다시 뜬다 (사용자 요청 2026-09-04)
        if userEdited, let dismissedTail = Self.dismissedSnippetTail, dismissedTail != inputController.textTail {
            Self.dismissedSnippetTail = nil
        }
        // 채움글 칩(`snippet`)은 붙여넣기 칩 판정 **뒤**에 낸다 — 붙여넣기 칩이 먼저다(D19, 아래 `SnippetChipGate`).

        // 채움글 후보가 있으면 툴바는 채움글 칩만 보인다 — 추천단어("절대"·"저를")는 함께
        // 띄우지 않는다 (사용자 결정 2026-09-03: 단축어를 쳤을 땐 "붙여넣을지"만 묻는다).
        // 커서 이동(◀▶·트랙패드) 뒤에는 다음 키 입력까지 추천단어를 띄우지 않는다 — 커서가 단어
        // 중간에 있으면 후보 탭이 커서 앞만 바꿔 "안녕하세요요"처럼 뒤 글자가 남는다.
        // 사용자가 키를 누른 뒤에는 일반 붙여넣기 칩을 내린다 (아래 게이트 참조).
        // **붙여넣기 칩 판정을 추천단어보다 먼저 한다** — 성경 배지가 칩 유무에 걸려 있고,
        // 배지 유무가 다시 추천단어 개수를 정하기 때문이다(아래 참조).
        if userEdited { pasteChipSuppressedByTyping = true }

        // 붙여넣기 칩 — **두 종류가 같은 게이트를 쓴다** (2026-09-16 통일).
        //
        // 규칙 하나: **등장하면 뜨고, 사용자가 키를 누르면 그 등장 동안 내려간다.**
        // 타이핑을 이어 가는 사람에게는 방해가 되지 않고, 붙여넣으려던 사람은 이미 탭했다.
        // (시간 제한 안도 있었지만 익스텐션에 타이머를 새로 들이지 않았다 — 실기 없이는
        //  초 수를 정할 근거가 없고, 키 입력은 관측 가능한 신호다.)
        //
        // ## ★ 인증번호에 걸려 있던 `textTail.isEmpty` 게이트를 없앤 이유 (사용자 보고 2026-09-16)
        //
        // 예전에는 인증번호만 "입력란이 비어 있을 때만" 떴다. 그런데 **막혔을 때 대체 표시가
        // 없다** — 일반 텍스트 칩으로 넘어가지도 않으므로 사용자는 복사를 했는데 툴바에
        // 아무 것도 못 본다. 실제 보고가 그것이었다: 문자 전문
        // (`[Web발신]…인증번호 [268755]를…`)을 복사했는데 번호가 안 떴다.
        // **추출은 정상이었다**(`VerificationCodeDetector` 테스트로 확인) — 게이트가 막은 것이다.
        //
        // 「입력란이 비어 있을 때만」은 인증번호 칸을 가정한 규칙인데, 실제로는 이미 몇 자를
        // 쳤거나 메모·검색창처럼 글자가 있는 칸에서 붙여넣는 경우를 전부 막았다.
        // 일반 텍스트 쪽이 같은 이유로 이미 꼬리 게이트를 버렸다(설계 C-3) — **두 종류를
        // 다르게 둘 근거가 남아 있지 않다.** 잘못 떠도 키 한 번이면 내려가고, 안 뜨는 쪽은
        // 사용자가 복구할 방법이 없다. 비대칭이라 느슨한 쪽을 고른다.
        //
        // secure 입력란은 둘 다 제외한다 — **복사한 쪽**이 아니라 **붙여넣을 쪽**이 비밀번호 칸인
        // 경우다. 사용자의 "비밀번호 관련 없이 모두 보여준다" 결정은 복사한 쪽 이야기다.
        // 식은 `PasteChipGate`(KeyboardCore)에 있다 — 익스텐션 타깃은 `swift test`가 닿지 않는다.
        let chip = PasteChipGate.visibleChip(
            pasteSuggestion, hasFullAccess: hasFullAccess, isSecureTextEntry: secure,
            isSuppressedByTyping: pasteChipSuppressedByTyping)
        // ★ K4(2026-10-08): 선택 영역이 있으면 지우고 넣는 치환 후보(채움글·U7·성경 배지·추천단어·이모지)를 띄우지 않는다 — 탭해도
        //   `InputController`가 같은 식으로 거절한다(첫 `deleteBackward`가 선택 영역을 지워 지울 개수가 어긋난다). 유무만 본다.
        //   secure는 읽지 않는다(어차피 후보가 없다). 호스트가 선택만 바꿀 때 이 함수가 불리는지는 호스트에 달렸다 — 탭 거절이 최종 방어다
        let hasSelection = !secure && inputController.hasSelectedText
        // ★ K1(2026-10-08): 채움글을 넣은 뒤 문서가 안 바뀐 동안(다음 사용자 편집 전) 채움글 칩·U7·성경 배지를 보류한다 —
        //   본문이 자기 단축어로 끝나면 같은 칩이 곧바로 다시 떠 퇴장 중 재탭이 두 번 넣었다. 식은 `ReplacementGate`
        let allowsSnippetInsertion = ReplacementGate.allowsSnippetInsertion(
            isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion, hasSelectedText: hasSelection)
        // ★ D19(2026-10-06): **붙여넣기 칩이 채움글 칩(날짜 칩 포함)보다 먼저다** — 붙여넣기 칩이 있으면 그 줄은
        //   `[붙여넣기 칩][✕]`만이고, ✕로 칩을 물리면(클립보드 소비) 채움글 칩(+✕)이 나온다. 그 ✕는 기존 채움글 ✕
        //   그대로(`dismissedSnippetTail`). 예전 주석은 「채움글 > 붙여넣기」라 적었지만 실제로는 둘이 한 줄에 함께 떴다.
        let snippet = SnippetChipGate.visibleSnippet(
            matched, isDismissed: Self.dismissedSnippetTail != nil, hasPasteChip: chip != nil,
            allowsInsertion: allowsSnippetInsertion)
        // U7 — 후보 패널은 칩이 그 구간 그대로이고 꼬리가 그 trigger로 끝나는 동안만 연다(AC-41, 8-F). 칩이 사라졌거나(편집·✕·
        //   붙여넣기 칩) 구간이 바뀌었거나 호스트가 커서·글자를 바꿨으면 즉시 닫는다 — 눌러도 거절되는 목록을 남기지 않는다.
        //   메아리 sync로 꼬리가 흔들려도 trigger로 끝나는 한 닫지 않는다(지시서 R5)
        if let panelTrigger = snippetCandidatesPanelTrigger,
           !SnippetCandidateGate.keepsPanelOpen(panelTrigger: panelTrigger, chip: snippet, tail: inputController.textTail) {
            closeSnippetCandidatesPanel()
        }
        // v1.6.0 채움글 찾기 — 목록은 눌러도 거절될 상태가 되면, 모든 판은 비밀번호 칸이면 닫는다
        if let searchPanel = viewState.snippetSearchPanel,
           !SnippetSearchGate.keepsOpen(searchPanel, tail: inputController.textTail, allowsInsertion: allowsSnippetInsertion,
                                        isSecureTextEntry: secure) {
            closeSnippetSearchPanel()
        }

        // MARK: 성경 검색 배지 (계획서 2-1·2-6)
        //
        // **우선순위**: 붙여넣기 칩 > 채움글 칩 > 배지 + 추천단어 2개 > 추천단어 3개/도구 행 (D19).
        // 칩이 있으면 배지를 숨긴다 — 칩 하나가 이미 287~321pt를 쓴다.
        // ★ D18(2026-10-06): 붙여넣기 칩이 있으면 **추천단어·이모지 칩도** 띄우지 않는다(아래 `hasPasteChip`) —
        //   v1.2.0부터 배지만 막고 추천단어는 함께 떠 `[복사됨][추천]×4[✕]`가 말줄임으로 안 보였다(실기 세션 1 K7).
        //   ✕로 칩을 물리면 지금 단어의 후보(채움글 칩이 맞으면 그 칩, D19)가 나온다.
        // 붙여넣기 칩을 이기게 두는 이유는 4차 A3-4의 재현 경로다: 「믿음」을 쳐 둔 채 앱을
        // 전환했다 돌아오면 꼬리가 다시 서고(배지 조건) 같은 등장에서 억제가 풀려(칩 조건)
        // 둘이 한 줄에 같이 떴다.
        //
        // ★ **값 하나를 배지와 추천단어 개수가 함께 쓴다** (계획서 2-1).
        //   두 곳에서 따로 계산하면 "배지는 없는데 추천단어는 2개"인 어긋남이 생긴다.
        //
        // ## 디바운스를 넣고도 그 규율이 유지되는 이유
        //
        // 여기서 캐스케이드를 **직접 부르지 않는다.** 예약만 걸고 `scheduler.result`를 읽는다 —
        // 배지도 추천단어 개수도 그 한 값에서 나오므로 **어느 순간에도 둘이 어긋날 수 없다.**
        // 지연이 끝나면 스케줄러가 이 함수를 한 번 다시 돌려 둘을 **함께** 다시 낸다.
        // (그때 `schedule`은 같은 꼬리라 아무 것도 하지 않는다 — 재진입이 끊긴다.)
        //
        // ## 패널이 열려 있는 동안은 **얼린다**
        //
        // 패널은 자판 자리를 차지하므로 그동안 사용자는 칠 수 없다. 그런데 호스트가 보내는
        // `textDidChange` 메아리로 꼬리는 흔들릴 수 있고, 그러면 옛 결과가 버려져 **읽고 있던
        // 목록이 사라지거나 다시 그려진다.** 사용자가 손대지 않은 화면이 저절로 바뀌면 안 된다.
        // 그래서 패널이 열린 동안에는 예약도 취소도 하지 않고 지금 값을 그대로 둔다 —
        // 패널은 열릴 때의 결과를 닫을 때까지 유지한다.
        // ★ **게이트를 얼림보다 먼저 본다** (계획서 4절 · 반론자2 4-2).
        //
        // 설정이 OFF로 바뀌면 Darwin 알림 → 120ms 뒤 `updateSuggestionBar()`가 불린다.
        // 그때 패널이 열려 있으면 아래 「얼림」 분기로 먼저 들어가 **OFF가 무시된다.**
        // 그래서 게이트 검사가 앞에 있어야 한다 — 꺼지면 **열린 패널이 즉시 닫히고 결과가 비워진다.**
        //
        // ## 꺼짐 판(2026-12-08)은 거꾸로다 — 기능이 꺼져 있어서 연 판이다
        //
        // 게이트가 닫혀 있는 것이 그 판의 정상 상태라 「게이트가 닫히면 닫기」를 걸면 열자마자 닫힌다. 대신 **기능이 켜지면 닫는다** —
        // 설정 앱에서 켜고 돌아오면 Darwin 알림 → 120ms 뒤 `applySettingsLive` → 여기서, 판이 '꺼져 있어요'라고 사실과 다른 말을 하지 않게.
        // 비밀번호 칸으로 옮겨도 닫는다(그 칸에서는 도구 칸이 접힌다). 판정은 `BibleSearchToolTap.keepsFeatureOffPanel`.
        // 닫은 뒤에는 아래 분기가 지금 상태대로 이어 간다(켜졌으면 예약까지 — 다음 탭이 결과 판이나 단어 없음 판을 연다).
        if viewState.showsBibleSearchPanel, viewState.bibleSearchPanelContent == .featureOff,
           !BibleSearchToolTap.keepsFeatureOffPanel(isFeatureOn: settings.isBibleSearchFeatureOn,
                                                    isSecureTextEntry: isSecureField) {
            closeBibleSearchPanel()
        }
        if !canSearchBible {
            // ★ 옵셔널 체인이다 — 꺼진 사용자에게 스케줄러(=빈도표)를 만들지 않는다
            bibleSearchScheduler?.cancel()
            // 꺼짐 판은 남긴다(바로 위 — 그 판은 게이트가 닫혀 있어서 연 판이다)
            if viewState.showsBibleSearchPanel, viewState.bibleSearchPanelContent != .featureOff { closeBibleSearchPanel() }
        } else if viewState.showsBibleSearchPanel {
            // 얼림 — 아무 것도 하지 않는다.
            //
            // ## ★ 다만 꼬리가 결과와 어긋나면 닫는다 (2026-09-21)
            //
            // 자판이 가려져 **사용자는** 칠 수 없지만 **호스트는** 커서를 옮기거나 글자를 바꿀 수
            // 있고, `textDidChange`가 그 문맥으로 꼬리를 다시 세운다.
            //
            // **검색어 칩과 ✕가 사라진 뒤로도 이 가드는 남긴다** — 막는 대상이 바뀌었다.
            // 이제 `typedText`를 쓰는 곳은 **구절 삽입**뿐인데, 꼬리가 어긋나면
            // `insertSnippet`의 정합 검사가 **조용히 거절한다**(문서는 안전하지만 탭이 먹통이 된다).
            // 사용자에게는 *눌러도 아무 일이 안 일어나는 패널*로 보인다 — 그 상태로 두느니 닫는다.
            //
            // K4 — 선택 영역이 생겨도 닫는다. 구절 행은 `insertSnippet`이라 선택 영역이 있으면 거절된다(같은 「먹통 패널」).
            //
            // ## 안내 판(단어 없음 2026-12-07·꺼짐 2026-12-08)은 이 검사도 건너뛴다
            //
            // 넣을 구절이 없어 「먹통 패널」이 될 일이 없다. 호스트가 글을 바꿔 단어가 잡혀도 판은 열 때 모습 그대로 둔다
            // (결과 판의 얼림과 같은 뜻 — 사용자가 손대지 않은 화면이 저절로 바뀌지 않게). 닫는 길은 도구·'돌아가기'·✕·다른 판·게이트 꺼짐
            // (꺼짐 판은 기능 켜짐·비밀번호 칸)이다.
            if viewState.bibleSearchPanelContent == .results,
               let result = bibleSearchScheduler?.result,
               !inputController.textTail.hasSuffix(result.typedText) || !allowsSnippetInsertion {
                closeBibleSearchPanel()
            }
        } else if allowsSnippetInsertion, canSearchBibleNow(tail: inputController.textTail), snippet == nil, chip == nil {
            // K1·K4 — 배지의 구절 행도 `insertSnippet` 경로라 보류·선택 영역 동안은 예약하지 않는다(아래 `else`가 결과를 버린다).
            //   채움글을 넣은 직후 본문 끝 단어로 뜨던 배지도 한 글자 칠 때까지 뜨지 않는다(A안 부작용, 보고서)
            bibleSearchSchedulerMakingIfNeeded().schedule(tail: inputController.textTail)
        } else {
            bibleSearchScheduler?.cancel()
        }
        let searchResult = bibleSearchScheduler?.result
        // 0건이면 배지 없음 — 캐스케이드가 이미 nil을 준다
        let badgeCount = searchResult?.matches.count

        // 열려 있던 패널은 결과가 사라지면 함께 닫는다 — 빈 패널만 남으면 나갈 길이 칩뿐이다.
        //   안내 판(단어 없음·꺼짐)은 처음부터 결과가 없는 판이라 이 규칙에서 뺀다(빼지 않으면 열자마자 닫힌다 — 2026-12-07·08)
        if badgeCount == nil, viewState.showsBibleSearchPanel, viewState.bibleSearchPanelContent == .results {
            closeBibleSearchPanel()
        }

        // ★ 추천단어 개수는 **실제 배지 유무**로 갈린다 (2026-09-21 밤 — 자리 예약 되돌림).
        //
        // 낮에는 게이트가 켜져 있기만 하면 자리를 비워 두고 2개로 고정했는데, 배지가 없을 때
        // **오른쪽이 비어 보인다**고 사용자가 실기에서 판정했다. 그래서 전처럼 되돌린다 —
        // 결과 0건이면 3개, 1건 이상이면 2개다. 규칙과 근거는 `KeyboardMetrics.wordSuggestionLimit`.
        //
        // ★ 이모지 칩(v1.3.0 ⑤, PDR emoji-word-suggestion Q1·Q2·D9)도 **이 계산 안**에 있다 — 게이트(secure·채움글 칩·
        //   ✕ 억제·커서 이동 억제)를 그대로 물려받고, 지금 치는 단어 **자신**을 정확 조회 1회 한다. 뜨면 단어 칸이 하나
        //   준다(`wordSuggestionLimit(hasBadge:hasEmojiChips:)`). 이 함수는 꼬리를 **다시 세운 뒤**에만 불리고
        //   (`textDidChange`는 sync 뒤), sync(userEdited == false)에서는 뽑은 값을 버리지도 새로 뽑지도 않는다 —
        //   호스트가 꼬리를 잠깐 비웠다 다시 세워도 같은 값이다(검증 ⑤-2a 참고 2, `EmojiChipState`).
        let wordsAllowed = WordSuggestionGate.allowsWords(
            isSecureTextEntry: secure, hasSnippet: snippet != nil, hasPasteChip: chip != nil, hasSelectedText: hasSelection,
            isDismissed: dismissedSuggestionWord != nil,
            isSuppressedAfterCursorMove: suppressesWordSuggestionsAfterCursorMove
        ) && suggestionEngine != nil
        if secure { Self.emojiChipState.reset() }  // secure는 기억을 비운다(D16 예외)
        // v1.5.0 — 뽑은 이모지와 같은 묶음에서 센 다른 후보 수(「+n」, 고르는 패널)를 함께 받는다
        let emojiPick = Self.emojiChipState.pick(
            for: currentWord,
            resolver: wordsAllowed && settings.allowsEmojiChips(isSecureTextEntry: secure)
                ? Self.emojiCandidateResolver : nil,
            isUserEdit: userEdited
        )
        let emoji = emojiPick?.emoji
        // 넓은 화면(아이패드·펼친 듀오)은 한 칸 더 — 한 손 키보드와 같은 화면 판정, 위치와 무관(v1.5.0 백로그 18, 안드로이드와 같다)
        let isWideScreen = viewState.keypadPlacement.kind == .wideScreen
        var words: [String] = []
        if wordsAllowed, let suggestionEngine {
            words = suggestionEngine.suggestions(
                forWord: currentWord,
                limit: KeyboardMetrics.wordSuggestionLimit(
                    hasBadge: badgeCount != nil, hasEmojiChips: emoji != nil, isWideScreen: isWideScreen)
            )
        }
        var candidates = WordSuggestionCandidate.row(
            words: words, emoji: emoji, sourceWord: currentWord, alternativeCount: emojiPick?.alternativeCount ?? 0)
        // ★ B5 — 영어 후보. 한글 run이 없을 때만(C8), 이모지 칩은 없다(이모지는 한글 run에만). 툴바 우선순위·✕·커서 억제는 같은 게이트
        let latinRun = inputController.currentLatinWord
        if userEdited, let key = dismissedLatinKey, !EnglishDismissal.isStillDismissed(dismissedKey: key, currentRun: latinRun) {
            dismissedLatinKey = nil
        }
        if currentWord.isEmpty, let latinRun, englishSuggestionsAllowedNow(secure: secure) && WordSuggestionGate.allowsWords(
            isSecureTextEntry: secure, hasSnippet: snippet != nil, hasPasteChip: chip != nil, hasSelectedText: hasSelection,
            isDismissed: dismissedLatinKey != nil, isSuppressedAfterCursorMove: suppressesWordSuggestionsAfterCursorMove) {
            let english = englishEngine().suggestions(
                forWord: latinRun, limit: KeyboardMetrics.wordSuggestionLimit(
                    hasBadge: badgeCount != nil, hasEmojiChips: false, isWideScreen: isWideScreen))
            candidates = english.map { WordSuggestionCandidate.english($0, typedRun: latinRun) }
        }

        // 날짜 칩은 키마다 새로 계산돼 계산 시각(`computedAt`)만 바뀐다 — 내용이 같으면 다시 싣지 않는다
        // (뷰 갱신 낭비 방지). 값이 같다 = 같은 분/일이라 옛 계산 시각으로도 신선도 판정은 같다.
        if snippet.map({ !$0.hasSameContent(as: viewState.snippetSuggestion) })
            ?? (viewState.snippetSuggestion != nil) {
            viewState.snippetSuggestion = snippet
        }
        if viewState.wordSuggestions != candidates { viewState.wordSuggestions = candidates }
        // v1.5.0 — 이모지 고르는 패널은 그 단어의 이모지 칩이 줄에 떠 있는 동안만 연다(`EmojiAlternativesGate.keepsPanelOpen`)
        if let panel = viewState.emojiAlternatives, !EmojiAlternativesGate.keepsPanelOpen(panel, current: candidates) {
            closeEmojiAlternativesPanel()
        }
        if viewState.bibleMatchCount != badgeCount { viewState.bibleMatchCount = badgeCount }
        // v1.5.0 이모지 도구 배지 `[😊 20]`(PDR emoji-tool-badge) — 뷰는 **도구 줄의 이모지 도구 자리**에서만 그린다(추천단어 줄은 칩 「+n」).
        //   그래서 ✕·커서 이동 억제 같은 추천단어 줄 게이트를 타지 않는다 — 그때가 바로 도구 줄이 보이는 때다.
        //   이모지 칩 탭 뒤 숨김(D17)도 걸지 않는다 — 배지는 넣지 않고 판을 열 뿐이다.
        //   커서 도구 이동 직후(문맥 모름)는 앞 값을 둔다 — 한 걸음마다 아이콘과 배지를 오가며 깜빡이지 않게
        let emojiBadgeCount = EmojiToolBadge.nextBadgeCount(
            previous: viewState.emojiBadgeCount, isContextKnown: documentContextKnown
        ) { EmojiToolBadge.badgeCount(for: emojiToolRecommendations(word: currentWord, secure: secure)) }
        if viewState.emojiBadgeCount != emojiBadgeCount { viewState.emojiBadgeCount = emojiBadgeCount }
        // '추천' 탭 목록은 판이 열려 있고 게이트가 열린 동안만 — 판이 닫혔으면 버리고, 열린 채 게이트가 닫히면(설정 끔·
        //   같은 앱의 비밀번호 칸) 탭을 거둔다. 판(이모지 자판)은 닫지 않는다 — 고른 탭은 처음 규칙으로 돌아간다
        if !viewState.recommendedEmojis.isEmpty, !EmojiToolBadge.keepsRecommendations(
            isPanelOpen: viewState.showsEmojiPanel, isAllowed: settings.allowsEmojiToolBadge(isSecureTextEntry: secure)) {
            viewState.recommendedEmojis = []
        }
        if viewState.pasteSuggestion != chip {
            viewState.pasteSuggestion = chip
        }
        // 여기서도 도구 목록을 다시 낸다. 구절 찾기 개수는 이제 칸을 여닫지 않는다(2026-12-07 — 켜져 있으면 칸은 늘 있고
        //   개수는 배지냐 아이콘이냐만 정한다). 남은 이유는 **같은 앱 안의 입력란 전환**이다 — 비밀번호 칸으로 옮기면
        //   구절 찾기 칸이 접히고 나오면 돌아와야 하는데, 등장(`viewWillAppear`)·설정 재로드·화면 종류 변화 말고
        //   입력란 전환에 도구 목록을 다시 내는 곳은 이 경로(sync → 후보 줄 갱신)뿐이다.
        //   `updateVisibleTools`의 `!=` 가드가 있어 값이 같으면 무효화가 안 난다.
        updateVisibleTools()
        // v1.6.0 채움글 찾기 도구 개수 — 도구 줄은 후보(채움글 칩·붙여넣기 칩·추천단어)가 하나도 없을 때만 보인다
        updateSnippetSearchCount(toolRowVisible: snippet == nil && chip == nil && candidates.isEmpty, secure: secure,
                                 hasSelection: hasSelection)
    }

    // MARK: - 채움글 찾기 도구 개수 (v1.6.0, 2026-12-21 사장님 결정)

    /// 도구 줄의 채움글 찾기 자리에 `[돋보기 12]` — 판정은 KeyboardCore `SnippetSearchToolBadge`, 여기는 배선만.
    ///
    /// 구절 찾기 배지처럼 **키 입력 경로에서 찾지 않는다** — 예약만 걸고(`TailSearchScheduler`, 120ms·주 스레드 밖) 결과를 읽는다.
    /// 결과가 오면 예약이 `updateSuggestionBar()`를 한 번 다시 돌려 여기로 돌아오고, 같은 꼬리라 다시 예약하지 않는다.
    /// 꼬리가 바뀌면 옛 개수는 바로 지운다(구절 찾기 배지와 같다 — 틀린 수보다 잠깐 없는 쪽). 판이 열린 동안은 얼린다.
    /// ★ 커서 도구로 옮긴 직후(꼬리를 비운 채)도 같은 규칙이다 — 빈 꼬리를 예약해 수가 내려간다. 그때 누르면 훑어보기가 열리므로
    /// 앞 값을 두면 '수는 보이는데 훑어보기'가 된다(검증 2026-12-21). 이모지 도구 배지의 앞 값 두기(`EmojiToolBadge.nextBadgeCount`)를
    /// 여기서 쓰지 않는다. 호스트가 커서 앞 글을 알려 꼬리가 다시 서면 그 꼬리로 다시 센다.
    /// 세는 꼬리는 `SnippetSearchToolBadge.tail(of:)` — 누를 때 확정한 뒤 찾는 꼬리와 같다(48자 경계 포함).
    /// 도구가 툴바에 없거나 도구 줄이 안 보이면 세지 않는다.
    private func updateSnippetSearchCount(toolRowVisible: Bool, secure: Bool, hasSelection: Bool) {
        guard let viewState, let inputController else { return }
        let toolShown = viewState.toolPages.contains { $0.contains(.snippetSearch) }
        if !SnippetSearchToolBadge.allowsCount(
            isToolInRow: toolShown && toolRowVisible, isSecureTextEntry: secure, isSnippetsEnabled: settings.snippetsEnabled,
            hasSelectedText: hasSelection, isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion) {
            snippetSearchCountScheduler?.cancel()
        } else if viewState.snippetSearchPanel == nil, let catalog = snippetSearchCatalog {
            snippetSearchCountSchedulerMakingIfNeeded(catalog: catalog).schedule(tail: SnippetSearchToolBadge.tail(of: inputController))
        }
        let count = snippetSearchCountScheduler?.result
        if viewState.snippetSearchCount != count { viewState.snippetSearchCount = count }
    }

    /// 개수 예약 — 지금 재료를 붙들고 만든다. 만료 때 꼬리가 그대로인지 다시 본다(그새 더 쳤으면 버린다)
    private func snippetSearchCountSchedulerMakingIfNeeded(catalog: SnippetSearchCatalog) -> TailSearchScheduler<SnippetSearchTail, Int> {
        if let snippetSearchCountScheduler { return snippetSearchCountScheduler }
        let scheduler = TailSearchScheduler<SnippetSearchTail, Int>(
            search: { tail in SnippetSearchToolBadge.count(for: tail, in: catalog) },
            isStillValid: { [weak self] tail in
                guard let inputController = self?.inputController else { return false }
                return tail == SnippetSearchToolBadge.tail(of: inputController)
            },
            onResultChanged: { [weak self] in self?.updateSuggestionBar() }
        )
        snippetSearchCountScheduler = scheduler
        return scheduler
    }

    // MARK: - 성경 검색 (v1.1.0 ①)

    /// ★ **합성 게이트** — 성경 검색이 지금 동작해도 되는가 (계획서 4절).
    ///
    /// 넷이 **모두 참**이어야 한다. 하나라도 거짓이면 스캔 0회·배지 없음·열린 패널 즉시 닫힘.
    ///
    /// | 게이트 | 왜 |
    /// |---|---|
    /// | `settings.bibleSearchEnabled` | 사용자 스위치. **기본 꺼짐**(사용자 결정 2026-09-19) |
    /// | `settings.snippetsEnabled` | 성경 검색은 채움글의 성경 팩 위에 선다 — 채움글을 끄면 함께 꺼진다 |
    /// | 성경 팩이 켜져 있음 | `disabledSnippetPacks`에 `bible`이 없어야 한다. 팩을 껐는데 검색이 돌면 어긋난다 |
    /// | `!isSecureTextEntry` | 비밀번호 칸에서는 매칭·표시를 하지 않는다(보안 규칙) |
    ///
    /// 2026-09-21까지 이 자리는 `true` 하드코딩이었다 — 「기본 꺼짐」 결정이 코드에 없어
    /// **전원에게 켜져 있었다**(반론자1 A-2). 그것이 출하 차단 항목이었고 여기서 닫힌다.
    /// 식은 `KeyboardSettings.allowsBibleSearch(isSecureTextEntry:)`에 있다 —
    /// **익스텐션 타깃은 `swift test`가 닿지 않아서** 여기 두면 테스트가 식을 복제하게 되고,
    /// 그러면 프로덕션을 고쳐도 테스트가 전부 통과한다(검증자 2절). 도메인에서 24조합을 돈다.
    private var canSearchBible: Bool {
        settings.allowsBibleSearch(isSecureTextEntry: isSecureField)
    }

    private func canSearchBibleNow(tail: String) -> Bool {
        guard canSearchBible else { return false }
        return !tail.isEmpty
    }

    /// 구절 찾기 도구(배지·아이콘)·판 '돌아가기' 탭 — 결과 판·단어 없음 판·꺼짐 판을 열고, 열려 있으면 닫는다.
    ///
    /// 할 일은 `BibleSearchToolTap`이 가른다(2026-12-07 사장님 결정 — 도구가 늘 보인다, 2026-12-08 — 기능이 꺼져 있으면 꺼짐 판).
    /// 개수를 **조합 확정 앞**에서 읽는다 — 손가락이 본 것(배지냐 아이콘이냐)대로 움직이게.
    private func handleBibleBadgeTap() {
        cursorCheck.finishEarly()   // 칩 확인 중이면 끝내고 판을 연다(v1.6.0, 4-4절)
        playToolbarHaptic()
        let action = BibleSearchToolTap.action(isPanelOpen: viewState?.showsBibleSearchPanel == true,
                                               isFeatureOn: settings.isBibleSearchFeatureOn,
                                               matchCount: viewState?.bibleMatchCount)
        // 도구 사용 = 조합 확정 (천지인 pending이 패널을 관통하지 않게 — 다른 패널과 같은 규칙)
        inputController?.commitComposition()
        switch action {
        case .closePanel: closeBibleSearchPanel()
        case .openPanel: openBibleSearchPanel()
        case .openNoWordPanel: openBibleMessagePanel(.noWord)
        case .openFeatureOffPanel: openBibleMessagePanel(.featureOff)
        }
        updateSuggestionBar()
    }

    /// 안내 판 — 구절 찾기 도구를 누르면 자판 자리에 열린다. 단어가 없으면 단어 없음 판(2026-12-07 사장님 결정:
    /// 「클립보드, 이모지 툴바 누르면 내용이 보이듯이 중앙에 내용으로」), 기능이 꺼져 있으면 꺼짐 판(2026-12-08 사장님 결정:
    /// 「툴바에서 누르고 기능이 꺼져 있는경우 켜달라고 내용에 보이도록 하자」). 판 가운데 안내 줄과 '돌아가기'만 있다.
    ///
    /// - 이모지 판·클립보드 판·후보 패널은 닫는다 — 결과 판을 열 때(`openBibleSearchPanel`)와 같은 규칙.
    ///   이모지 '추천' 탭 목록은 뒤이은 `updateSuggestionBar`가 판이 닫힌 것을 보고 거둔다(`EmojiToolBadge.keepsRecommendations`).
    /// - 예약된 검색을 버린다 — 검색 지연 중에 눌렀으면 곧 결과가 와서 도구 칸만 배지로 바뀌어 판('찾을 수 없어요')과
    ///   어긋난다. 판이 열린 동안은 얼림이라 다시 예약하지 않고, 판을 닫으면 다음 후보 줄 갱신이 새로 예약한다.
    /// - VoiceOver: 판이 자판을 대신해도 초점은 누른 도구에 남아 바뀐 것을 모른다. 그래서 판 문구를 알림으로 한 번 읽는다
    ///   (판 안의 문구는 접근성 트리에 남아 있어 다시 짚어 들을 수 있다 — `BibleSearchPanelView.message`).
    /// - 열린 동안 얼린다 — 「결과가 사라지면 닫기」·「꼬리가 어긋나면 닫기」를 받지 않는다. 꺼짐 판은 게이트 꺼짐으로도 닫지 않고,
    ///   기능이 켜지거나 비밀번호 칸이면 닫는다(`updateSuggestionBar`의 `keepsFeatureOffPanel`).
    private func openBibleMessagePanel(_ content: BibleSearchPanelContent) {
        guard let viewState, let announcement = content.announcement else { return }
        bibleSearchScheduler?.cancel()
        bibleWordCounter?.cancel()
        viewState.bibleSearchQuery = ""
        viewState.bibleSearchRows = []
        viewState.bibleSearchWordChips = nil
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        if viewState.showsClipboardPanel { viewState.showsClipboardPanel = false }
        closeSnippetCandidatesPanel()   // 패널 분기에서 구절 판보다 앞이다
        closeEmojiAlternativesPanel()
        closeSnippetSearchPanel()
        viewState.bibleSearchPanelContent = content
        viewState.showsBibleSearchPanel = true
        UIAccessibility.post(notification: .announcement, argument: announcement)
    }

    /// 결과 주소마다 본문을 **그때 한 번** 읽어 미리보기를 만든다.
    /// 스캔 중에는 절대 `String`을 만들지 않는다는 계약(`BibleByteScanner`)은 그대로다 —
    /// 여기는 사용자가 패널을 연 순간뿐이고 최대 **1,000행**이다(`BibleSearchCascade.defaultResultLimit`).
    private func openBibleSearchPanel() {
        guard let viewState, let result = bibleSearchResult, !result.matches.isEmpty else { return }
        viewState.bibleSearchQuery = result.matchedQuery
        viewState.bibleSearchRows = bibleRows(for: result.matches)
        viewState.bibleSearchWordChips = nil   // 낱말 칩은 다 센 뒤 한 번에 들어온다
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        if viewState.showsClipboardPanel { viewState.showsClipboardPanel = false }
        closeSnippetCandidatesPanel()   // U7 — 후보 패널이 패널 분기 맨 앞이다
        closeEmojiAlternativesPanel()   // v1.5.0 — 이모지 고르는 패널도 성경 패널보다 앞이다
        closeSnippetSearchPanel()
        viewState.bibleSearchPanelContent = .results
        viewState.showsBibleSearchPanel = true
        startBibleWordCount(first: result)
    }

    /// 주소마다 본문을 그때 한 번 읽어 줄을 만든다 — 판을 열 때와 낱말 칩을 고를 때(최대 1,000절, 주 스레드)
    private func bibleRows(for matches: [BibleVerseMatch]) -> [BibleSearchRow] {
        matches.compactMap { match in
            guard let text = bibleRepository.text(
                book: match.book, chapter: match.chapter, verse: match.verse
            ) else { return nil }
            // 창은 패널이 자기 폭에서 자른다(백로그 21 — 넓은 아이패드에서 28자에서 끊겼다)
            return BibleSearchRow(match: match, text: text)
        }
    }

    /// 판을 열 때 낱말 수를 센다(PDR `bible-search-word-chips.md` 3절) — 주 스레드 밖에서, 다 세면 칩을 **한 번에** 넣는다.
    /// 도구 아이콘의 수(스케줄러)에는 아무것도 덧붙이지 않는다. 판을 닫거나 다시 열면 늦은 결과를 버린다(`BibleSearchWordCounter`)
    private func startBibleWordCount(first: BibleSearchResult) {
        guard let inputController else { return }
        let counter = bibleWordCounter ?? BibleSearchWordCounter(cascade: bibleSearchCascade)
        bibleWordCounter = counter
        counter.start(
            tail: inputController.textTail, isTruncated: inputController.textTailIsTruncated, first: first,
            currentState: { [weak self] in
                (self?.viewState?.showsBibleSearchPanel == true && self?.viewState?.bibleSearchPanelContent == .results,
                 self?.bibleSearchResult?.typedText)
            },
            deliver: { [weak self] choices in self?.viewState?.bibleSearchWordChips = choices })
    }

    /// 낱말 칩 일 — 펼치기·접기, 고르기(그 낱말의 목록으로 바꿔 끼우고 접는다, 형광펜도 그 낱말), VoiceOver 쓸기(접힌 채 바꾼다).
    /// 고른 칩을 다시 누르면 접기만 한다(다시 찾지 않는다). 책 고르기는 낱말이 바뀌면 판이 '전체'로 되돌린다.
    /// 펼침·접힘이 바뀐 뒤 0.4초 안의 누름은 버린다(PDR `bible-search-word-chips.md` 11절, 판정 `SearchWordFold` 한 벌)
    private func handleBibleWordAction(_ action: SearchWordAction) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let viewState, viewState.showsBibleSearchPanel, viewState.bibleSearchPanelContent == .results,
              let chips = viewState.bibleSearchWordChips,
              SearchWordFold.accepts(action.input, fold: chips.fold, at: now),
              let next = chips.applying(action, at: now) else { return }
        playToolbarHaptic()
        viewState.bibleSearchWordChips = next
        guard next.selectedIndex != chips.selectedIndex else { return }   // 펼치기·접기만 — 목록은 그대로
        viewState.bibleSearchQuery = next.selected.word
        viewState.bibleSearchRows = bibleRows(for: next.selected.matches)
    }

    /// 펼침·접힘이 바뀐 뒤 0.4초 안의 판 누름은 버린다 — 두 판의 목록 줄·책 칩·종류 칩·낱말 칩·접힌 칩이 지난다
    /// (책 칩은 판이 스스로 거른다, `BibleSearchPanelView`). '돌아가기'와 VoiceOver 쓸기는 거르지 않는다
    private func acceptsSearchPanelInput(_ input: SearchPanelInput, fold: SearchWordFold?) -> Bool {
        SearchWordFold.accepts(input, fold: fold, at: ProcessInfo.processInfo.systemUptime)
    }

    /// 결과 판·안내 판(단어 없음·꺼짐)을 함께 닫는다 — 닫는 길(도구·'돌아가기'·✕·다른 판·게이트 꺼짐·기능 켜짐·등장)이 모두 여기를 지난다
    private func closeBibleSearchPanel() {
        guard let viewState else { return }
        bibleWordCounter?.cancel()   // 세는 중이면 멈추고, 늦게 온 수는 버린다
        viewState.showsBibleSearchPanel = false
        if viewState.bibleSearchPanelContent != .results { viewState.bibleSearchPanelContent = .results }
        viewState.bibleSearchRows = []
        viewState.bibleSearchQuery = ""
        viewState.bibleSearchWordChips = nil
    }

    /// 구절 탭 — 넣을지·어떻게 넣을지는 `BibleSearchRowTap`이 가른다(v1.6.0, PDR `bible-search-word-chips.md` 6절).
    /// 처음 찾은 말·마지막 낱말 목록은 그 말을 지우고 넣는 **기존 채움글 삽입 경로**(칩 확인·꼬리 정합·학습 차단),
    /// 앞쪽 낱말 목록은 지우지 않고 앞에 띄어쓰기 하나를 더해 넣는다(`insertBrowsedSnippet`). 판이 열려 있고 그 줄이 지금 목록에
    /// 있을 때만 넣는다 — 첫 누름이 판을 닫아 빨리 두 번 눌러도 한 번만 들어간다(세 종류 모두)
    private func handleBibleRowTap(_ row: BibleSearchRow) {
        guard !cursorCheck.isBusy, let viewState, let inputController else { return }   // 칩 확인 중의 누름은 받지 않는다(v1.6.0)
        guard acceptsSearchPanelInput(.tap, fold: viewState.bibleSearchWordChips?.fold) else { return }   // 펼치고 접은 직후(11-5)
        let insertion = BibleSearchRowTap.insertion(
            row: row, isPanelOpen: viewState.showsBibleSearchPanel && viewState.bibleSearchPanelContent == .results,
            rows: viewState.bibleSearchRows, first: bibleSearchResult, choices: viewState.bibleSearchWordChips,
            prefixEnabled: settings.bibleSnippetPrefixEnabled, tail: inputController.textTail,
            hasSelectedText: !isSecureField && inputController.hasSelectedText,
            isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion)
        guard insertion != .none else {
            // 앞쪽 낱말이 선택 영역·보류로 거절됐으면 후보 줄 갱신이 판을 닫는다(얼림 분기의 `allowsSnippetInsertion`)
            if viewState.showsBibleSearchPanel { updateSuggestionBar() }
            return
        }
        playToolbarHaptic()
        closeBibleSearchPanel()
        let commit: () -> Void = { [weak self] in
            guard let self, let inputController = self.inputController else { return }
            let revision = inputController.documentRevision
            // 거절(꼬리 어긋남·K1 보류·K4 선택 영역) — 문서는 그대로, 후보를 다시 낸다(사용자 편집이 아니다)
            guard inputController.insertSearched(insertion) else {
                self.updateSuggestionBar()
                return
            }
            self.finishSnippetInsertion(since: revision)
        }
        // 칩 확인(v1.6.0) — 지우는 길만(찾은 말부터 커서까지). 앞쪽 낱말은 지우지 않아 바로 넣는다
        if case .replace(let suggestion) = insertion {
            replaceAfterCursorCheck(.snippet(suggestion), commit: commit)
        } else {
            commit()
        }
    }


    // ✕로 내린 성경 배지를 숨기던 타입 변수(`dismissedBibleTail`, 2026-09-21~)는 2026-12-07에 지웠다 —
    // 구절 찾기 도구가 늘 보이고 ✕ 뒤에도 개수를 그대로 보인다(사장님 결정, PDR `bible-tool-always-visible.md`).

    /// ✕로 내린 추천단어 — 그 단어(접두)를 이어 치는 동안 억제되고, 단어가 끝나면 자동 해제
    /// (사용자 요청 2026-09-03). 키보드 재표시 시 초기화.
    private var dismissedSuggestionWord: String?

    /// 영어 후보 게이트(B5 E5) — 설정·secure·모드(C4)·입력란(C13). 후보를 낼 때와 **탭할 때 다시**(C5) 같은 식을 본다
    private func englishSuggestionsAllowedNow(secure: Bool) -> Bool {
        guard let inputController else { return false }
        return EnglishSuggestionGate.allows(
            isEnglishContext: inputController.isEnglishSuggestionContext, field: englishFieldTraits,
            settingEnabled: settings.allowsEnglishSuggestions(isSecureTextEntry: secure))
    }
    /// ✕로 내린 채움글 칩의 꼬리 — **사용자 편집으로 꼬리가 바뀔 때만** 해제된다. 지우고 다시 치면
    /// 꼬리가 한 번 바뀌었다 돌아오므로 칩이 다시 뜬다(사용자 요청 2026-09-04: "6 지우고 다시 6 쳐도
    /// 칩이 나와야 한다"). 편집 없이 오는 변화 — 키보드 재표시·커서 이동·호스트 textDidChange 메아리 —
    /// 로는 다시 뜨지 않는다("✕ 누르면 없어지고 다시는 나오지 않도록"). 그래서 인스턴스가 아니라 타입에
    /// 둔다(등장마다 VC가 새로 만들어져도 유지). 세션 메모리만 — 저장하지 않는다 (사용자 입력 유래 값).
    private static var dismissedSnippetTail: String?
    /// 커서 도구(◀▶)·스페이스 트랙패드로 커서를 옮긴 뒤 참 — 다음 키 입력(또는 후보 탭·재표시)까지
    /// 추천단어를 띄우지 않는다. 커서 이동은 타이핑이 아니고, 단어 중간에서의 완성은 문서를 훼손한다.
    private var suppressesWordSuggestionsAfterCursorMove = false

    /// 툴바 ✕ — 지금 보이는 후보(칩·추천단어·인증번호)를 내리고 도구 행으로 돌아간다.
    private func handleDismissSuggestions() {
        playToolbarHaptic()
        guard let inputController, let viewState else { return }
        // D18·D19 — 붙여넣기 칩이 있으면 채움글 칩·추천단어는 그려지지 않았다(`KeyboardMetrics.candidateRowSnippet`·
        // `candidateRowWords`) — 이 ✕는 붙여넣기 칩만 물리고, 다시 계산하면 채움글 칩 또는 지금 단어의 후보가 나온다.
        // 안 보인 후보를 숨김 처리하지 않는다.
        // ★ U7(AC-43) — 후보 패널이 열려 있으면 **패널만** 닫고 끝낸다. 칩·`dismissedSnippetTail`·추천단어 억제·붙여넣기 소비·
        //   배지는 그대로다(✕를 한 번 더 누르면 그때 지금 규칙대로 내린다). 판정은 `SnippetCandidateGate.dismissEffect`
        switch SnippetCandidateGate.dismissEffect(
            // v1.5.0 — 이모지 고르는 패널도 같은 규칙(열려 있으면 ✕는 패널만 닫는다)
            isCandidatesPanelOpen: viewState.showsSnippetCandidatesPanel || viewState.emojiAlternatives != nil,
            hasPasteChip: viewState.pasteSuggestion != nil,
            hasSnippetChip: viewState.snippetSuggestion != nil,
            tail: inputController.textTail
        ) {
        case .closeCandidatesPanel:
            closeSnippetCandidatesPanel()
            closeEmojiAlternativesPanel()
            updateSuggestionBar()
            return
        case .dismissSuggestions(let hideSnippetTail):
            if let hideSnippetTail { Self.dismissedSnippetTail = hideSnippetTail }
        }
        if viewState.pasteSuggestion == nil, !viewState.wordSuggestions.isEmpty, !inputController.currentWord.isEmpty {
            dismissedSuggestionWord = inputController.currentWord
        } else if viewState.pasteSuggestion == nil, viewState.wordSuggestions.contains(where: \.isEnglish),
                  let latinRun = inputController.currentLatinWord {
            dismissedLatinKey = LatinWordRun.lookupKey(latinRun)   // E10 — 정규화 키로 억제
        }
        if viewState.pasteSuggestion != nil {
            // 이 클립보드를 소비 처리한다 — **다음 등장에도 다시 뜨지 않는다**(타입 변수).
            // 새로 복사하면 changeCount가 달라져 다시 뜬다 (사용자 요구 2026-09-15).
            Self.pasteboardConsumption = probedPasteboardConsumption
            pasteSuggestion = nil
        }
        // 구절 개수는 내리지 않는다(2026-12-07 사장님 결정 — 도구 줄의 구절 찾기 칸에 그대로 보인다, 이모지 도구 배지와 같다).
        // 열려 있던 구절 판만 닫는다 — ✕는 내리는 버튼이다
        if viewState.showsBibleSearchPanel { closeBibleSearchPanel() }
        closeSnippetSearchPanel()
        updateSuggestionBar()
    }

    /// 채움글 칩 탭. **지금 툴바에 떠 있는 칩만 받는다** — 칩은 퇴장 트랜지션(0.28초) 동안에도
    /// 계층에 남아 히트 테스트를 받으므로, 빠르게 두 번 누르면 같은 칩이 두 번 들어온다.
    /// 여기서 상태를 먼저 비워 2회차를 걸러 내고, `InputController`가 꼬리 정합까지 다시 검사한다
    /// (2중 방어 — QA BLOCK-2). 삽입에 실패하면 문서를 건드리지 않고 후보만 갱신한다.
    private func handleSnippetTap(_ suggestion: SnippetSuggestion) {
        // 칩 확인 중의 누름은 받지 않는다(v1.6.0) — 첫 누름의 결론이 나면 후보가 다시 선다
        guard !cursorCheck.isBusy, let viewState, viewState.snippetSuggestion == suggestion else { return }
        viewState.snippetSuggestion = nil  // 애니메이션 중 재탭 차단
        // U7 — 후보 패널이 열린 채 칩을 짧게 탭하면 첫 후보(= 칩)를 넣고 패널을 닫는다. 날짜 칩이 낡아 넣지 않을 때도
        // 목록이 같은 낡은 값이므로 함께 닫는다
        closeSnippetCandidatesPanel()
        // ★ 날짜·시간 칩 — 탭하는 순간 **표시 단위(분/일)가 바뀌었으면 넣지 않고 칩을 갱신한다**
        //   (PDR `date-snippet-pack.md` 7-2절). 「보여 준 값 = 넣는 값」을 지키려면 몰래 새 값을 넣지 않고
        //   새 칩을 다시 보여 줘 사용자가 다시 누르게 한다. 문구·성경 칩은 계산 시각이 없어 여기를 지나친다.
        if suggestion.isStale(at: Date(), calendar: dateSnippetCalendar) {
            updateSuggestionBar()
            return
        }
        playToolbarHaptic()
        // 칩 확인(v1.6.0) — 단축어를 통째로 지우므로 커서로 확인한 뒤 넣는다
        replaceAfterCursorCheck(.snippet(suggestion)) { [weak self] in self?.insertSnippetChip(suggestion) }
    }

    /// 칩 확인 뒤 넣기 — 기다리는 사이 분이 바뀌었을 수 있어 날짜·시간 칩은 넣기 직전에 낡았는지 다시 본다(6절)
    private func insertSnippetChip(_ suggestion: SnippetSuggestion) {
        if suggestion.isStale(at: Date(), calendar: dateSnippetCalendar) {
            updateSuggestionBar()
            return
        }
        let revision = inputController?.documentRevision
        // 거절(꼬리 어긋남·K1 삽입 뒤 보류·K4 선택 영역) — 문서는 그대로다. 사용자 편집이 아니므로 억제·숨김을 풀지 않고 후보만 다시 낸다
        //   (후보 행 탭과 같은 처리). 예전에는 거절돼도 `finishSnippetInsertion`(사용자 편집 취급)을 탔다
        guard inputController?.insertSnippet(suggestion) == true else {
            updateSuggestionBar()
            return
        }
        finishSnippetInsertion(since: revision)
    }

    /// 채움글 삽입 뒤 처리 — 칩 탭(`handleSnippetTap`)과 후보 행 탭(`handleSnippetCandidateTap`, U7)이 **같이** 쓴다.
    /// 둘이 갈리면 한쪽만 자동 대문자·추천단어 재개·이모지 칩 숨김 해제가 어긋난다.
    private func finishSnippetInsertion(since revision: Int?) {
        refreshLayout()  // 삽입으로 꼬리가 바뀌면 자동 대문자 시프트가 바뀔 수 있다
        suppressesWordSuggestionsAfterCursorMove = false
        releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
        updateSuggestionBar(userEdited: true)
    }

    // MARK: - 겹치는 채움글 후보 패널 (U7 — PDR external-snippet-packs 10-6, 지시서 external-snippet-packs-u7-plan ③)
    //
    // 판정은 전부 KeyboardCore `SnippetCandidateGate`에 있다(익스텐션 타깃은 `swift test`가 닿지 않는다) — 여기는 배선만.
    // 후보 수·출처·본문은 사용자 유래다 — 화면에 싣기만 하고 로그·분석·크래시 키 어디에도 넣지 않는다(10-6 ⑧).
    // 전체 접근과 무관하다(계산·삽입 모두 권한 없이 동작, 진동만 기존 `playToolbarHaptic`의 FA 게이트).

    /// 패널을 연 구간(꼬리 원문) — 열려 있는 동안만 값이 있다. 패널 유지·행 탭 판정의 기준이다
    private var snippetCandidatesPanelTrigger: String?

    /// 칩을 450ms 눌렀을 때 무장해도 되나 — 칩이 동기로 묻는다(`onSnippetArm`). **누른 칩**과 **지금 칩**을 함께 넘긴다.
    /// 무장 피드백(소리·진동)은 칩이 `onKeyPress`로 낸다 — 여기서 따로 내지 않는다(두 번 난다).
    private func canArmSnippetChip(_ pressed: SnippetSuggestion) -> Bool {
        guard let viewState, let inputController else { return false }
        return SnippetCandidateGate.canArm(
            pressed: pressed, current: viewState.snippetSuggestion, tail: inputController.textTail)
    }

    /// 칩이 **무장하는 순간**(R49 — 손가락은 아직 칩 위, 연 뒤 손을 떼면 아무 일 없음)·VoiceOver 「다른 후보 보기」 —
    /// 후보 목록을 **한 번** 계산해 자판 자리에 연다. 툴바(칩)는 그대로 두고 자판 자리만 바꾸므로 진행 중인 칩 누름이 이어진다.
    /// VoiceOver 동작은 무장을 거치지 않으므로 무장과 같은 판정을 **다시** 본다. 후보가 2개 미만이면 열지 않는다(AC-42).
    private func openSnippetCandidatesPanel(pressed: SnippetSuggestion) {
        guard let viewState, let inputController, let snippetMatcher else { return }
        let tail = inputController.textTail
        guard SnippetCandidateGate.canArm(pressed: pressed, current: viewState.snippetSuggestion, tail: tail) else { return }
        let candidates = snippetMatcher.candidates(
            forTail: tail, isSecureTextEntry: isSecureField,
            tailIsTruncated: inputController.textTailIsTruncated)   // 칩(`updateSuggestionBar`)과 같은 단어 경계 판정
        guard SnippetCandidateGate.canOpen(candidateCount: candidates.count), let first = candidates.first else { return }
        // 패널은 한 번에 하나 — 다른 패널을 닫고 연다(`openBibleSearchPanel` 선례)
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        if viewState.showsClipboardPanel { viewState.showsClipboardPanel = false }
        if viewState.showsBibleSearchPanel { closeBibleSearchPanel() }
        closeEmojiAlternativesPanel()
        closeSnippetSearchPanel()
        snippetCandidatesPanelTrigger = first.suggestion.trigger
        // 열린 채 칩을 다시 길게 누를 수 있다(칩은 툴바에 그대로) — 같은 값 대입도 통지되므로 바뀐 것만 싣는다
        if viewState.snippetCandidates != candidates { viewState.snippetCandidates = candidates }
        if !viewState.showsSnippetCandidatesPanel { viewState.showsSnippetCandidatesPanel = true }
        updateSuggestionBar()
    }

    /// 후보 패널을 닫고 목록을 버린다 — 정리 지점 어디서 불러도 된다(이미 닫혀 있으면 아무 통지도 내지 않는다)
    private func closeSnippetCandidatesPanel() {
        snippetCandidatesPanelTrigger = nil
        guard let viewState else { return }
        if viewState.showsSnippetCandidatesPanel { viewState.showsSnippetCandidatesPanel = false }
        if !viewState.snippetCandidates.isEmpty { viewState.snippetCandidates = [] }
    }

    /// 패널 「돌아가기」 — 패널만 닫는다(칩은 그대로). 다른 패널의 닫기 막대와 같이 진동 1회
    private func handleSnippetCandidatesClose() {
        playToolbarHaptic()
        closeSnippetCandidatesPanel()
        updateSuggestionBar()
    }

    /// 후보 행 탭 — **기존 채움글 삽입 경로**(`insertSnippet`) 그대로. 가드는 패널 상태(열림 + 패널 trigger + 지금 목록 + 꼬리 정합) —
    /// 둘째 이후 행은 칩과 같은 값이 아니라서 칩 탭의 동일성 가드를 쓸 수 없다. 더블탭 둘째 탭은 첫 탭이 패널을 닫아 걸린다(AC-41).
    private func handleSnippetCandidateTap(_ candidate: SnippetCandidate) {
        // 닫힌 패널에 늦게 온 탭(더블탭 둘째 탭)·칩 확인 중의 누름 — 아무것도 하지 않는다
        guard !cursorCheck.isBusy, let viewState, let inputController, viewState.showsSnippetCandidatesPanel else { return }
        guard SnippetCandidateGate.acceptsRowTap(
            candidate, panelTrigger: snippetCandidatesPanelTrigger,
            panelCandidates: viewState.snippetCandidates, tail: inputController.textTail
        ) else {
            // 열려 있는데 꼬리가 어긋났다(호스트가 알림 없이 문서를 바꿈) — 문서는 건드리지 않고, 눌러도 안 되는 목록을 남기지 않는다
            closeSnippetCandidatesPanel()
            updateSuggestionBar()
            return
        }
        let suggestion = candidate.suggestion
        // 날짜·시간 후보 — 칩 탭과 같은 규칙: 표시 단위가 바뀌었으면 넣지 않고 패널을 닫고 칩을 갱신한다
        if suggestion.isStale(at: Date(), calendar: dateSnippetCalendar) {
            closeSnippetCandidatesPanel()
            updateSuggestionBar()
            return
        }
        playToolbarHaptic()
        closeSnippetCandidatesPanel()
        // 칩 확인(v1.6.0) — 칩과 같다. 꼬리 정합 실패(AC-41)면 문서는 그대로 두고 후보를 다시 낸다(사용자 편집이 아니므로 억제·숨김을 풀지 않는다)
        replaceAfterCursorCheck(.snippet(suggestion)) { [weak self] in self?.insertSnippetChip(suggestion) }
    }

    // MARK: - 채움글 찾기 (v1.6.0 — PDR snippet-search-tool)
    //
    // 판정은 KeyboardCore `SnippetSearchGate`에 있다 — 여기는 배선만. 찾기는 도구를 누른 그때 한 번뿐이고(글자를 칠 때 찾지 않는다),
    // 찾은 말·목록·넣은 글은 사용자 유래라 화면에만 싣는다(저장·로그·분석 금지). 전체 접근과 무관하다(진동만 FA 게이트).

    /// 도구 탭 — 진동은 `handleToolTap`이 냈다. 조합을 확정한 **뒤**의 꼬리로 찾는다(천지인 미확정·나랏글 보류 자음까지 들어간 글)
    private func handleSnippetSearchToolTap() {
        guard let viewState, let inputController else { return }
        // 비밀번호 칸이면 선택 영역이 있는지도 보지 않는다
        let secure = isSecureField
        inputController.commitComposition()
        let action = SnippetSearchGate.toolTap(
            panel: viewState.snippetSearchPanel, isSecureTextEntry: secure,
            isSnippetsEnabled: settings.snippetsEnabled, catalog: snippetSearchCatalog, tail: inputController.textTail,
            tailIsTruncated: inputController.textTailIsTruncated, hasSelectedText: !secure && inputController.hasSelectedText,
            isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion)
        switch action {
        case .none: break
        case .closePanel: closeSnippetSearchPanel()
        case .open(let panel): openSnippetSearchPanel(panel)
        }
        updateSuggestionBar()
    }

    /// 다른 다섯 판을 닫고 연다. 판이 자판을 대신해도 VoiceOver 초점은 누른 도구에 남으므로 개수나 안내를 한 번 읽는다
    private func openSnippetSearchPanel(_ panel: SnippetSearchPanel) {
        guard let viewState else { return }
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        if viewState.showsClipboardPanel { viewState.showsClipboardPanel = false }
        if viewState.showsBibleSearchPanel { closeBibleSearchPanel() }
        closeSnippetCandidatesPanel()
        closeEmojiAlternativesPanel()
        viewState.snippetSearchPanel = panel
        UIAccessibility.post(notification: .announcement, argument: panel.announcement)
        startSnippetWordCount(panel)
    }

    /// 목록 판이면 낱말 수를 센다(PDR `snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩' 다른 것 3) — 주 스레드 밖에서,
    /// 다 세면 칩을 **한 번에** 끼운다. 판은 지금처럼 바로 열려 있다. 안내 판·훑어보기면 앞 세기만 버린다.
    /// 찾는 말과 수는 화면에만 싣는다(저장·로그·분석 금지)
    private func startSnippetWordCount(_ panel: SnippetSearchPanel) {
        guard let first = panel.firstResult, let inputController else {
            snippetWordCounter.cancel()
            return
        }
        snippetWordCounter.start(
            tail: inputController.textTail, isTruncated: inputController.textTailIsTruncated, first: first, catalog: panel.catalog,
            currentPanel: { [weak self] in self?.viewState?.snippetSearchPanel },
            deliver: { [weak self] choices in
                guard let viewState = self?.viewState, let current = viewState.snippetSearchPanel else { return }
                viewState.snippetSearchPanel = current.withWordChoices(choices)
            })
    }

    /// 판을 닫고 찾은 말·목록을 버린다 — 정리 지점 어디서 불러도 된다(이미 닫혀 있으면 통지 없음)
    private func closeSnippetSearchPanel() {
        snippetWordCounter.cancel()   // 세는 중이면 멈추고, 늦게 온 수는 버린다
        guard let viewState, viewState.snippetSearchPanel != nil else { return }
        viewState.snippetSearchPanel = nil
    }

    private func handleSnippetSearchClose() {
        playToolbarHaptic()
        closeSnippetSearchPanel()
        updateSuggestionBar()
    }

    /// 줄 탭 — 두 번 누르면 첫 탭이 판을 닫아 둘째는 `.none`이다. 거절(꼬리 어긋남 등)이면 문서는 그대로 두고 판만 닫는다.
    /// 앞쪽 낱말 칩의 줄은 지우지 않고 앞에 띄어쓰기 하나를 더해 넣는다(2026-12-22 — 구절 찾기와 같다)
    private func handleSnippetSearchRowTap(_ id: SnippetSearchItemID) {
        guard !cursorCheck.isBusy, let viewState, let inputController else { return }   // 칩 확인 중의 누름은 받지 않는다
        guard acceptsSearchPanelInput(.tap, fold: viewState.snippetSearchPanel?.wordChoices?.fold) else { return }   // 펼치고 접은 직후
        let insertion = SnippetSearchGate.rowTap(
            id, panel: viewState.snippetSearchPanel, tail: inputController.textTail,
            hasSelectedText: !isSecureField && inputController.hasSelectedText,
            isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion)
        guard insertion != .none else {
            // 앞쪽 낱말이 선택 영역·보류로 거절됐으면 후보 줄 갱신이 판을 닫고 후보를 다시 낸다(`SnippetSearchGate.keepsOpen`)
            if viewState.snippetSearchPanel != nil { updateSuggestionBar() }
            return
        }
        playToolbarHaptic()
        closeSnippetSearchPanel()
        let commit: () -> Void = { [weak self] in
            guard let self, let inputController = self.inputController else { return }
            let revision = inputController.documentRevision
            guard inputController.insertSearched(insertion) else {
                self.updateSuggestionBar()
                return
            }
            self.finishSnippetInsertion(since: revision)
        }
        // 칩 확인(v1.6.0) — 지우는 줄만(처음 찾은 말·마지막 낱말). 훑어보기·앞쪽 낱말 줄은 지우지 않아 바로 넣는다
        if case .replace(let suggestion) = insertion {
            replaceAfterCursorCheck(.snippet(suggestion), commit: commit)
        } else {
            commit()
        }
    }

    private func handleSnippetSearchSelect(_ scope: SnippetSearchScope, input: SearchPanelInput) {
        guard let viewState, let panel = viewState.snippetSearchPanel,
              acceptsSearchPanelInput(input, fold: panel.wordChoices?.fold) else { return }
        playToolbarHaptic()
        viewState.snippetSearchPanel = panel.selecting(scope)
    }

    /// 낱말 칩 일 — 구절 찾기 판과 한 벌(`handleBibleWordAction`). 고르면 그 낱말의 목록으로 바꿔 끼우고 접는다(종류는 '전체').
    /// 따로 읽지 않는다 — VoiceOver는 조절 가능한 요소 '찾을 말'의 값이 바뀐 것을 읽는다
    private func handleSnippetSearchWordAction(_ action: SearchWordAction) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let viewState, let current = viewState.snippetSearchPanel,
              SearchWordFold.accepts(action.input, fold: current.wordChoices?.fold, at: now),
              let panel = current.applyingWordAction(action, at: now) else { return }
        playToolbarHaptic()
        viewState.snippetSearchPanel = panel
    }

    // MARK: - 이모지 칩 고르는 패널 (v1.5.0 — PDR emoji-chip-alternatives)
    //
    // 판정은 KeyboardCore `EmojiAlternativesGate`에 있다 — 여기는 배선만. 묶음은 칩을 뽑은 그 묶음이고(새 데이터 없음),
    // 고른 값은 기록·저장하지 않는다(최근 사용 이모지는 칩 탭과 같이 남긴다). 전체 접근과 무관하다(진동만 FA 게이트).

    /// 이모지 칩을 450ms 눌렀을 때 무장해도 되나 — 칩이 동기로 묻는다. 피드백은 칩이 `onKeyPress`로 낸다
    private func canArmEmojiChip(_ pressed: WordSuggestionCandidate) -> Bool {
        guard let viewState, let inputController else { return false }
        return EmojiAlternativesGate.canArm(
            pressed: pressed, current: viewState.wordSuggestions, currentWord: inputController.currentWord)
    }

    /// 무장 순간·VoiceOver 「다른 이모지 고르기」 — 묶음을 **한 번** 조회해 자판 자리에 연다. 툴바(칩)는 그대로 둬 진행 중인 누름이 이어진다.
    /// VoiceOver 동작은 무장을 거치지 않으므로 같은 판정을 **다시** 본다
    private func openEmojiAlternativesPanel(pressed: WordSuggestionCandidate) {
        // 칩 확인 중이면 판을 열기 전에 끝낸다(v1.6.0, 4-4절 '판 열기') — 결론이 문서를 바꿨으면 아래 판정이 새 칩으로 다시 본다
        cursorCheck.finishEarly()
        guard let viewState, let inputController, !isSecureField,
              EmojiAlternativesGate.canArm(
                pressed: pressed, current: viewState.wordSuggestions, currentWord: inputController.currentWord),
              let panel = EmojiAlternativesGate.panel(
                pressed: pressed, bundle: Self.emojiCandidateResolver.candidates(for: pressed.sourceWord))
        else { return }
        // 패널은 한 번에 하나
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        if viewState.showsClipboardPanel { viewState.showsClipboardPanel = false }
        if viewState.showsBibleSearchPanel { closeBibleSearchPanel() }
        closeSnippetCandidatesPanel()
        closeSnippetSearchPanel()
        if viewState.emojiAlternatives != panel { viewState.emojiAlternatives = panel }
    }

    /// 고르는 패널을 닫는다 — 정리 지점 어디서 불러도 된다(이미 닫혀 있으면 통지 없음)
    private func closeEmojiAlternativesPanel() {
        guard let viewState, viewState.emojiAlternatives != nil else { return }
        viewState.emojiAlternatives = nil
    }

    /// 패널 「돌아가기」 — 패널만 닫는다(칩은 그대로)
    private func handleEmojiAlternativesClose() {
        playToolbarHaptic()
        closeEmojiAlternativesPanel()
        updateSuggestionBar()
    }

    /// 칸 탭 — 칩 탭과 같은 경로(`replaceCurrentWord`, 학습 안 함, 넣은 뒤 이모지 칩 숨김). 누른 칩 모양대로 넣는다(결정 3).
    /// 더블탭 둘째 탭은 첫 탭이 패널을 닫아 걸린다. 꼬리가 어긋났으면 문서는 그대로 두고 패널만 닫는다
    private func handleEmojiAlternativeTap(_ emoji: String) {
        guard !cursorCheck.isBusy, let viewState, let inputController, let panel = viewState.emojiAlternatives else { return }
        closeEmojiAlternativesPanel()
        guard EmojiAlternativesGate.acceptsCellTap(emoji, panel: panel, currentWord: inputController.currentWord) else {
            updateSuggestionBar()
            return
        }
        playToolbarHaptic()
        let chosen = panel.candidate(for: emoji)
        // 칩 확인(v1.6.0) — 낱말을 통째로 지우므로 커서로 확인한 뒤 바꾼다
        replaceAfterCursorCheck(.emoji(sourceWord: chosen.sourceWord, text: chosen.insertionText)) { [weak self] in
            self?.replaceWordWithEmoji(chosen, emoji: emoji)
        }
    }

    /// 이모지 칩·고르는 판의 넣기 — 확인 뒤에 부른다. 꼬리가 어긋났으면 문서는 그대로 두고 후보만 다시 낸다
    private func replaceWordWithEmoji(_ candidate: WordSuggestionCandidate, emoji: String) {
        guard let inputController,
              inputController.replaceCurrentWord(candidate.sourceWord, with: candidate.insertionText) else {
            updateSuggestionBar()
            return
        }
        recordRecentEmoji(emoji)
        Self.emojiChipState.emojiChipTapped()
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false
        updateSuggestionBar(userEdited: true)
    }

    // MARK: - 클립보드 읽기 (PDR verification-code-paste · clipboard-history)

    /// 키보드 등장 시 1회 클립보드를 읽는다 — 인증번호·텍스트 칩(값 그대로 표시, 사용자 결정
    /// 2026-09-01)과 클립보드 기록이 **같은 읽기를 공유**한다. 세 스위치가 모두 꺼져 있거나,
    /// FA가 없거나, secure 필드거나, 이 changeCount를 이미 소비·기록했으면 읽지 않는다
    /// (최소 접근). 주기 폴링이 아니고, 읽은 내용은 칩 표시·삽입·App Group 기록 외로
    /// 나가지 않는다. iOS가 첫 회 붙여넣기 확인을 띄울 수 있으며 이는 수용된 트레이드오프다.
    /// (탭 시에만 읽는 이전 방식은 detectPatterns 콜백의 @MainActor 격리 상속 크래시
    /// 이력이 있다 — 지금은 전부 메인 스레드 동기 경로라 해당 문제 자체가 없다.)
    ///
    /// ★ 2026-09-29 수정(검증자 발견, 출시 차단): 예전에는 `string`을 스위치 게이트보다 **먼저** 불러
    /// 셋 다 꺼도·이미 소비·기록했어도 등장마다 내용을 읽었다(`4e4fe5a`부터). 지금은 판정과 읽는 순서를
    /// `PasteboardProbe`(KeyboardCore)가 쥐고, **`string`은 그 `read`에 넘기는 클로저 안에서만** 부른다 —
    /// 여기서 `pasteboard.string`을 직접 부르지 마라(스파이 테스트가 닿지 않는다).
    private func probePasteboard(isRetry: Bool = false) {
        defer { updateSuggestionBar() }
        pasteSuggestion = nil
        probedPasteboardConsumption = nil     // 칩과 함께 지운다 (위 불변식)
        // 재시도는 **등장이 아니다** — 그 사이 사용자가 키를 눌렀으면 억제를 유지한다
        if !isRetry { pasteChipSuppressedByTyping = false }   // 등장마다 다시 띄운다
        guard hasFullAccess, !isSecureField else { return }
        let pasteboard = UIPasteboard.general
        let changeCount = pasteboard.changeCount   // 정수 — 내용을 가져오지 않는다
        seenPasteboardChangeCount = changeCount
        // 저장해 둔 소비 기록은 번호가 달라도 남긴다 — 같은 글이 새 번호로 다시 올 수 있다(아래 지문 비교).
        // 번호가 줄었으면(재부팅) 번호만 버린다(2026-11-25)
        Self.pasteboardConsumption = PasteboardProbe.reconciled(
            Self.pasteboardConsumption, changeCount: changeCount)
        // 스위치 셋(인증번호·텍스트 제안, 기록) 중 필요한 것이 있을 때만 읽는다 — 칩으로 어느 쪽이 뜰지는
        // `PasteSuggestion.make`가 정한다(인증번호 우선, 그 다음 일반 텍스트).
        let plan = PasteboardProbe.plan(
            codeSuggestionsEnabled: settings.verificationCodeSuggestionsEnabled,
            pasteSuggestionsEnabled: settings.pasteSuggestionEnabled,
            historyEnabled: settings.clipboardHistoryEnabled,
            changeCount: changeCount,
            consumedChangeCount: Self.pasteboardConsumption?.changeCount,
            recordedChangeCount: Self.recordedPasteboardChangeCount)
        // 알려진 한계: 다른 기기에서 복사 직후(Universal Clipboard)에는 이 동기 읽기가
        // 전송 완료까지 지연될 수 있다 — PDR 개정 섹션·실기 체크리스트 항목.
        //
        // **게이트 → `hasStrings` → `string`** — 게이트가 닫히면 클립보드를 건드리지 않고, `hasStrings`(확인 창 없음)가
        // 참일 때만 `string`으로 실제 읽기를 한 번 한다(최소 접근). 순서는 `PasteboardProbe.read`가 지킨다.
        let probed = PasteboardProbe.read(plan,
                                          hasStrings: { pasteboard.hasStrings },
                                          readString: { pasteboard.string })
        // ★ **읽기가 빈손으로 돌아오면 짧게 다시 시도한다** (2026-09-15 실기 확인)
        //
        // 앱을 옮겨 온 직후에는 익스텐션이 `changeCount`는 최신으로 받는데 **내용은 아직 못 받는다**
        // — 실기 트레이스 `cc=17193 hasStrings=false stringIsNil=true`. 게이트는 통과하는데 읽을 게
        // 없어서 칩이 안 뜨고, 읽기 지점이 등장 1회뿐이라 **영영 다시 읽지 않았다.** 같은 앱에서
        // 잘 뜨던 이유도 같다(이미 붙어 있어 내용이 바로 온다).
        //
        // `hasStrings`는 **확인 창을 띄우지 않는다** — 내용이 올 때까지의 재시도는 조용하고,
        // `string`은 실제로 내용이 생긴 그 한 번에만 불린다.
        // 재시도도 같은 게이트를 지난다 — 원하는 게 없으면 재시도하지 않는다.
        if plan.retries(afterReading: probed) { scheduleProbeRetry() }
        guard let text = probed else { return }
        if plan.needsSuggestion {
            let fingerprint = PasteboardFingerprint.make(text, key: Self.pasteboardFingerprintKey)
            if let resent = PasteboardProbe.resentConsumption(
                Self.pasteboardConsumption, changeCount: changeCount, fingerprint: fingerprint) {
                // ✕·탭으로 이미 소비한 글이 새 번호로 다시 왔다(유니버설 클립보드, 2026-11-25 실측) — 칩을 띄우지 않고
                // 번호만 옮긴다. 다음 등장은 번호가 같아 읽지도 않는다(맥 알림도 없다)
                Self.pasteboardConsumption = resent
            } else {
                pasteSuggestion = PasteSuggestion.make(
                    from: text,
                    allowsCode: settings.verificationCodeSuggestionsEnabled,
                    allowsText: settings.pasteSuggestionEnabled)
                probedPasteboardConsumption = PasteboardConsumption(changeCount: changeCount, fingerprint: fingerprint)
            }
        }
        if plan.needsHistory {
            recordClipboardHistory(text)
            Self.recordedPasteboardChangeCount = changeCount
        }
    }

    /// 빈손으로 끝난 읽기를 **정해진 횟수만** 다시 시도한다 (위 `pasteboardRetryDelays` 주석 참조).
    private func scheduleProbeRetry() {
        guard pasteboardRetryCount < Self.pasteboardRetryDelays.count else { return }
        let delay = Self.pasteboardRetryDelays[pasteboardRetryCount]
        // 회차 번호는 임시 계측(`PasteProbeTrace`)만 읽던 값이라 계측과 함께 지웠다 —
        // 회차는 위 `guard`의 횟수 제한(최대 4회)으로만 쓰인다.
        pasteboardRetryCount += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isViewLoaded, self.view.window != nil else { return }
            self.probePasteboard(isRetry: true)
        }
    }

    /// 기록 갱신 — 실제로 바뀐 경우에만 App Group에 쓴다 (FA 없으면 쓰기가 조용히 실패하지만
    /// 클립보드 기능 자체가 FA 뒤에 있어 여기 도달하지 않는다). 유일한 기록 쓰기 지점.
    private func recordClipboardHistory(_ text: String) {
        guard clipboardHistoryEnabledNow() else { return }
        var history = clipboardHistoryRepository.load()
        guard history.record(text) else { return }
        clipboardHistoryRepository.save(history)
    }

    /// iPad 병렬 사용(Split View 등)에서는 키보드가 떠 있는 채로 설정 앱이 기록을 끄고 비울 수
    /// 있다 — viewWillAppear가 안 와서 stale `settings`로 다시 쓰면 "끄면 삭제"가 깨진다.
    /// 학습 단어의 토큰 재확인과 같은 방어 — 쓰기·패널 열기 직전에만 재확인 (핫패스 아님).
    private func clipboardHistoryEnabledNow() -> Bool {
        let latest = settingsRepository.load().clipboardHistoryEnabled
        if latest != settings.clipboardHistoryEnabled {
            settings.clipboardHistoryEnabled = latest
            viewState?.clipboardHistoryEnabled = latest
        }
        return latest
    }

    /// 칩 탭 — 이미 만들어 둔 값을 넣는다. **프로브했던** 클립보드만 소비 처리한다.
    ///
    /// **넣는 것은 `insertText`다** — 칩에 보인 미리보기가 아니라 원문 전체(인증번호면 번호만).
    /// 소비 기록이 타입 변수라 **탭해서 쓴 클립보드는 다음 등장에도 다시 제안되지 않는다**
    /// (2026-09-15 이전에는 인스턴스 변수라 이미 쓴 번호가 또 떴다 —
    ///  `paste-chip-plan.md:488` 수용 기준 3번이 약속한 동작이 실제로는 깨져 있었다).
    ///
    /// ## ★ 지금 툴바에 **떠 있는 칩만** 받는다 (2026-09-15 수정)
    ///
    /// 없으면 **아무 것도 하지 않는다 — 소비도 쓰지 않는다.** `handleSnippetTap`과 같은 가드인데
    /// 여기만 빠져 있었고, 그래서 "다른 앱에서 복사하고 돌아오면 칩이 영영 안 뜬다"가 났다.
    ///
    /// 경로: 탭 콜백은 `DispatchQueue.main.async`로 한 박자 미뤄진다(조립 지점). 그 사이
    /// `viewWillDisappear`가 칩(`pasteSuggestion`)만 지우고 `probedPasteboardConsumption`은
    /// 남겨 두었으므로, 뒤늦게 도착한 탭이 **붙여넣지도 않은 채** 그 클립보드를 소비했다.
    /// 소비 기록이 타입 변수라 그 한 번이 프로세스 수명 내내 모든 앱에서 칩을 막았다 —
    /// **익스텐션 프로세스는 앱을 옮겨도 죽지 않는다**(실측 2026-09-15: 홈 제스처 전후 pid 동일,
    /// VC만 재생성). 사용자에게는 누른 적 없는데 안 뜬다로만 보인다(붙여넣기가 없으니 흔적도 없다).
    private func handlePasteboardCodeTap() {
        // 칩 확인 중에는 문서에 쓰는 누름을 받지 않는다(v1.6.0 — 커서가 한 칸 왼쪽에 있을 수 있다)
        guard !cursorCheck.isBusy, let paste = pasteSuggestion, viewState?.pasteSuggestion == paste else { return }
        playToolbarHaptic()
        Self.pasteboardConsumption = probedPasteboardConsumption
        let revision = inputController?.documentRevision
        inputController?.insertProvidedText(paste.insertText)
        pasteSuggestion = nil
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false
        releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
        updateSuggestionBar(userEdited: true)
    }

    /// 추천단어 줄 탭 — 단어 칩은 지금처럼 `completeWord`, 이모지 칩(v1.3.0 ⑤)은 치던 단어를 지우고
    /// `🚗 자동차`(혼합) 또는 `🚗`(전용)를 넣는다(PDR emoji-word-suggestion 1-2절, Q3·Q4).
    ///
    /// 이모지 칩은 **지금 툴바에 떠 있는 칩만 받는다** — 채움글 칩과 같은 2중 방어의 첫 층이다(탭 콜백은 한 박자
    /// 미뤄 도착하고, 그 사이 첫 탭이 칩을 숨겼으면 두 번째 탭은 버린다). 둘째 층은 `replaceCurrentWord`의 꼬리
    /// 정합 검사다. 탭한 뒤에는 문서 글자가 바뀐 입력이 올 때까지 이모지 칩을 전부 숨긴다(Q10·D17 — 단어 칸은 원래 개수, D3).
    private func handleWordTap(_ candidate: WordSuggestionCandidate) {
        // 칩 확인 중의 누름은 받지 않는다(v1.6.0) — 첫 누름의 결론이 나면 후보가 다시 선다
        guard !cursorCheck.isBusy else { return }
        if let typedRun = candidate.typedRun {
            // B5 C5·C6 — 지금 떠 있는 칩 ∧ 게이트 재판정 ∧ 꼬리 run == 표시 당시 run일 때만. 아니면 문서를 건드리지 않고 후보만 다시.
            // 학습하지 않는다(C2 — `completeLatinWord`는 학습 콜백을 부르지 않는다)
            guard inputController != nil, viewState?.wordSuggestions.contains(candidate) == true,
                  englishSuggestionsAllowedNow(secure: isSecureField)
            else {
                updateSuggestionBar()
                return
            }
            // 칩 확인(v1.6.0) — 겹친 앞부분을 뺀 뒤에도 지울 글자가 남을 때만 확인한다(보통 없다)
            replaceAfterCursorCheck(.latinWord(candidate.insertionText, typedRun: typedRun)) { [weak self] in
                guard let self, let inputController = self.inputController else { return }
                let revision = inputController.documentRevision
                guard inputController.completeLatinWord(candidate.insertionText, expectingRun: typedRun) else {
                    self.updateSuggestionBar()
                    return
                }
                self.playToolbarHaptic()
                self.releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
                self.finishWordTap()
            }
        } else if candidate.emoji != nil {
            guard inputController != nil, viewState?.wordSuggestions.contains(candidate) == true,
                  let emoji = candidate.emoji else { return }
            playToolbarHaptic()
            // v1.5.0 — 고르는 패널이 열린 채 칩을 짧게 탭하면 칩의 이모지를 넣고 패널을 닫는다(채움글 칩 U7과 같다)
            closeEmojiAlternativesPanel()
            // 칩 확인(v1.6.0) — 낱말을 통째로 지우므로 커서로 확인한 뒤 바꾼다. 꼬리가 어긋났으면(호스트가 문서를 바꿈)
            // 문서를 건드리지 않고 후보만 다시 낸다 — 채움글 칩과 같다
            replaceAfterCursorCheck(.emoji(sourceWord: candidate.sourceWord, text: candidate.insertionText)) { [weak self] in
                self?.replaceWordWithEmoji(candidate, emoji: emoji)
            }
        } else {
            // v1.6.0 — 표시 때의 낱말을 들고 간다. 칩과 글자 키를 함께 눌러 글자가 먼저 들어갔으면 낱말이 바뀌어 넣지 않고
            // 후보만 다시 낸다(영어 추천과 같다). 후보 줄(`WordSuggestionCandidate.row`)은 늘 싣는다 — 없으면 같은 길로 거절
            guard let hangulRun = candidate.hangulRun else {
                updateSuggestionBar()
                return
            }
            playToolbarHaptic()
            // 칩 확인(v1.6.0) — 겹친 앞부분을 뺀 뒤에도 지울 글자가 남을 때만 확인한다(조합 중이면 한 글자가 남을 수 있다)
            replaceAfterCursorCheck(.word(candidate.insertionText, typedRun: hangulRun)) { [weak self] in
                guard let self else { return }
                let revision = self.inputController?.documentRevision
                // K4 — 선택 영역이 있거나 낱말이 바뀌었으면 거절된다(문서 무변경). 이모지 칩과 같이 후보만 다시 낸다
                guard self.inputController?.completeWord(candidate.insertionText, expectingRun: hangulRun) == true else {
                    self.updateSuggestionBar()
                    return
                }
                self.releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
                self.finishWordTap()
            }
        }
    }

    /// 추천단어·영어 추천을 넣은 뒤 — 자동 대문자, 추천 재개, 후보 갱신
    private func finishWordTap() {
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false
        updateSuggestionBar(userEdited: true)
    }

    // MARK: - 툴바 도구 (PDR toolbar-tools)

    /// 설정(disabledTools)과 입력란·화면 조건으로 거른 도구 목록을 뷰에 반영한다(전체 접근은 2026-12-09부터 보지 않는다).
    ///
    /// ## ★ `.bibleSearch`도 `disabledTools`로 넣고 뺀다 (2026-12-08 — 기본 꺼짐)
    ///
    /// 툴바에 두면 **기능이 꺼져 있어도 칸이 늘 있고**(비밀번호 칸에서만 접힌다), 개수가 있으면 배지, 없으면 아이콘으로 그린다.
    /// 누르면 결과 판·단어 없음 판, 기능이 꺼져 있으면 꺼짐 판이 열린다(`handleBibleBadgeTap`, PDR `bible-tool-always-visible.md`).
    /// 예전에는 0건이면 칸을 없앴고(`bible-badge-tool-order.md`), 2026-12-07까지는 채움글 > 성경 스위치가 칸을 정했다.
    private func updateVisibleTools() {
        guard let viewState else { return }
        // 사용자가 정한 칸 배치(페이지마다 6칸 고정 — 빈칸 포함) → 설정·권한 필터로 숨는 도구는 칸을 접어 당김
        //
        // 식은 `KeyboardSettings.toolPages`(= 고정 칸 `effectiveToolSlots`에서 숨은 도구 접기, 도구 없는 페이지 건너뜀)에 있다 —
        // 합성 게이트와 **같은 이유**로 도메인에 둔다(익스텐션 타깃은 `swift test`가 닿지 않는다).
        // 전체 접근은 보지 않는다 — 클립보드도 툴바에 두면 늘 보이고, 없으면 누를 때 안내 판(2026-12-09, `handleToolTap`)
        let pages = settings.toolPages(
            isSecureTextEntry: isSecureField,
            // 구절 찾기는 툴바에 두면 개수·기능 켜짐과 무관하게 칸이 있다(2026-12-07·08) — 개수는 뷰가 배지냐 아이콘이냐로만 쓴다
            // 한 손 키보드 도구는 이 화면이 한쪽 위치를 쓸 수 있을 때만(v1.5.0 14절 R1 — 아이폰 가로·플로팅에서는 숨김)
            keypadPositionAvailable: viewState.keypadPlacement.kind != .full
        )
        if viewState.toolPages != pages { viewState.toolPages = pages }
    }

    /// 툴바(도구·칩·후보·이모지) 탭 — 진동만 (사용자 요청 2026-09-02). 클릭음은 자판 키 전용.
    private func playToolbarHaptic() {
        guard settings.hapticEnabled, hasFullAccess else { return }
        hapticGenerator.impactOccurred(intensity: settings.clampedHapticIntensity)
        hapticGenerator.prepare()
    }

    private func handleToolTap(_ tool: ToolbarTool) {
        // ★ `.bibleSearch`는 여기로 오지 않는다 — 도구 행에서도 **배지 뷰**로 그려지고
        //   탭은 `handleBibleBadgeTap()`으로 간다(오른쪽 끝 고정일 때와 같은 경로).
        //   두 자리가 같은 뷰·같은 동작을 쓰는 것이 이 설계의 요점이다.
        // 칩 확인 중이면 시간이 지난 것처럼 끝내고 줄 선 키를 처리한 뒤 도구를 쓴다(v1.6.0, 4-4절).
        // 키보드 내리기는 내려가는 길(`viewWillDisappear`)이 칩을 버리고 끝낸다
        if tool != .dismiss { cursorCheck.finishEarly() }
        playToolbarHaptic()
        switch tool {
        case .dismiss:
            dismissKeyboard()
        case .clipboard:
            inputController?.commitComposition()
            // 성경 패널이 열려 있으면 먼저 닫는다 — 패널 분기에서 성경이 앞에 있어
            // 그냥 두면 클립보드를 켜도 성경 패널이 계속 보인다. U7 후보 패널은 그보다도 앞이라 같은 이유로 닫는다
            if viewState?.showsBibleSearchPanel == true { closeBibleSearchPanel() }
            closeSnippetCandidatesPanel()
            closeEmojiAlternativesPanel()
            closeSnippetSearchPanel()
            // 판정은 `ClipboardToolTap`(TadakDomain — 시험이 닿는다). 전체 접근이 없으면 기록 판 대신 안내 판(2026-12-09 사장님 결정)
            switch ClipboardToolTap.action(isPanelOpen: viewState?.showsClipboardPanel == true, hasFullAccess: hasFullAccess) {
            case .closePanel: viewState?.showsClipboardPanel = false
            case .openHistoryPanel: openClipboardPanel()
            case .openFullAccessPanel: openClipboardFullAccessPanel()
            }
            updateSuggestionBar()
        case .emoji:
            // v1.5.0 — 도구 자리에 배지(`[😊 20]`)가 떠 있었으면 '추천' 탭으로 연다(PDR emoji-tool-badge).
            //   목록은 배지와 같은 단어·같은 식으로 만든다 — 배지 20이면 탭도 20개다(아래 확정은 꼬리를 바꾸지 않는다).
            //   판이 열린 동안 바꾸지 않는다(게이트가 닫히면 `updateSuggestionBar`가 탭만 거둔다)
            let opensPanel = viewState?.showsEmojiPanel != true
            let recommended = opensPanel && viewState?.emojiBadgeCount != nil
                ? emojiToolRecommendations(
                    word: inputController?.currentWord ?? "", secure: isSecureField)
                : []
            // 도구 사용 = 조합 확정 (천지인 연타·pending 상태가 패널을 관통하지 않게)
            inputController?.commitComposition()
            if viewState?.showsBibleSearchPanel == true { closeBibleSearchPanel() }
            closeSnippetCandidatesPanel()   // U7 — 패널 분기 맨 앞이라 안 닫으면 이모지 판이 가려진다
            closeEmojiAlternativesPanel()   // v1.5.0 — 같은 이유
            closeSnippetSearchPanel()
            if viewState?.showsClipboardPanel == true { viewState?.showsClipboardPanel = false }
            if opensPanel, viewState?.recommendedEmojis != recommended { viewState?.recommendedEmojis = recommended }
            viewState?.showsEmojiPanel.toggle()
            updateSuggestionBar()
        case .snippetSearch:
            handleSnippetSearchToolTap()
        case .oneHanded:
            // 한 손 키보드 순환(v1.5.0 14절 R1·16절, 2026-12-22 개정) — 넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 끔, 아이폰 세로는 왼쪽 → 오른쪽 → 끔.
            // 화면 판정은 아이콘이 그린 것과 같은 `viewState.keypadPlacement.kind`를 넘긴다(아이콘 = 실제로 갈 곳).
            // 조합·연타를 끊지 않는다(애플 한 손 키보드 버튼과 같다 — R7). 배치·높이는 코디네이터의 `onChange`가 다시 건다
            keypadPositionCoordinator.advance(kind: viewState?.keypadPlacement.kind ?? keypadPlacement.kind, hasFullAccess: hasFullAccess)
        case .cursorLeft, .cursorRight:
            break  // UI가 onCursorMove로 보낸다
        case .bibleSearch:
            break  // UI가 onBibleBadgeTap으로 보낸다 (위 주석)
        }
    }

    /// - Parameter haptic: 툴바 ◀▶는 탭마다 진동, 스페이스 트랙패드 드래그는 연속 호출이라 없음
    private func handleCursorMove(_ offset: Int, haptic: Bool = true) {
        // 칩 확인 중이면 시간이 지난 것처럼 끝내고(오른쪽 옮기기까지 보낸 뒤) 옮긴다(v1.6.0, 4-4절)
        cursorCheck.finishEarly()
        if haptic { playToolbarHaptic() }
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        // 커서가 움직였다 — 조합·꼬리를 버린다. 이동 직후의 문서 문맥은 아직 이전 위치일 수
        // 있어 여기서 꼬리를 세우지 않는다(한 글자 어긋난 칩이 탭 시 문서를 훼손). 호스트가
        // 이어 보내는 textDidChange가 새 문맥으로 세운다.
        inputController?.syncWithDocument()
        suppressesWordSuggestionsAfterCursorMove = true
        updateSuggestionBar(documentContextKnown: false)
    }

    /// 이모지 도구 배지와 '추천' 탭이 함께 쓰는 목록 — 식은 KeyboardCore `EmojiToolBadge`, 게이트는 도메인 `allowsEmojiToolBadge`
    private func emojiToolRecommendations(word: String, secure: Bool) -> [String] {
        EmojiToolBadge.recommendations(
            for: word,
            isAllowed: settings.allowsEmojiToolBadge(isSecureTextEntry: secure),
            resolver: Self.emojiCandidateResolver)
    }

    private func handleEmojiTap(_ emoji: String) {
        guard !cursorCheck.isBusy else { return }   // 칩 확인 중에는 문서에 쓰는 누름을 받지 않는다(v1.6.0)
        playToolbarHaptic()
        let revision = inputController?.documentRevision
        inputController?.insertProvidedText(emoji)
        recordRecentEmoji(emoji)
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false
        releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
        updateSuggestionBar(userEdited: true)
    }

    /// 이모지 「최근 사용」에 기록한다 — 이모지 판 탭과 추천단어 줄 이모지 칩 탭이 같이 쓴다
    /// (PDR emoji-word-suggestion 5-3절·6-2절 — 칩이 `emoji`를 따로 들고 있어 삽입 문자열을 뜯지 않는다).
    private func recordRecentEmoji(_ emoji: String) {
        // ★ 기록은 **쓰기 직전에 설정을 다시 읽어** 판정한다(학습 단어의 토큰 재확인과 같은 방어) —
        //   아이패드 병렬 사용 중 설정 앱이 껐다면 옛 목록을 되살리지 않는다(PDR 3-2절).
        //   secure 입력란은 **입력은 그대로, 기록만** 건너뛴다 — v1.2.0에 새로 생긴 규칙(PDR 5절).
        //   판정은 도메인 `EmojiHistory.afterTap`에 있다(`swift test`로 고정).
        let latest = settingsRepository.load()
        if let updated = EmojiHistory.afterTap(
            emoji,
            stored: emojiHistoryRepository.load(),
            enabled: latest.emojiHistoryEnabled,
            resetToken: latest.emojiHistoryResetToken,
            isSecureTextEntry: isSecureField
        ) {
            emojiHistoryRepository.save(updated)
            viewState?.recentEmojis = updated.entries
        }
    }

    /// 이모지 「최근 사용」을 설정과 맞춰 싣는다 — 등장마다·설정이 바뀔 때.
    ///
    /// **저장소가 정본이고 뷰 상태는 매번 다시 읽는 복사본이다**(PDR 4절 — 옛 인스턴스 변수는 VC가 새로 만들어질
    /// 때마다 비었다). 설정 앱은 이 컨테이너를 못 지우므로, 꺼져 있거나 초기화 토큰이 바뀌었으면 **여기서 비운다** —
    /// 그래서 「끄면 삭제」는 **키보드가 다음에 뜰 때** 일어난다(PDR 3-3절의 정직한 문구).
    private func refreshEmojiHistory() {
        let stored = emojiHistoryRepository.load()
        let current = stored.reconciled(
            enabled: settings.emojiHistoryEnabled, resetToken: settings.emojiHistoryResetToken)
        if current != stored { emojiHistoryRepository.save(current) }
        if viewState?.recentEmojis != current.entries { viewState?.recentEmojis = current.entries }
        if viewState?.recentEmojisEnabled != settings.emojiHistoryEnabled {
            viewState?.recentEmojisEnabled = settings.emojiHistoryEnabled
        }
    }

    // MARK: - 클립보드 기록 패널 (PDR clipboard-history)

    /// 도구 열기 = 현재 클립보드 1회 읽기 ("도구를 열었을 때만 읽는다" 조항의 원형).
    /// 기록이 켜져 있으면 현재 내용을 기록한 뒤 저장분 전체를 보여준다. **꺼져 있으면 읽지도
    /// 보여주지도 않는다** — 빈 패널에 「기록이 꺼져 있어요」 안내만 뜬다(2026-09-27 사장님 지적).
    /// (옛 설계는 꺼져 있을 때 현재 내용을 세션 목록 1개로 보여줬다 — 저장은 안 했지만 기록과
    /// 똑같이 보여 「껐는데 왜 뜨지」 오해를 샀다. 그 붙여넣기 길은 붙여넣기 칩이 대신한다.)
    /// secure 필드에서는 읽지도 기록하지도 않고 저장분만 보여준다.
    /// 같은 changeCount는 프로브와 동일하게 다시 기록하지 않는다 — 사용자가 ✕로 지운 현재
    /// 클립보드가 재오픈마다 되살아나지 않게 (리뷰 반영). changeCount는 읽기 **전에** 취한다.
    /// 판정 표는 `ClipboardPanelContent`(KeyboardCore — `swift test`가 닿는다).
    private func openClipboardPanel() {
        guard let viewState, hasFullAccess else { return }
        let pasteboard = UIPasteboard.general
        let secure = isSecureField
        let historyEnabled = clipboardHistoryEnabledNow()
        var stored: [String] = []
        // `changeCount`·`hasStrings`는 내용을 가져오지 않는다 — 실제 읽기는 `string` 한 번뿐이고,
        // 기록이 꺼져 있으면 `readsPasteboard`가 거짓이라 거기까지 가지 않는다.
        let changeCount = pasteboard.changeCount
        if ClipboardPanelContent.readsPasteboard(
            historyEnabled: historyEnabled,
            isSecureTextEntry: secure,
            alreadyRecorded: changeCount == Self.recordedPasteboardChangeCount
        ), pasteboard.hasStrings, let text = pasteboard.string {
            recordClipboardHistory(text)
            Self.recordedPasteboardChangeCount = changeCount
        }
        if historyEnabled { stored = clipboardHistoryRepository.load().entries }
        viewState.clipboardEntries = ClipboardPanelContent.entries(
            historyEnabled: historyEnabled, stored: stored)
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        viewState.clipboardPanelKind = .history
        viewState.showsClipboardPanel = true
    }

    /// 전체 접근 안내 판 — 전체 접근이 없을 때 클립보드 도구를 누르면 기록 판 대신 연다(2026-12-09 사장님 결정:
    /// 「클립보드 아이콘을 툴바에 뜨도록 하고 누르면 전체권한이 없다고 표시」). 가운데 두 줄과 '돌아가기'만 있다(구절 찾기 꺼짐 판과 같은 모양).
    ///
    /// ★ **보안 경로:** 이 함수는 `UIPasteboard`를 부르지 않고(`changeCount`·`hasStrings`도 아니다), 저장소(`clipboardHistoryRepository`)도,
    /// 기록 번호(`recordedPasteboardChangeCount`)도 건드리지 않는다 — 클립보드 도구 경로의 읽기·기록은 `openClipboardPanel` 한 곳에만 있고(키보드 등장 때 1회 읽기는 별도 경로) 그 함수는
    /// `hasFullAccess`가 거짓이면 첫 줄에서 돌아간다. 항목(`clipboardEntries`)은 비워 둔다 — 판이 그리지 않지만, 앞서 다른 경로로 남은
    /// 목록이 안내 판 뒤에 남지 않게. 다른 판(이모지 판·구절 찾기 판·후보 패널·이모지 고르는 패널)은 부르는 쪽이 기록 판과 같은 규칙으로 닫고,
    /// 여기서 이모지 판을 닫는 것도 `openClipboardPanel`과 같다. VoiceOver: 판이 자판을 대신해도 초점은 누른 도구에 남으므로 문구를 한 번 읽는다.
    private func openClipboardFullAccessPanel() {
        guard let viewState else { return }
        let kind = ClipboardPanelKind.fullAccessRequired
        viewState.clipboardEntries = []
        if viewState.showsEmojiPanel { viewState.showsEmojiPanel = false }
        viewState.clipboardPanelKind = kind
        viewState.showsClipboardPanel = true
        if let announcement = kind.announcement {
            UIAccessibility.post(notification: .announcement, argument: announcement)
        }
    }

    private func handleClipboardEntryTap(_ text: String) {
        guard !cursorCheck.isBusy else { return }   // 칩 확인 중에는 문서에 쓰는 누름을 받지 않는다(v1.6.0)
        playToolbarHaptic()
        let revision = inputController?.documentRevision
        inputController?.insertProvidedText(text)
        viewState?.showsClipboardPanel = false
        refreshLayout()
        suppressesWordSuggestionsAfterCursorMove = false
        releaseEmojiChipSuppressionIfDocumentChanged(since: revision)
        updateSuggestionBar(userEdited: true)
    }

    private func handleClipboardEntryDelete(_ text: String) {
        playToolbarHaptic()
        guard let viewState else { return }
        if clipboardHistoryEnabledNow() {
            var history = clipboardHistoryRepository.load()
            history.remove(text)
            clipboardHistoryRepository.save(history)
            viewState.clipboardEntries = history.entries
        } else {
            viewState.clipboardEntries.removeAll { $0 == text }
        }
    }

    private func handleClipboardClear() {
        playToolbarHaptic()
        clipboardHistoryRepository.clear()
        viewState?.clipboardEntries = []
    }

    // MARK: - 뷰 구성


    /// **11차 시도 토글 (임시, 2026-09-10) — 후보 2 "그 구간에 아무것도 그리지 않는다".**
    ///
    /// 근거: 10차 계측(`docs/v1.0.0/release/flicker-attempt-10.md` 3-2)과 반론자 2차 (c).
    /// 계단의 주체는 우리 제약이 아니라 시스템 `_UIHostedWindow`/레이아웃 패스다 —
    /// 상수는 내내 최종값인데 `winH`·`pvh`·`mvh`만 874→444→266으로 함께 움직였다.

    // MARK: - 12차 시도 (2026-09-11) — "우리만 깜빡인다"

    /// **대반전:** 같은 폰·같은 iOS에서 Gboard·네이버 키보드는 깜빡임이 **전혀 없다**(사용자 슬로모션 대조).
    /// 즉 시스템 공통 동작이 아니라 **우리 코드에 원인이 있다.** HANDOFF 2절의 "네이버도 같은 창 전이"는
    /// 창 높이 곡선이 비슷하다는 뜻이지 화면에 판이 보인다는 뜻이 아니었다.
    ///
    /// **★ 최우선 단서(사용자 실기 2026-09-11):** 키보드를 올렸다 내렸다 반복하면 깜빡임이 **한 번씩 걸러**
    /// 나타난다(1회 있음 / 2회 없음 / 3회 있음 …). 앱을 껐다 다시 열면 계속 깜빡인다.
    /// 교대는 시스템 레이스가 아니라 **우리 상태**다 — `installKeyboardView`의 호스팅 컨트롤러 재사용 분기가
    /// 정확히 그 교대를 만든다(아래 `alwaysReuseHost` 주석 참조).
    ///
    /// **H0:** 깜빡임은 "**새로 만든** SwiftUI 호스트의 첫 레이아웃이 과대한(852pt) 입력 뷰 안에서 일어날 때"
    /// 난다. 재사용된 호스트는 이미 제 크기로 레이아웃된 뷰를 갖고 있어 빈 구간이 생기지 않는다.

    /// **F1 — fresh 경로를 reuse 경로처럼 만든다.**
    /// 새로 만든 호스팅 컨트롤러는 붙는 순간 아직 아무 크기로도 레이아웃되지 않았다. 그 상태로 과대한
    /// 입력 뷰에 들어가면 첫 커밋에서 자판이 제 크기로 그려질 준비가 안 돼 그 구간이 비어 보인다.
    /// 켜면 **fresh 경로에서만** 첫 렌더 전에 레이아웃을 강제한다(폭이 확정되는 첫
    /// `viewWillLayoutSubviews`에서 한 번 더 — `viewDidLoad`에는 창이 없어 폭을 모른다).
    static let presizeFreshHost = true

    /// **F2 — fresh 경로 자체를 없앤다.**
    /// 지금 조건은 `sharedHostingController.parent == nil`일 때만 재사용한다. 이전
    /// `KeyboardViewController`가 아직 살아 있으면 재사용이 막혀 **새로 만들고**, 그렇게 만든 것은
    /// `sharedHostingController == nil`일 때만 저장되므로 **버려진다** → 다음 등장에는 옛 shared가
    /// `parent == nil`이 되어 재사용된다 → **있음/없음이 교대한다.** 사용자 관찰과 정확히 일치한다.
    ///
    /// 켜면 (a) 부모가 남아 있어도 **화면에 없으면(stale)** 떼어내서 재사용하고,
    /// (b) 그래도 새로 만들어야 했다면 `sharedHostingController`를 **갱신**해 버려지지 않게 한다.
    /// 진짜로 둘이 동시에 필요한 경우(아이패드 다중 창 — 부모의 뷰가 창에 붙어 있다)만 새로 만든다.
    static let alwaysReuseHost = true


    // MARK: - 13차 (2026-09-11) — F2는 걸렸는데 깜빡임은 남았다

    /// **실기 결과(09:27 빌드, 사장님 회수):** F2는 완벽히 걸렸다 —
    /// `#host` 24줄이 fresh 1(불가피한 최초) + **reuse 23, 전부 `stolen=1`**, `live`는 2~3.
    /// **메모리 누수도 실기에서 해결 확정** — 새 pid에서 physMB 5.0 → 14.2(등장 24회, **등장당 +0.38MB**,
    /// 예열 뒤 구간은 +0.12MB). 직전 빌드들은 +3.52 ~ +4.34MB/회였다. 출시 차단 사안이 잡혔다.
    /// **그러나 사용자는 "아직도 깜빡거림이 있다"고 한다** → H0는 메모리 누수를 설명하지만
    /// **깜빡임의 원인으로는 반증 쪽**이다.

    /// **수정 A — presize를 재사용 경로에도 건다.**
    ///
    /// `presizeFreshHost`는 `isFresh`일 때만 걸린다. 그런데 F2 이후 실제 경로는 **매번 reuse(stolen)**이고,
    /// 그 경로도 `existing.view.removeFromSuperview()` → 새 입력 뷰에 `addSubview` + 제약 재생성을 한다.
    /// stolen 경로는 `willMove(toParent: nil)` + `removeFromParent()`까지 해 **컨테인먼트를 완전히 끊었다가
    /// 다시 붙인다.** 즉 **재사용 호스트도 과대한 입력 뷰 안에서 다시 레이아웃된다** —
    /// "재사용은 이미 제 크기라 필요 없다"는 12차의 전제는 stolen 재부착 때문에 **더 이상 사실이 아니다.**
    ///
    /// 실기 증거: `#presize` 줄이 **파일 전체에 1개**뿐이었다(= fresh 1회에만 돌았다).
    ///
    /// 켜면 fresh/reuse를 가리지 않고 **모든 설치 경로**에서 첫 렌더 전 레이아웃을 강제한다.
    static let presizeAllHostInstalls = true

    /// **창이 붙기 전에도 높이 제약을 만든다** (13차 수정 B).
    ///
    /// 실기에서 `#heightPinned`이 **176표본 전부 −1**이었다. 이 토글이 없으면
    /// `applyHeightConstants`가 `view.window != nil`일 때만 제약을 만드는데 `viewInstalled` 시점엔
    /// 창이 없다 → **높이 제약이 아예 없는 채로 첫 레이아웃이 돈다.**
    /// 애플 문서(Context7 확인): 커스텀 키보드는 폭은 시스템이 정하고 **세로는 개발자가
    /// `UIInputViewController.view`의 Auto Layout 높이 제약으로** 준다. 우리는 등장 구간에 그 경로를
    /// 제공하지 않고 있었다.
    ///
    /// 가로·아이패드에서 창 없이 건 값은 화면 절반 상한을 모르므로 한 번 과대할 수 있다 —
    /// 첫 `viewWillLayoutSubviews`가 바로잡는 기존 경로 그대로다(계측으로 확인한다).
    static let pinHeightBeforeWindow = true

    /// **수정 C — 등장 구간 밖에서 호스트를 미리 놓아 `stolen` 재부착을 피한다.**
    ///
    /// 사용자 실기(13차 빌드 직전): 깜빡임이 **교대가 아니라 매번** 난다. 그때 경로는 reuse 23/24였고
    /// **전부 `stolen=1`**이었다. 즉 F2가 만든 것은 "항상 재사용"이 아니라 **"항상 stolen 재사용"**이다.
    /// stolen 경로는 등장 한복판에서 `willMove(toParent: nil)` + `removeFromSuperview()` +
    /// `removeFromParent()`로 **컨테인먼트를 끊었다가 곧바로 다시 붙인다** — 자연 재사용(`parent == nil`)보다
    /// 무겁다. 우리가 그 무거운 경로를 **더 잦게** 만들었을 가능성이 있다(사장님 지적).
    ///
    /// 켜면 **퇴장 시점**(`viewWillDisappear`)에 호스트를 미리 떼어 둔다. 그러면 다음 등장에서
    /// `sharedHostingController.parent == nil`이 되어 **훔칠 필요 없는 자연 재사용**이 걸리고,
    /// 떼어내는 비용은 사용자가 보지 않는 퇴장 구간으로 옮겨간다.
    /// 뷰 그래프는 `sharedHostingController`가 계속 붙들고 있으므로 **메모리 수정은 그대로다.**
    static let releaseHostOnDisappear = true

    // MARK: - 14차 (2026-09-11) — H1: 호스트가 입력 뷰 전체를 채운다

    /// **H1 — 우리 콘텐츠가 과대 구간을 덮지 않는 구조 자체를 바꾼다.**
    ///
    /// 10~13차가 전부 실패했다. 지금 구조는 SwiftUI 호스트를 입력 뷰 **하단에 고정 높이**로 붙인다
    /// (`bottomAnchor == view.bottomAnchor` + `height == totalKeyboardHeight`). 시스템이 등장 직전
    /// 입력 뷰를 과대한 높이(실기 852pt)로 잡는 구간에는 **위쪽 약 516pt가 빈 채로 남고**,
    /// 그 자리에 시스템 반투명 백드롭이 그대로 비친다 — 그것이 사용자가 보는 판이라는 가설이다.
    ///
    /// 켜면 호스트를 **입력 뷰 전체**(top·bottom·leading·trailing)에 붙이고,
    /// SwiftUI 루트가 `fillsContainer: true`로 **내용을 하단 정렬**한다(`KeyboardRootView` 참조).
    /// 상자 전체가 테마 색으로 칠해지므로 빈 자리가 없다.
    ///
    /// **과거 실패와의 구분:** `installKeyboardView` 옛 주석의 "위아래로 늘려 붙이면 자판이 가운데
    /// 정렬돼 화면 절반을 덮었다 튀어 내려온다"는 **가운데 정렬** 때문이지 **전체 채움** 때문이 아니다.
    /// 이번에는 정렬을 `.bottom`으로 못박는다 — 자판 크기는 `state.keyboardHeight` 고정이라 변하지 않는다.
    static let fillInputViewWithHost = true

    // MARK: - 15차 (2026-09-11) — 마스크가 우리 콘텐츠를 잘라내고 있었다

    /// **15차 — 과대 구간에서 위를 잘라내지 않는다.**
    ///
    /// 검증자 실기 A/B 계측(`docs/v1.0.0/release/qa-report-device-flicker-harness.md` 5절)이 원인을 짚었다:
    /// H1을 켜서 `#fill`의 `gap`이 13/13 전부 0이 됐는데도(호스트가 입력 뷰를 852pt로 가득 채운다)
    /// **화면 결과는 13차와 똑같았다.** 두 빌드의 `maskH`가 모두 **310**이었기 때문이다.
    ///
    /// 범인은 `layoutSubviews` 끝의 **바닥 기준 마스크**다:
    /// `visible = min(preferredHeight, bounds.height) = 310`,
    /// `bottomMask.frame.y = bounds.height − visible = 542` → **위 542pt가 잘려 나간다.**
    /// 잘린 자리에 시스템 키보드 백드롭이 합성되고, 그것이 사용자가 매번 보는 판이다.
    ///
    /// 이 마스크는 **1차 시도 때 들어온 뒤 10·11·12·13차와 H1 내내 한 번도 검증 대상이 아니었다** —
    /// 다섯 번 연속 실패의 공통 원인이다.
    ///
    /// 켜면 과대 구간(`bounds.height > preferredHeight`)에 **마스크를 걸지 않고**,
    /// 입력 뷰 배경을 **실제 테마 색으로 불투명하게 칠한다**(아래 `opaqueThemePaint`).
    /// 마스크만 풀고 칠하지 않으면 "불투명이라고 선언했는데 칠해지지 않은" 영역이 드러난다
    /// (검증자 2-1절 1국면: `opq=1`인데 `bgA=−1`).
    ///
    /// **Slide Over 경로는 그대로 둔다** — 시스템이 입력 뷰를 우리 높이보다 **작게** 잡는 경우
    /// (`bounds.height < preferredHeight`)에는 넘치는 콘텐츠가 호스트 앱 위로 새지 않도록
    /// 기존의 bounds 자르기를 유지한다. 그 경우 `visible == bounds.height`라 마스크는 곧 bounds 전체다.
    static let unmaskWhileOversized = true

    // MARK: - 16차 (2026-09-11) — 과대 구간에 불투명 면을 내놓지 않는다

    /// **16차 — 우리 콘텐츠 위쪽을 진짜 투명으로 둔다.**
    ///
    /// 검증자가 16라운드 만에 처음으로 **실제로 합성되는 것**을 쟀다
    /// (`docs/v1.0.0/release/qa-report-keyboard-comparison.md` 5절): 우리가 컴포지터에 **처음 넘기는 프레임**이
    /// `vh=852, hh=852, bgA=1.00, opq=1` — **852pt 불투명 면인데 내용은 297pt**다. 나머지 555pt가
    /// 단색으로 26~150ms 유지된다. **사용자가 보는 판이 바로 그 555pt 단색이다.**
    ///
    /// 그리고 "구조적으로 늦어서 못 고친다"는 무너졌다 — 같은 프로브로 잰 Gboard·네이버도 과대 목표가
    /// 정확히 최종+228pt로 동일하고 과대 구간 시작은 오히려 우리보다 **늦다**(4절).
    ///
    /// **정상 등장은 "반투명 백드롭이 올라오고 그 안에 자판이 나타나는 것"이다** — 사용자가 Gboard를
    /// 슬로모션으로 보고 그렇게 묘사했다. 즉 백드롭이 보이는 것 자체가 정상이고, 문제는 그 자리에
    /// 우리가 **불투명 단색을 얹는 것**이다. 그러니 겨눌 것은 "무엇을 그릴까"가 아니라
    /// **"우리가 그 구간에 불투명 면을 내놓지 않게 하는 것"**이다.
    ///
    /// 켜면 과대 구간에서 **세 군데를 함께** 끈다(하나만 꺼서는 여전히 불투명 면이 나간다 — A/B 실측):
    ///  1. 입력 뷰(`ClickableInputView`) 배경을 **완전 투명**으로 두고 `isOpaque = false`
    ///     (15차 `opaqueThemePaint`를 과대 구간에 쓰지 않는다)
    ///  2. **SwiftUI 호스트 뷰**의 배경을 칠하지 않는다 — 14차 이후 호스트는 자판 사각형이 아니라
    ///     **상자 전체**라, 호스트가 불투명하면 그것만으로 852pt 단색이 된다
    ///     (`applyBackdropColor`의 주석이 14차 전제로 남아 있었다)
    ///  3. `KeyboardRootView`가 상자 **전체**에 칠하던 배경을 **자판 사각형 뒤에만** 칠한다
    ///     (`transparentAbove` 파라미터)
    ///
    /// **마스크는 그대로 걸지 않는다**(15차 `unmaskWhileOversized` 유지) — 마스크가 범인이었다는
    /// 검증자 결론은 유효하다. 즉 **잘라내지도 않고, 위쪽을 칠하지도 않는다.**
    ///
    /// 1차 시도("852 구간 배경 투명 + 레이어 마스크")와의 차이: 그때는 **마스크가 남아 있었고**
    /// 그것이 범인이라는 것을 몰랐다. **마스크 없는 순수 투명은 아직 한 번도 해 본 적이 없다.**
    static let transparentAboveContent = true


    /// 호스팅 컨트롤러 재사용 스위치 (위 `installKeyboardView` 주석의 근거).
    static let reuseHostingController = true
    private static var sharedHostingController: UIHostingController<KeyboardRootView>?

    // MARK: - 한영 키 = 짧게 한영 · 길게 키보드 목록 (1.4.0, 사장님 요청 2026-11-11 — 네이버 키보드 방식, PDR `language-globe-key.md`)

    /// 지구본을 요구하는 기기(`needsInputModeSwitchKey == true` — 홈 버튼 아이폰 등)에서 문자·기호 자판의 지구본을 한영 키로 합친다
    /// (`LayoutDefinition.mergingGlobeIntoLanguageKey` — 숫자 전용 입력란의 숫자 패드만 지구본 그대로)
    static let mergesGlobeIntoLanguageKey = true

    /// 한영 키 터치를 시스템에 넘기는 중 — 그 사이 시스템이 부르는 `advanceToNextInputMode`는 **짧은 탭**이라는 판정이다
    private var isForwardingLanguageKeyTouch = false

    /// 한영 키 터치의 모든 단계를 시스템 키보드 목록에 넘긴다 — 길게(시스템 기준 약 200ms)면 목록, 짧으면 아래 `advanceToNextInputMode`.
    /// 넘길지는 키캡 터치 층이 누름마다 정한다(빠른 연타의 둘째는 넘기지 않고 키캡이 한영을 낸다 — `InputModeListGate`)
    private func forwardLanguageKeyTouch(from view: UIView, with event: UIEvent) {
        isForwardingLanguageKeyTouch = true
        defer { isForwardingLanguageKeyTouch = false }
        handleInputModeList(from: view, with: event)
    }

    /// 한영 키에서 온 「다음 키보드」(짧은 탭 판정)는 **한영 전환**으로 바꾼다 — 그 밖(지구본 키·VoiceOver)은 시스템 그대로.
    /// 짧게/길게를 시스템 하나가 정하므로 한영 전환과 목록이 함께 일어나지 않는다(키캡은 손 뗌에 자기 이벤트를 내지 않는다)
    override func advanceToNextInputMode() {
        guard isForwardingLanguageKeyTouch else {
            super.advanceToNextInputMode()
            return
        }
        DispatchQueue.main.async { [weak self] in self?.handle(.toggleLanguage) }   // 키 이벤트와 같은 경로(`onEvent`)
    }

    /// VoiceOver 로터 「다음 키보드」 — 한영 키에 합쳐져 지구본이 없으니 다른 키보드로 가는 길
    private func advanceToNextKeyboardFromLanguageKey() {
        super.advanceToNextInputMode()
    }

    private func installKeyboardView(state: KeyboardViewState) {
        let root = KeyboardRootView(
            state: state,
            inputModeSwitchButton: { [weak self] color in AnyView(InputModeSwitchButton(controller: self, color: color)) },
            inputModeListHandler: InputModeListHandler(
                forward: { [weak self] view, event in self?.forwardLanguageKeyTouch(from: view, with: event) },
                advance: { [weak self] in self?.advanceToNextKeyboardFromLanguageKey() }
            ),
            onEvent: { [weak self] event in
                DispatchQueue.main.async { self?.handle(event) }
            },
            onSnippetTap: { [weak self] suggestion in
                DispatchQueue.main.async { self?.handleSnippetTap(suggestion) }
            },
            onWordTap: { [weak self] word in
                DispatchQueue.main.async { self?.handleWordTap(word) }
            },
            onPasteboardCodeTap: { [weak self] in
                DispatchQueue.main.async { self?.handlePasteboardCodeTap() }
            },
            onToolTap: { [weak self] tool in
                DispatchQueue.main.async { self?.handleToolTap(tool) }
            },
            onCursorMove: { [weak self] offset in
                DispatchQueue.main.async { self?.handleCursorMove(offset) }
            },
            onEmojiTap: { [weak self] emoji in
                DispatchQueue.main.async { self?.handleEmojiTap(emoji) }
            },
            // 터치다운 즉시 — 지연 없이 동기 호출 (SwiftUI 제스처는 메인 스레드)
            onKeyPress: { [weak self] in self?.playKeyFeedback() },
            onClipboardEntryTap: { [weak self] text in
                DispatchQueue.main.async { self?.handleClipboardEntryTap(text) }
            },
            onClipboardEntryDelete: { [weak self] text in
                DispatchQueue.main.async { self?.handleClipboardEntryDelete(text) }
            },
            onClipboardClear: { [weak self] in
                DispatchQueue.main.async { self?.handleClipboardClear() }
            },
            // 스페이스 트랙패드 — 드래그 중 연속 호출, 지연 없이 동기 (진동 없음)
            onCursorDrag: { [weak self] offset in self?.handleCursorMove(offset, haptic: false) },
            onDismissSuggestions: { [weak self] in
                DispatchQueue.main.async { self?.handleDismissSuggestions() }
            },
            onBibleBadgeTap: { [weak self] in
                DispatchQueue.main.async { self?.handleBibleBadgeTap() }
            },
            onBibleRowTap: { [weak self] row in
                DispatchQueue.main.async { self?.handleBibleRowTap(row) }
            },
            onBibleWordAction: { [weak self] action in
                DispatchQueue.main.async { self?.handleBibleWordAction(action) }
            },
            // U7 — 칩 450ms 무장 허락은 칩이 **동기로** 묻는다(대답이 곧 점선·피드백 여부). 나머지는 다른 탭처럼 한 박자 미룬다
            onSnippetArm: { [weak self] pressed in self?.canArmSnippetChip(pressed) ?? false },
            onSnippetCandidatesOpen: { [weak self] pressed in
                DispatchQueue.main.async { self?.openSnippetCandidatesPanel(pressed: pressed) }
            },
            onSnippetCandidateTap: { [weak self] candidate in
                DispatchQueue.main.async { self?.handleSnippetCandidateTap(candidate) }
            },
            onSnippetCandidatesClose: { [weak self] in
                DispatchQueue.main.async { self?.handleSnippetCandidatesClose() }
            },
            // v1.5.0 — 이모지 칩 고르기. 무장 허락은 동기, 나머지는 다른 탭처럼 한 박자 미룬다(U7과 같다)
            onEmojiChipArm: { [weak self] pressed in self?.canArmEmojiChip(pressed) ?? false },
            onEmojiAlternativesOpen: { [weak self] pressed in
                DispatchQueue.main.async { self?.openEmojiAlternativesPanel(pressed: pressed) }
            },
            onEmojiAlternativeTap: { [weak self] emoji in
                DispatchQueue.main.async { self?.handleEmojiAlternativeTap(emoji) }
            },
            onEmojiAlternativesClose: { [weak self] in
                DispatchQueue.main.async { self?.handleEmojiAlternativesClose() }
            },
            onSnippetSearchRowTap: { [weak self] id in
                DispatchQueue.main.async { self?.handleSnippetSearchRowTap(id) }
            },
            onSnippetSearchSelect: { [weak self] scope, input in
                DispatchQueue.main.async { self?.handleSnippetSearchSelect(scope, input: input) }
            },
            onSnippetSearchWordAction: { [weak self] action in
                DispatchQueue.main.async { self?.handleSnippetSearchWordAction(action) }
            },
            onSnippetSearchClose: { [weak self] in
                DispatchQueue.main.async { self?.handleSnippetSearchClose() }
            },
            // ⌫ 길게 누르기 — 시작·끝은 동기(큐에 남은 박자를 막는다), 박자는 다른 키 이벤트처럼 한 박자 미룬다
            onBackspaceHoldBegan: { [weak self] hold in self?.beginBackspaceHold(hold) ?? false },
            onBackspaceHoldEnded: { [weak self] hold in self?.inputController?.endBackspaceHold(hold) },
            onBackspaceTick: { [weak self] hold, phase in
                DispatchQueue.main.async { self?.handleBackspaceTick(hold, phase) }
            },
            // 판 안 누름(줄·칸·돌아가기) — 단추가 손을 뗀 때 **동기로**, 판을 닫는 콜백보다 먼저. 둘째 누름의 히트 테스트가 덮기 전에 자리를 옮겨 적는다
            onPanelTap: { [weak self] in self?.recordPanelTap() },
            // 키가 닿을 때 동기로 — 판을 닫은 누름의 둘째(0.4초 안·30pt 안)는 키캡이 통째로 버린다
            acceptsKeyPress: { [weak self] location in self?.acceptsKeyPress(at: location) ?? true },
            fillsContainer: Self.fillInputViewWithHost,   // 14차 H1 — 상자 전체 채움 + 하단 정렬
            transparentAbove: Self.transparentAboveContent  // 16차 — 자판 사각형 뒤에만 칠한다
        )
        // **호스팅 컨트롤러를 프로세스 수명 동안 재사용한다.**
        // 실측(2026-09-10): 등장마다 SwiftUI 트리를 새로 만들면 malloc 힙이 등장당 2.5MB씩
        // 늘고 인스턴스를 해제해도 회수되지 않는다. 증가량은 **뷰 노드 수에 비례**했다
        // (천지인 16키 +0.9MB / 두벌식+숫자줄 43키 +2.3MB / 최소 키캡 +1.3MB / 사소한 SwiftUI +0.1MB).
        // 개별 수식어(섀도·접근성·제스처)를 하나씩 빼도 줄지 않았다 = 특정 코드의 결함이 아니라
        // **트리를 새로 인스턴스화하는 것 자체**가 남긴다. 그래서 만들지 않고 `rootView`만 바꾼다.
        //
        // **아직 살아 있는 다른 인스턴스의 것은 뺏지 않는다.** 평소엔 이전 인스턴스가 먼저
        // 해제되지만(실측: 동시 생존이 1을 넘은 적 없다), 아이패드 다중 창처럼 두 인스턴스가
        // 함께 사는 경우가 있으면 그때는 각자 새로 만든다.
        let host: UIHostingController<KeyboardRootView>
        // **F2 — stale한 부모에게서 떼어낸다.** 부모가 남아 있어도 그 뷰가 창에 없으면(= 화면에서
        // 내려간 이전 인스턴스) 재사용을 막을 이유가 없다. 진짜로 둘이 동시에 필요한 경우
        // (아이패드 다중 창 — 부모의 뷰가 창에 붙어 있다)만 새로 만든다.
        let shared = Self.sharedHostingController
        var reusable = shared.flatMap { $0.parent == nil ? $0 : nil }
        // `stolen` 표식을 지웠다(동작은 그대로) — 12~13차 `#host,path=…,stolen=N,live=N` 계측
        // 로그가 유일한 소비처였고 그 로그가 제거되며 읽는 곳이 사라졌다. 이 경로를 분기시킬
        // 수도 있었던 presize는 `presizeAllHostInstalls = true`로 **모든 설치 경로**에 걸리므로
        // (수정 A) stolen/자연 재사용을 구분할 자리가 남아 있지 않다. 아래 재부착 절차는 그대로 둔다.
        if Self.reuseHostingController, Self.alwaysReuseHost, reusable == nil,
           let shared, shared.parent !== self, shared.view.window == nil {
            shared.willMove(toParent: nil)
            shared.view.removeFromSuperview()
            shared.removeFromParent()
            reusable = shared
        }
        let isFresh: Bool
        if Self.reuseHostingController, let existing = reusable {
            existing.view.removeFromSuperview()
            existing.rootView = root          // 뷰 그래프는 그대로 두고 내용만 갱신
            host = existing
            isFresh = false
        } else {
            host = UIHostingController(rootView: root)
            // **F2(b)** — 새로 만든 것을 버리지 않는다. 예전에는 `shared == nil`일 때만 저장해서
            // 다음 등장이 옛 shared를 다시 집어 **교대**를 만들었다.
            if Self.reuseHostingController, Self.alwaysReuseHost || Self.sharedHostingController == nil {
                Self.sharedHostingController = host
            }
            isFresh = true
        }
        // 최초 강제 레이아웃부터 투명도·테마가 맞아야 한다. 새 호스트에도 배경을 다시 적용한다.
        hostingController = host
        syncUnfoldedPhone()   // 첫 강제 레이아웃부터 맞는 안전 여백으로
        appliedBackdropKey = nil
        applyBackdropColor()
        // **presize 여부는 여기서 정한다** — 아래 `preAdd` 단계가 이 값을 보기 때문이다.
        // (2026-09-11 정정: 예전에는 `addSubview` **뒤에** 정해서 `preAdd`가 영영 돌지 않았다.)
        needsFreshHostPresize = Self.presizeFreshHost && (Self.presizeAllHostInstalls || isFresh)
        // **수정 A(정밀화) — `addSubview` 하기 전에 최종 크기로 프레임을 잡고 레이아웃한다.**
        // 붙은 뒤에 미는 것보다 한 단계 이르다: 입력 뷰에 들어가는 순간 이미 제 크기로 그려져 있다.
        // 폭은 창이 붙기 전이라 모를 수 있어 **직전 등장에서 본 폭**을 쓴다(익스텐션이 상주하므로
        // 두 번째 등장부터는 항상 안다). 폭을 전혀 모르면 건너뛰고 `viewWillLayoutSubviews`에서 민다.
        if needsFreshHostPresize {
            let width = view.bounds.width > 0 ? view.bounds.width : Self.lastKnownHostWidth
            if width > 0 {
                let total = totalKeyboardHeight
                UIView.performWithoutAnimation {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    // H1이면 상자 전체 높이로, 아니면 자판 높이로 미리 잡는다.
                    let h = Self.fillInputViewWithHost && view.bounds.height > 0
                        ? view.bounds.height : total
                    host.view.frame = CGRect(x: 0, y: 0, width: width, height: h)
                    host.view.layoutIfNeeded()
                    CATransaction.commit()
                }
            }
        }
        host.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        // **F1** — fresh 경로만 첫 렌더 전에 레이아웃을 강제한다. 폭은 첫
        // `viewWillLayoutSubviews`에서야 확정되므로 그때 한 번 더 민다(`needsFreshHostPresize`).

        // 붙이는 방식은 `fillInputViewWithHost`(14차 H1)가 정한다.
        //
        //  - **켬(H1):** 입력 뷰 **전체**에 붙인다. 상자가 852pt로 잡히는 구간에도 우리 콘텐츠가
        //    그 높이를 전부 차지하고, SwiftUI 루트가 내용을 하단 정렬한다(`fillsContainer`).
        //    빈 자리가 없으니 시스템 백드롭이 비칠 곳도 없다 — 그것이 H1의 전부다.
        //  - **끔(기존):** 아래에 고정 높이로 붙인다. 상자가 몇이든 자판은 같은 자리·같은 크기로
        //    그려지지만, 그 위 남는 자리는 **비어 있다**(그 빈 자리가 판이라는 것이 H1의 가설).
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        if Self.fillInputViewWithHost {
            // 높이를 주지 않고 위까지 붙인다 — 상자 높이를 그대로 따라간다.
            host.view.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
            hostHeightConstraint = nil
        } else {
            let hostHeight = host.view.heightAnchor.constraint(equalToConstant: totalKeyboardHeight)
            hostHeight.priority = .required
            hostHeight.isActive = true
            hostHeightConstraint = hostHeight
        }
        if needsFreshHostPresize { presizeFreshHostIfNeeded(tag: "install") }
    }

    /// **수정 C 본체.** 퇴장할 때 호스팅 컨트롤러를 이 컨트롤러에서 떼어 둔다.
    ///
    /// 다음 등장의 `installKeyboardView`가 `parent == nil`을 보고 **자연 재사용**을 고르게 하는 것이 목적이다
    /// (F2의 `stolen` 경로를 타지 않는다). 떼어내는 비용은 사용자가 보지 않는 퇴장 구간에서 치른다.
    /// `sharedHostingController`가 뷰 그래프를 계속 붙들고 있으므로 메모리 수정에는 영향이 없다.
    private func releaseHostForNextAppearance() {
        guard Self.releaseHostOnDisappear, let host = hostingController, host.parent === self else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        hostingController = nil
        hostHeightConstraint = nil
    }

    /// **F1 본체.** 설치된 SwiftUI 호스트를 **첫 렌더 전에** 최종 크기로 한 번 레이아웃시킨다.
    ///
    /// **2026-09-11 정정:** 예전 주석은 "재사용 경로는 이미 제 크기라 이 단계가 필요 없다"였다.
    /// **더 이상 사실이 아니다** — F2의 stolen 경로가 `removeFromParent()` + 새 입력 뷰에 `addSubview`로
    /// 컨테인먼트를 끊었다 다시 붙이므로, 재사용 호스트도 과대한 입력 뷰 안에서 다시 레이아웃된다.
    /// 그래서 `presizeAllHostInstalls`로 **모든 설치 경로**에 건다(수정 A).
    ///
    /// 폭을 모르면(창이 붙기 전 `viewDidLoad`) 아무 것도 하지 않고 플래그를 남겨,
    /// 폭이 확정되는 첫 `viewWillLayoutSubviews`에서 다시 시도한다.
    private func presizeFreshHostIfNeeded(tag: String) {
        guard needsFreshHostPresize, let host = hostingController else { return }
        let width = view.bounds.width
        guard width > 0 else { return }        // 아직 폭을 모른다 — 다음 기회에
        needsFreshHostPresize = false
        Self.lastKnownHostWidth = width
        let total = totalKeyboardHeight
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // H1이면 상자 전체를 채우고, 아니면 아래 기준 자판 높이만.
            let box = view.bounds.height
            let h = Self.fillInputViewWithHost && box > 0 ? box : total
            host.view.frame = CGRect(x: 0, y: Self.fillInputViewWithHost ? 0 : max(0, box - total),
                                     width: width, height: h)
            host.view.layoutIfNeeded()
            CATransaction.commit()
        }
    }

    private func reloadSettingsIfChanged() {
        let latest = settingsRepository.load()
        exitTrace.applySettings(exitTraceEnabled: latest.keyboardExitTraceEnabled)
        guard latest != settings, let viewState else {
            settings = latest
            return
        }
        let previous = settings
        settings = latest
        viewState.themeSpec = themeRepository.theme(id: latest.selectedThemeID)
        viewState.appearance = latest.appearance
        viewState.themeColorsKeysOnly = latest.themeColorsKeysOnly
        viewState.keyboardHeight = keyboardAreaHeight
        viewState.showsKeyPreview = showsKeyPreview
        viewState.clipboardHistoryEnabled = latest.clipboardHistoryEnabled
        if let inputController {
            // 자판 또는 타임아웃이 바뀌면 소스를 새로 만든다 (조합은 확정된다)
            if latest.activeHangulLayout != previous.activeHangulLayout
                || latest.cheonjiinTimeout != previous.cheonjiinTimeout
                || latest.danmoeumTimeout != previous.danmoeumTimeout {
                inputController.setHangulSource(Self.makeHangulSource(for: latest))
            }
            inputController.doubleSpacePeriod = latest.doubleSpacePeriod
            // 키패드 안에 있는 동안 쿼티형으로 바꿔도 「ABC」로 나올 수 있다 — 다음 「123」부터 새 모양
            inputController.symbolKeyboardStyle = latest.symbolKeyboardStyle
            // 떠 있는 키보드에서 이모지 기록을 끄면(아이패드 병렬 사용) 즉시 비운다
            refreshEmojiHistory()
            applyAutoCapitalizationPolicy()
            refreshLayout()  // 배열(자판·숫자 줄) + 시프트(자동 대문자 정책 변화)
        }
        applyBackdropColor()  // 테마·모드 변경
    }

    /// 눌린 키의 확대 미리보기를 띄울지 — 설정 ∧ **비밀번호 필드가 아닐 것**.
    /// 시스템 키보드와 같게 맞춘다: secure 입력란에서는 어깨너머로 글자가 읽히면 안 된다
    /// (보안 감사 MEDIUM-3 · QA N-4). 키캡 구조는 그대로 두고 이 플래그만 내린다 —
    /// 누르는 도중 서브트리를 바꾸면 진행 중인 터치가 제스처에서 떨어진다 (CLAUDE.md 하드 룰).
    private var showsKeyPreview: Bool {
        settings.showsKeyPreview && !isSecureField
    }

    /// 자판 영역 높이 — 기준 높이 × 배율(0.8~1.2), 숫자 줄이 켜져 있으면 한 행만큼 가산.
    /// 배율은 모드와 무관하게 고정이다 — 전환 시 높이가 튀지 않게 (PDR toolbar-tools 결정 3).
    private var keyboardAreaHeight: CGFloat {
        let scale = CGFloat(settings.clampedHeightScale)
        let base = keyboardBaseHeight
        // 숫자 줄도 기준 높이와 같은 비율로 커진다 — 아이폰에서는 정확히 44pt다
        let numberRowBase = base / Self.phoneBaseHeight * 44
        let numberRow = settings.numberRowEnabled ? (numberRowBase * scale).rounded() : 0
        let requested = (base * scale).rounded() + numberRow
        return min(requested, maxKeyboardAreaHeight)
    }

    /// 자판 영역의 절대 상한 — **키보드 뷰 전체가 화면의 절반을 넘지 않게** 한다.
    /// 아이폰·아이패드에 같은 규칙을 건다.
    ///
    /// 이 규칙이 닫는 두 가지 (증상은 다르고 원인은 하나 — "키보드가 화면을 얼마나 먹어도
    /// 되는가"에 대한 규칙이 없었다):
    ///
    /// 1. **아이패드**: 행 높이 상한(76pt)은 배율을 *곱하기 전에* 걸리므로 배율이 그 방어를
    ///    무력화한다. 120%면 실효 행 높이가 91.2pt가 되고 숫자 줄이 같은 비율로 한 번 더 얹힌다
    ///    — 아이패드 mini 가로에서 자판이 화면의 69.8%까지 갔다 (검증자 실측 REQ-2).
    /// 2. **아이폰**: 기준 높이가 216pt 고정이라 **방향을 아예 보지 않는다.**
    ///    실측(iPhone 17 Pro, 874×402pt) — 가로에서 우리 키보드 287pt(**71.4%**)·행 49.7pt,
    ///    같은 화면의 시스템 키보드 207pt(51.6%)·행 27.3pt. 시스템은 가로에서 행을 35% 낮춘다.
    ///    세로는 우리 341pt(39.0%) vs 시스템 329pt(37.6%)로 거의 같다 — **세로는 문제가 아니다.**
    ///
    /// 왜 상한 하나로 두 가지가 닫히는가: 가로는 화면 높이가 짧으므로 같은 비율이 자동으로
    /// 더 낮은 절대값이 된다. 방향을 직접 판정하는 분기를 두지 않아도 된다.
    /// 상한에 걸려도 행은 `VStack`이 비례로 줄여 그리므로 배열이 깨지지 않는다.
    ///
    /// **세로 무회귀 확인**(전부 상한 아래라 값이 그대로다):
    /// 아이폰 세로 최대(120%+숫자 줄) 362pt = 41.4% · 아이패드 세로 최대 468pt = 39.7%.
    /// 아이패드 **가로 기본값**(100%·숫자 줄 끔)도 상한 아래다 — v1.5.0 꽉 채우기(A1) 뒤 11인치 가로는
    /// 기준 높이 325pt(행 76pt 상한, 전체 375pt)·키 1.49:1이다. 높이는 애플 실측 키 영역 327pt에 맞췄다(A3 —
    /// PDR `wide-screen-keypad.md` 4-1). REQ-1의 1.13:1은 폭 상한 900pt 시절 값이다.
    ///
    /// **창이 붙기 전에는 상한을 걸지 않는다.** 화면 높이를 모르는 채 고른 값은 어느 쪽으로든
    /// 추측이다 — 크게 잡으면 과대(2026-09-09 이전), 작게 잡으면 과소(보수값 170pt, 검증자 지적)다.
    /// 그래서 **그 값이 그려질 수 없게** 만들어 두고(높이 제약 자체를 첫 레이아웃까지 만들지 않는다,
    /// `updateHeight` 참조) 여기서는 상한 없이 요청값을 돌려준다 — 세로에서는 그 값이 곧 최종값이다.
    /// 창 없이 화면 크기를 얻는 지원 경로는 없다 — `UIScreen.main`은 iOS 16에서 폐기됐고
    /// 애플이 가리키는 대체 경로가 `windowScene.screen`이다 (Context7로 확인, 2026-09-09).
    private var maxKeyboardAreaHeight: CGFloat {
        guard let screen = view.window?.windowScene?.screen,
              screen.bounds.height > 0, screen.bounds.width > 0 else {
            return .greatestFiniteMagnitude
        }
        // `screen.bounds`는 현재 방향을 반영한다 — 가로에서 짧은 변이 높이로 온다
        // (아이패드 가로 실측으로 확인: 상한이 820×0.45로 걸렸다)
        let total = (screen.bounds.height * screenFraction(for: screen.bounds)).rounded()
        let overhead = KeyboardRootView.toolbarHeight + Self.keyboardBottomPadding
        return max(Self.minKeyboardAreaHeight, total - overhead)
    }

    /// 이 화면에서 키보드 뷰가 차지해도 되는 높이 비율.
    ///
    /// **높이 하나가 아니라 높이와 폭을 함께 본다** (IP-1 수정, 2026-09-11).
    /// 고정 비율 0.5는 화면이 짧은 아이폰(SE 3세대 667pt)의 **세로**를 함께 눌렀다 —
    /// 120%+숫자 줄의 요청 312pt가 상한 284pt에 걸려 사용자가 켠 설정이 조용히 덜 먹혔다.
    /// 그렇다고 비율을 전역으로 올리면 **가로 방어선이 풀린다**: 0.543까지 올려야 SE가 통과하는데
    /// 그러면 아이폰 가로 상한이 151 → 198pt로 헐거워져 REQ-2가 잡은 값이 되돌아간다
    /// (`docs/v1.0.1/release/ip1-baseline.md` 5절에서 단일 비율로는 동시 만족이 **불가능**함을 수치로 보였다).
    ///
    /// **그래서 종횡비를 입력으로 쓴다.** 세로로 긴 화면(높이/폭 > 1)일수록 더 준다.
    /// `if isLandscape` 같은 **명시적 방향 분기는 두지 않는다** — 가로는 높이/폭이 1 미만이라
    /// 보너스 항이 0이 되고 기존 0.5가 그대로 남는다. 공식이 참조하는 치수가 하나 늘 뿐이다.
    ///
    /// 검증(`ip1-baseline.md` 3·4절이 before 값):
    /// SE3 세로 320 ≥ 312 ✅ · 17 Pro 가로 151 유지 ✅ · 아이패드 11" 가로 360 유지 ✅ ·
    /// 아이패드 가로 기본값 상한 미도달 ✅(당시 366pt — v1.5.0 꽉 채우기 뒤 375pt도 미도달).
    private func screenFraction(for bounds: CGRect) -> CGFloat {
        let aspect = bounds.height / bounds.width
        let bonus = Self.tallScreenBonus * max(0, aspect - 1)
        return min(Self.maxScreenFraction + bonus, Self.maxTallScreenFraction)
    }

    /// 키보드 뷰(툴바 + 자판 + 하단 여백)가 차지할 수 있는 화면 높이 비율의 상한.
    /// 시스템 키보드의 가로 점유율(아이폰 51.6% 실측 / 아이패드 ≈47%)에 맞춘 값이다.
    private static let maxScreenFraction: CGFloat = 0.5

    /// 세로로 긴 화면에 더 주는 기울기 (높이/폭이 1을 넘는 만큼 × 이 값).
    /// 0.07은 **가장 빡빡한 기기가 통과하는 최솟값보다 약간 위**로 골랐다 —
    /// SE 3세대(1.779)에서 0.0548이면 정확히 312pt에 걸리므로 여유를 뒀다(실제 320pt).
    private static let tallScreenBonus: CGFloat = 0.07

    /// 아무리 세로로 길어도 이 비율을 넘지 않는다. 키보드가 화면을 삼키지 않게 하는 최종 방어선.
    private static let maxTallScreenFraction: CGFloat = 0.62
    /// 상한이 아무리 조여도 자판이 이보다 낮아지지는 않는다 (Slide Over 등 극단적으로 짧은 창 방어).
    private static let minKeyboardAreaHeight: CGFloat = 120
    /// `KeyboardRootView`가 자판 아래에 두는 여백. 총 높이 계산과 상한이 같은 값을 봐야 한다.
    private static var keyboardBottomPadding: CGFloat { KeyboardMetrics.bottomPadding }

    // MARK: - 기기별 기준 높이 (PDR ipad-support)

    /// 아이폰 기준 높이 — 지금까지의 고정값. 아이폰에서는 이 값이 그대로 나와야 한다(회귀 금지).
    /// 수는 KeyboardCore 한 곳에서 온다. 펼친 듀오만 꽉 찬 높이가 194다(`fullBaseHeight`).
    private static let phoneBaseHeight = CGFloat(KeypadPlacementRule.phoneBaseHeight)
    /// 아이패드 행 높이 하한·상한.
    ///
    /// 상한 76은 **v1.5.0 꽉 채우기(A1)로 다시 걸린다** — 아이패드 가로에서 폭 상한이 풀려 키 폭이
    /// 112pt대가 되므로 행 높이는 76에서 멈춘다. 이 값이 애플 기본 키보드와 맞다(A3 실측 2026-11-25,
    /// iPadOS 27 시뮬레이터 Air 11인치 가로 1180pt — 애플 키 79×72pt·행 간격 13 → 키 영역 327pt,
    /// 우리 76×4 + 7×3 = 325pt). 세로(820pt)는 애플 54×54pt(키 영역 246pt) — 우리는 1.1.0 종횡비 1.15
    /// 결정대로 66pt대로 더 높다(PDR `wide-screen-keypad.md` 4-1).
    /// 가로에서 자판이 화면을 삼키지 않게 하는 방어는 `maxKeyboardAreaHeight`가 맡는다
    /// (상한을 폭 계산 안에 두면 배율이 그것을 곱해 뚫는다 — REQ-2).
    /// 하한 52는 Split View·Slide Over로 폭이 320pt대까지 줄어도 아이폰(48.75pt)보다 작아지지 않게 한다.
    private static let padRowHeightRange: ClosedRange<CGFloat> = 52...76

    /// 기준 자판 높이 — **키 폭에서 되짚어** 정한다.
    ///
    /// 아이폰은 216pt 고정이다(기존 값). 아이패드는 같은 배열을 2배 넓은 화면에 그리므로
    /// 높이를 고정하면 종횡비가 1.60:1까지 벌어져 "아이폰 자판을 늘린 것"이 된다
    /// (QA BLOCK-1 실측 77.5×48.5pt). 그래서 행 높이를 키 폭에 비례시킨다 —
    /// 회전·Split View로 폭이 바뀌면 `viewWillLayoutSubviews`가 다시 계산한다.
    ///
    /// **열 수는 지금 떠 있는 배열에서 읽는다.** 예전에는 10열이 상수로 박혀 있어, 실제로는
    /// 4열인 천지인도 "두벌식이었다면"의 키 폭으로 높이를 정했다 — 그 결과 아이패드 세로에서
    /// 천지인 키가 203.5 × 69.0 = **2.95 : 1**이 됐다 (검증자 실측 UX-8).
    /// 폭 상한·목표 종횡비·키 폭 식은 전부 `KeyboardMetrics`에 있다 —
    /// **UI가 실제로 그리는 값과 여기가 갈라지면 종횡비가 어긋난다.**
    private var keyboardBaseHeight: CGFloat {
        // 넓은 화면에서 작은 키패드(한쪽·가운데)면 높이도 키패드 폭에 비례한다 — 보통(393pt)이면 아이폰 216 규칙(v1.5.0 W3·14절 R6),
        // 꽉 채운 자판 높이는 넘지 않는다. 키보드 전체가 낮아진다(툴바는 키패드 바로 위). 아이폰 세로는 폭과 무관하게 216 그대로
        let full = fullBaseHeight
        if let compact = KeypadPlacementRule.compactBaseHeight(for: keypadPlacement, fullHeight: Double(full)) {
            return CGFloat(compact).rounded()
        }
        return full
    }

    /// 꽉 채운(넓게) 자판의 기준 높이 — 아이폰 216·펼친 듀오 194 고정, 아이패드는 키 폭에서 되짚는다(위 `keyboardBaseHeight` 설명)
    private var fullBaseHeight: CGFloat {
        guard traitCollection.userInterfaceIdiom == .pad else {
            return CGFloat(KeypadPlacementRule.phoneBaseHeight(isUnfolded: isUnfoldedPhone))
        }
        let units = viewState?.layout.referenceUnits ?? 10
        // KeyboardUI가 자판 영역을 그리는 폭과 같은 함수로 되짚는다 — 아이패드는 꽉 채운다(v1.5.0 A1, 숫자 패드만 1.4.0 폭 상한 그대로 — N4)
        let width = KeyboardMetrics.areaWidth(viewWidth: layoutWidth, units: units, fills: fillsAvailableWidth)
        guard width > 0 else { return Self.phoneBaseHeight }
        let keyWidth = KeyboardMetrics.keyWidth(availableWidth: width, units: units)
        let aspect = KeyboardMetrics.targetKeyAspect(units: units)
        let rowHeight = min(max(keyWidth / aspect, Self.padRowHeightRange.lowerBound),
                            Self.padRowHeightRange.upperBound)
        return (rowHeight * 4 + Self.rowSpacing * 3).rounded()
    }

    /// 자판 영역을 뷰 폭 끝까지 채울지 — **아이패드만**(v1.5.0 A1, PDR `wide-screen-keypad.md` 4-1). 숫자 패드(3열)는 참이어도 채우지 않는다 —
    /// 그 판정은 열 수를 아는 `KeyboardMetrics.areaMaxWidth`가 한다(4-1-1, 사장님 결정 2026-11-26 「애플과 같은 방향」).
    /// idiom 분기는 조립 지점에만 둔다. 아이폰 가로·듀오(아이폰 idiom)는 열 수에서 낸 폭 상한 그대로다.
    /// `KeyboardViewState`와 `keyboardBaseHeight`가 이 값 하나를 본다 — 갈라지면 키 종횡비가 어긋난다.
    private var fillsAvailableWidth: Bool {
        traitCollection.userInterfaceIdiom == .pad
    }

    /// 자판 위치 배치 — 화면 판정(`KeypadPlacementRule`, idiom 안 봄)과 기억한 위치에서 낸다(PDR `wide-screen-keypad.md` 3절).
    /// **높이(`keyboardBaseHeight`)와 SwiftUI 상태(`syncKeypadPlacement`)가 이 값 하나를 본다** — 갈라지면 넓은 화면에서
    /// 아이폰 크기 키패드가 아이패드 높이로 그려진다. 창이 붙기 전이면 화면을 몰라 꽉 채운다.
    /// 펼친 듀오만 그리는 폭을 지금 뷰에 맞춰 한 번 더 자른다(`KeypadPlacementRule.drawnPlacement`).
    private var keypadPlacement: KeypadPlacement {
        // 펼쳐서 뜰 때는 폭이 늦게 온다 — 그동안 마지막으로 본 펼친 화면으로 정한다(펼친 듀오가 아니면 지금 값 그대로)
        let screen = KeypadPlacementRule.placementScreen(current: keypadScreen, isUnfolded: isUnfoldedPhone,
                                                         lastUnfolded: Self.lastUnfoldedScreen)
        return KeypadPlacementRule.placement(stored: keypadPositionCoordinator.position,
                                             widthLevel: settings.keypadWidthLevel,
                                             screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
    }

    private var keypadScreen: KeypadScreen {
        KeypadScreen(shortSide: screenShortSide, viewWidth: Double(layoutWidth))
    }

    /// 화면 짧은 변(방향과 무관) — 창이 붙기 전이면 nil
    private var screenShortSide: Double? {
        (view.window?.windowScene?.screen.bounds).map { Double(min($0.width, $0.height)) }
    }

    // MARK: - 펼친 듀오 (v1.6.0, 잰 값 `docs/v1.6.0/release/verify-duo-edge-band.md`)

    /// 펼친 듀오인가 — 높이(`fullBaseHeight`)·안전 여백(`syncUnfoldedPhone`)·배경 모양(`applyBackdropColor`)이 이 값 하나를 본다. 판정은 KeyboardCore.
    private var isUnfoldedPhone: Bool {
        KeypadPlacementRule.isUnfoldedPhone(
            isPhone: KeypadPlacementRule.isPhoneHardware(isPhoneIdiom: traitCollection.userInterfaceIdiom == .phone,
                                                         deviceModel: UIDevice.current.model),
            screenShortSide: screenShortSide, hasBegunAppearing: hasBegunAppearing, lastKnown: Self.lastKnownUnfoldedPhone)
    }

    /// 펼친 듀오에서만 SwiftUI 호스트가 안전 여백을 무시하게 하고, 다른 화면에서는 기본값으로 되돌린다.
    ///
    /// 펼친 화면은 아래 안전 여백이 18pt다. 호스트가 그만큼 뺀 자리에 같은 높이의 내용을 놓으면 넘친 만큼 위아래로 갈려 9pt 위로
    /// 밀린다 — 툴바가 판 위 끝에 붙고 마지막 줄 아래가 빈다. 일반 아이폰의 값은 잰 적이 없어 건드리지 않는다.
    ///
    /// **등장 깜빡임:** 값은 `viewWillLayoutSubviews`에서 바꾼다 — 호스트 레이아웃은 그 패스의 뒤쪽이라 패스가 늘지 않고 첫 렌더보다
    /// 앞선다. `viewWillAppear` 전에는 마지막 판정이 나온다: 재사용된 호스트가 지난 등장의 값을 들고 있어 펼친 채 다시 뜰 때는 바꿀 것이 없다.
    private func syncUnfoldedPhone() {
        let unfolded = isUnfoldedPhone
        // 화면을 믿을 수 있을 때만 기억한다 — 그 전의 값으로 덮어쓰면 다음 등장이 틀린 높이로 시작한다
        if hasBegunAppearing, screenShortSide != nil { Self.lastKnownUnfoldedPhone = unfolded }
        Self.lastUnfoldedScreen = KeypadPlacementRule.rememberedUnfoldedScreen(
            current: keypadScreen, isUnfolded: unfolded, last: Self.lastUnfoldedScreen)
        guard let host = hostingController else { return }
        let regions: SafeAreaRegions = unfolded ? [] : .all
        if host.safeAreaRegions != regions { host.safeAreaRegions = regions }
    }

    /// 배치와 꽉 채우기를 SwiftUI 상태에 싣는다(바뀐 때만 — Observation은 같은 값 대입도 통지한다). 높이는 부르는 쪽이 건다.
    ///
    /// 꽉 채우기도 여기서 맞춘다 — 상태를 만드는 `viewDidLoad`의 `traitCollection`은 창이 붙기 전 값일 수 있는데
    /// 높이(`keyboardBaseHeight`)는 레이아웃 때 값을 본다. 둘이 갈라지면 아이패드 키 종횡비가 어긋난다(리뷰 M1).
    private func syncKeypadPlacement() {
        guard let viewState else { return }
        // 펼친 듀오는 폭이 늦게 오거나 좁을 수 있다 — 양 끝 키가 화면 밖으로 나가지 않게 그리는 폭만 지금 뷰에 맞춘다
        let placement = KeypadPlacementRule.drawnPlacement(keypadPlacement, isUnfolded: isUnfoldedPhone,
                                                           viewWidth: Double(view.bounds.width))
        if viewState.keypadPlacement != placement {
            let screenKindChanged = viewState.keypadPlacement.kind != placement.kind
            viewState.keypadPlacement = placement
            // 넓은 화면 ↔ 아닌 화면(회전·Split View·플로팅)이면 추천단어 개수가 바뀐다 — 다음 키를 기다리지 않고 다시 낸다(sync와 같은 경로).
            // 한 손 키보드 도구도 이 판정으로 숨고 나타난다(14절 R1)
            if screenKindChanged {
                updateVisibleTools()
                updateSuggestionBar()
            }
        }
        let fills = fillsAvailableWidth
        if viewState.fillsAvailableWidth != fills { viewState.fillsAvailableWidth = fills }
    }

    /// 행 간격 — `KeyboardLayoutView`와 같은 값이어야 한다. 좌우 여백·키 간격은
    /// `KeyboardMetrics`가 계산 안에서 직접 쓴다.
    private static var rowSpacing: CGFloat { KeyboardMetrics.rowSpacing }

    /// 높이 계산에 쓰는 폭. 레이아웃 전(viewDidLoad)에는 뷰 폭이 0이라 화면 폭으로 대신한다.
    private var layoutWidth: CGFloat {
        if view.bounds.width > 0 { return view.bounds.width }
        return view.window?.windowScene?.screen.bounds.width ?? 0
    }

    /// 활성 자판 설정 → JamoSource. 조립 지점의 유일한 자판 분기다.
    private static func makeHangulSource(for settings: KeyboardSettings) -> JamoSource {
        switch settings.activeHangulLayout {
        case .dubeolsik:
            return DubeolsikSource()
        case .cheonjiin:
            return CheonjiinSource(timeout: settings.cheonjiinTimeout)
        case .danmoeum:
            return DanmoeumSource(timeout: settings.danmoeumTimeout)
        case .naratgeul:
            return NaratgeulSource()   // 연타 시간 없음 — 획추가·쌍자음은 키로 한다
        }
    }

    // MARK: - 키 피드백 (PDR height-scale-and-feedback · feedback-intensity)

    /// `.medium` 고정 + `impactOccurred(intensity:)`로 세기 조절 — 스타일을 바꾸면 질감이 달라져
    /// 슬라이더가 단조롭지 않다. 기본 0.6이 이전 `.light` 1.0과 비슷한 체감.
    private lazy var hapticGenerator = UIImpactFeedbackGenerator(style: .medium)

    /// 번들 클릭음 플레이어 — 소리 크기 조절을 위해 시스템 `playInputClick` 대신 자체 재생한다.
    /// 만들지 못하면(리소스 누락·세션 실패) `playInputClick`으로 폴백한다.
    private var clickPlayer: AVAudioPlayer?
    private var clickPlayerFailed = false

    /// 소리가 켜져 있으면 플레이어를 준비해 첫 키의 지연을 없앤다 (등장 시 호출).
    private func prepareClickPlayerIfNeeded() {
        guard settings.keySoundEnabled else {
            clickPlayer = nil  // 꺼졌으면 메모리에서 내린다
            return
        }
        if clickPlayer == nil, !clickPlayerFailed {
            guard let url = Bundle.main.url(forResource: "key_click", withExtension: "wav") else {
                clickPlayerFailed = true
                return
            }
            do {
                // ambient + mixWithOthers: 호스트 앱의 음악을 끊지 않고, 무음 스위치를 따른다
                try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                let player = try AVAudioPlayer(contentsOf: url)
                player.numberOfLoops = 0
                clickPlayer = player
            } catch {
                clickPlayerFailed = true
                return
            }
        }
        clickPlayer?.volume = Float(settings.clampedKeySoundVolume)
        clickPlayer?.prepareToPlay()
    }

    /// 자판 키 **터치다운**에만 (백스페이스 반복 포함) — 툴바·칩·이모지 그리드 탭은 제외
    /// (애플 기본 키보드와 같은 감각, 리뷰 반영: 릴리스 시점이면 소리가 한 박자 늦다).
    private func playKeyFeedback() {
        // 진동은 Full Access 없이 동작하지 않는다 (하드 제약) — 조용히 생략
        if settings.hapticEnabled, hasFullAccess {
            hapticGenerator.impactOccurred(intensity: settings.clampedHapticIntensity)
            hapticGenerator.prepare()
        }
        if settings.keySoundEnabled {
            if let clickPlayer {
                // 연타 시 직전 소리를 처음부터 다시 — 40ms 클릭이라 겹침이 들리지 않는다
                clickPlayer.currentTime = 0
                clickPlayer.play()
            } else {
                // 폴백 — 시스템 설정 > 사운드 > 키보드 클릭이 켜져 있을 때만 난다 (크기 조절 불가)
                UIDevice.current.playInputClick()
            }
        }
    }

    /// 높이 제약과 SwiftUI 상태를 함께 갱신한다. 폭이 바뀌거나(회전·Split View)
    /// 자판의 기준 열 수가 바뀔 때(자판 전환·숫자 패드) 부른다.
    private func applyKeyboardHeight(layoutNow: Bool = true) {
        updateHeight(layoutNow: layoutNow)
        let height = keyboardAreaHeight
        if let viewState, viewState.keyboardHeight != height { viewState.keyboardHeight = height }
    }

    /// 키보드 뷰가 실제로 차지해야 하는 총 높이 — 툴바 + 자판 + 하단 여백.
    /// 입력 뷰 제약과 SwiftUI 호스트 높이가 **같은 값**을 봐야 한다.
    private var totalKeyboardHeight: CGFloat {
        KeyboardRootView.toolbarHeight + keyboardAreaHeight + Self.keyboardBottomPadding
    }

    /// 툴바 + 자판 높이. 시스템 제약과의 충돌을 피하려 999 우선순위.
    ///
    /// **제약을 언제 만드는가는 `pinHeightBeforeWindow`가 정한다** (`applyHeightConstants` 참조) —
    /// `pinHeightBeforeWindow`가 켜져 있으면 창이 붙기 전 `viewDidLoad`에서도 만든다. 세로 아이폰에서는
    /// 그 값이 곧 최종값이고, 가로·아이패드는 화면 절반 상한을 모른 채 건 값이라 첫 레이아웃에서 한 번
    /// 바로잡힌다(첫 `viewWillLayoutSubviews`가 첫 렌더보다 앞선다 — 실기 실측: willLayout 24ms · 첫 렌더 39ms).
    ///
    /// 시스템이 이 값을 곧바로 반영하지도 않는다 — 등장 직전 입력 뷰를 제 기본 높이(실기에서는
    /// **화면 전체 852pt**)로 30~70ms 잡는다. 그 구간에도 자판이 흔들리지 않도록 SwiftUI 호스트를
    /// **아래 기준 고정 높이**로 묶고(`installKeyboardView`), 입력 뷰가 자판 사각형 밖을 칠하지
    /// 못하게 막는다(`ClickableInputView`).
    private func updateHeight(layoutNow: Bool = true) {
        applyHeightConstants()
    }

    /// 실제 값 갱신.
    private func applyHeightConstants() {
        let total = totalKeyboardHeight
        if let heightConstraint {
            if heightConstraint.constant != total { heightConstraint.constant = total }
        } else if view.window != nil || Self.pinHeightBeforeWindow {
            // **창이 붙기 전에도 만든다** (`pinHeightBeforeWindow`).
            // 애플 문서상 커스텀 키보드의 세로 크기는 이 제약으로 준다. 제약이 없으면
            // 등장 초기 레이아웃이 "높이를 모르는 상태"로 돈다(실기 `#heightPinned` 전부 −1).
            // 세로 아이폰에서는 이 값이 곧 최종값이고(상한에 걸리지 않는다), 가로·아이패드에서
            // 상한에 걸리는 경우는 첫 `viewWillLayoutSubviews`(첫 렌더 전)에서 바로잡힌다.
            let constraint = view.heightAnchor.constraint(equalToConstant: total)
            constraint.priority = .init(999)
            constraint.isActive = true
            heightConstraint = constraint
        }
        if let hostHeightConstraint, hostHeightConstraint.constant != total {
            hostHeightConstraint.constant = total
        }
        (view as? ClickableInputView)?.preferredHeight = total
        exitTrace.heightApplied(total, width: view.bounds.width, screenWidth: ExitTraceHooks.screenWidth(of: view))
    }
}

// MARK: - 어댑터

/// 클릭음(`UIDevice.playInputClick`)이 나려면 루트 입력 뷰가 이 프로토콜을 채택해야 한다.
private final class ClickableInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }

    /// 마지막 터치의 히트 테스트 자리(창 좌표) — 판 안 누름의 자리를 알려고 적기만 한다(`PanelTapKeyGuard`, v1.6.0).
    /// 둘째 누름의 히트 테스트가 덮으므로 판 누름을 알리는 순간(`onPanelTap`) VC가 옮겨 적는다. 메모리에만 둔다(저장·로그·분석 없음)
    private(set) var lastTouchLocation: CGPoint?

    /// 결과는 `super` 그대로다 — 인식기를 더하지 않아 칩·단추·키의 반응 경로가 바뀌지 않는다
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches { lastTouchLocation = convert(point, to: nil) }
        return super.hitTest(point, with: event)
    }

    /// 키보드가 실제로 차지해야 하는 높이.
    ///
    /// 시스템은 등장 직전 입력 뷰를 **제 기본 높이**로 한두 패스 잡는다(아이폰 17 Pro 세로 실측
    /// 444pt — 우리 설정과 무관한 고정값). 그 패스에서 배경색이 자판 위 빈 영역까지 덮으면
    /// 화면 절반짜리 판이 한 프레임 번쩍인다. 그리는 영역을 **아래에서 이 높이만큼**으로 잘라
    /// 어느 패스에서도 자판 사각형 밖을 칠하지 않게 한다.
    var preferredHeight: CGFloat = 0 {
        didSet {
            guard preferredHeight != oldValue else { return }
            setNeedsLayout()
        }
    }

    /// 자판 사각형에 칠할 테마 색. **크기가 맞을 때만** 실제로 칠한다 — 시스템이 이 뷰를
    /// 화면 전체 높이로 잡는 구간(실기 852pt·30~70ms)에 칠하면 화면을 덮는 판이 된다.
    /// 칠하지 않는 배경이면 눈에 안 보이는 색이 오고(`KeyboardBackdrop.inputViewColor`), 그 색은 작게 잡힌 때에도 깐다.
    var themeBackground: UIColor? {
        didSet { setNeedsLayout() }
    }

    /// 배경색의 모서리 반지름(`KeyboardBackdrop.cornerRadius`). SwiftUI 배경과 같은 원호(`.circular`)다.
    /// 배경 층만 둥글어진다: `masksToBounds`를 켜지 않으므로 키·확대 미리보기는 잘리지 않고 따로 그리는 비용도 없다.
    var backgroundCornerRadius: CGFloat = 0 {
        didSet {
            guard backgroundCornerRadius != oldValue else { return }
            layer.cornerRadius = backgroundCornerRadius
            setNeedsLayout()
        }
    }

    /// 배경 모양 — 작게 잡힌 때에도 색을 깔지 묻는다(`KeyboardBackdrop.fillsUndersizedInputView`)
    var backdrop: KeyboardBackdrop = .square {
        didSet { if backdrop != oldValue { setNeedsLayout() } }
    }

    /// 칠한 색이 이 뷰의 네모를 빈틈없이 덮는가(`KeyboardBackdrop.isOpaque`)
    var isBackdropOpaque = false {
        didSet { if isBackdropOpaque != oldValue { setNeedsLayout() } }
    }

    private let bottomMask = CALayer()

    /// **15차** — 과대 구간에 실제로 칠할 **불투명** 테마 색. 테마 색을 아직 못 받았거나
    /// 알파를 못 읽으면 `nil`을 돌려 **거짓으로 불투명을 선언하지 않게** 한다
    /// (검증자가 본 "opq=1인데 bgA=−1" 모순을 만들지 않는다).
    private var opaqueThemePaint: UIColor? {
        guard isBackdropOpaque, let base = themeBackground else { return nil }
        let resolved = base.resolvedColor(with: traitCollection)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a), a > 0 else { return nil }
        return UIColor(red: r, green: g, blue: b, alpha: 1)
    }


    override func layoutSubviews() {
        super.layoutSubviews()
        // 마스크는 애니메이션 대상이 아니다 — 등장 중 한 프레임 늦으면 의미가 없다
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // 높이가 맞는 평상시에는 마스크를 걸지 않는다 — 마스크는 오프스크린 합성을 부르므로
        // 키 입력마다 다시 그리는 자판에 상시로 얹을 것이 아니다.
        let sized = preferredHeight > 0 && abs(bounds.height - preferredHeight) <= 0.5
        // **15차 — 과대 구간에서는 자르지 않고 실제로 칠한다.**
        // 시스템이 입력 뷰를 우리 높이보다 **크게** 잡는 구간(실기 852pt)이 여기다.
        // 예전에는 배경을 `.clear`로 두고 바닥 기준 마스크로 위를 잘라 냈다 —
        // 그래서 H1이 호스트를 852pt로 키워도 화면에 닿는 높이는 310pt 그대로였다.
        let oversized = preferredHeight > 0 && bounds.height > preferredHeight + 0.5
        if KeyboardViewController.unmaskWhileOversized, oversized {
            if layer.mask != nil { layer.mask = nil }          // 자르지 않는다
            // **16차** — 칠하지도 않는다. 투명한 채로 두면 컴포지터가 그 자리에 시스템 백드롭을 그린다.
            // 15차는 여기서 불투명 테마색을 칠했고, 그것이 검증자가 실측한 555pt 단색의 한 축이다.
            let paint: UIColor?
            if KeyboardViewController.transparentAboveContent {
                // ★★★ **17라운드를 닫은 자리다 (2026-09-22). 여기를 고치려는 사람은 먼저 읽어라.**
                //
                // 2026-09-09~11에 10~16차로 일곱 번 연속 실패했고, 마지막 판정은
                // 「16차도 실패, 1.0.1로 내리고 출시」였다. 그런데 **그 판정이 틀렸다.**
                //
                // ## 어떻게 알았나 — 마젠타 센티널 (2026-09-22 실기)
                //
                // 17라운드 내내 못 가른 것이 하나 있었다: **과대 구간(852pt)의 그 판이
                // 우리가 칠한 것인가, 시스템 백드롭인가.** 눈으로는 26~150ms 사건의 투과
                // 여부를 판별할 수 없어서 아무도 답하지 못했다.
                //
                // 그래서 이 줄을 `paint = .magenta` 하나로 바꿔 실기(iPhone 15 Pro)에 설치했다.
                //
                //   결과 ① 자홍색이 **보였다** → 이 분기가 그 555pt를 **칠하는 자리**다.
                //          (같은 결과로 「SwiftUI `KeyboardRootView`의 배경이 새어 칠한다」는
                //           가설이 죽었다 — 그렇다면 UIKit 자홍색이 뒤에 깔려 안 보였을 것이다)
                //   결과 ② `paint = nil`인 빌드에서는 그 자리에 **뒤 글자가 흐릿하게 비쳤다.**
                //          → 반투명 → **iOS 키보드 백드롭** → Gboard가 보여 주는 그 정상 등장이다.
                //
                // ## 결론 — 여기에 **칠할 것이 없다**
                //
                // 852pt 과대 구간 자체는 OS 공통이라 없앨 수 없다(글쇠·Gboard·네이버 셋 다
                // 과대 목표가 정확히 「최종 +228pt」이고, 시작은 우리가 오히려 빠르다 — 실기 계측).
                // 그 구간에 **아무 불투명 표면도 내놓지 않는 것**이 정답이고, 그러면 컴포지터가
                // 그 자리에 시스템 백드롭을 그린다. 그것이 지금 상태다.
                //
                // ★ **그러므로 `nil` 말고 다른 것을 칠하지 마라.** 15차가 여기에 불투명 테마색을
                // 칠했고 그것이 검증자가 실측한 555pt 단색의 한 축이었다. 되돌아가는 길이다.
                //
                // 근거 전문: docs/v1.1.0/release/flicker-resolved-2026-09-22.md
                paint = nil                                   // 진짜 투명 — 단색 금지

            } else {
                paint = opaqueThemePaint                      // 15차 동작
            }
            if backgroundColor != paint { backgroundColor = paint }
            // 실제로 불투명하게 칠했을 때만 불투명이라고 선언한다.
            // 16차에서는 칠하지 않으므로 `isOpaque`도 거짓이다 — 그래야 컴포지터가 뒤를 그린다.
            let reallyOpaque = (paint != nil)
            if isOpaque != reallyOpaque { isOpaque = reallyOpaque }
            return
        }
        // 테마 색은 크기가 맞을 때만 칠한다. 마스크와 중복이지만 의도적이다 — 한 겹에만 기대지 않는다.
        // 안 보이는 색은 작게 잡힌 때에도 깐다 — 이때 투명하면 빈자리 누름이 사라진다.
        // 한 번 정하고 읽기만 한다 — `var`일 이유가 없다(`let`).
        let filled = sized || backdrop.fillsUndersizedInputView(height: bounds.height, preferredHeight: preferredHeight)
        let wanted: UIColor = filled ? (themeBackground ?? .clear) : .clear
        if backgroundColor != wanted { backgroundColor = wanted }
        // `UIInputView`는 자기를 불투명으로 표시한다. 마스크를 건 채 불투명이라고 말하는 것은
        // 모순이라 합성기가 잘려 나간 자리를 어떻게 그릴지 보장하지 못한다 — 크기가 어긋난
        // 동안에는 불투명 주장을 내린다. 칠하지 않거나 모서리를 비울 때도 마찬가지다.
        let opaque = sized && isBackdropOpaque
        if isOpaque != opaque { isOpaque = opaque }
        guard preferredHeight > 0, !sized else {
            if layer.mask != nil { layer.mask = nil }
            return
        }
        // **여기는 Slide Over 경로다** (`unmaskWhileOversized`가 켜져 있으면 과대 구간은 위에서
        // 이미 돌아갔다). 시스템이 입력 뷰를 우리 높이보다 **작게** 잡는 경우 —
        // 넘치는 콘텐츠가 호스트 앱 위로 새지 않게 bounds로 자른다.
        // 그 경우 `visible == bounds.height`라 이 마스크는 곧 bounds 전체다(위를 잘라내지 않는다).
        let visible = min(preferredHeight, bounds.height)
        bottomMask.backgroundColor = UIColor.black.cgColor
        bottomMask.frame = CGRect(x: 0, y: bounds.height - visible,
                                  width: bounds.width, height: visible)
        if layer.mask !== bottomMask { layer.mask = bottomMask }
    }
}

/// `UITextDocumentProxy` → `TextOutput`. KeyboardCore가 UIKit을 모르게 하는 경계.
private final class ProxyTextOutput: TextOutput {
    private weak var controller: KeyboardViewController?

    init(controller: KeyboardViewController) {
        self.controller = controller
    }

    func insertText(_ text: String) {
        controller?.textDocumentProxy.insertText(text)
    }

    func deleteBackward(_ count: Int) {
        guard let proxy = controller?.textDocumentProxy else { return }
        for _ in 0..<count { proxy.deleteBackward() }
    }

    /// K4 — 선택 영역 유무만 낸다(글자는 넘기지 않고 어디에도 남기지 않는다 — 보안 규칙). `selectedText`는 프록시의 기본 읽기라
    /// 전체 접근과 무관하다(Apple 「Creating a custom keyboard」의 프록시 예제, 전체 접근 문서가 묶는 목록에 없음 — Context7 2026-10-08)
    var hasSelectedText: Bool {
        controller?.textDocumentProxy.selectedText?.isEmpty == false
    }

    /// B2-C — ⏎·⌫ 앞뒤 관찰 읽기. `InputController`가 메모리에서 비교만 한다(로그·파일·네트워크 없음 — 보안 규칙).
    /// secure 입력란은 읽지 않는다(`documentTailForSync`와 같은 규칙)
    var documentContextBeforeInput: String? {
        guard let controller, !controller.isSecureField else { return nil }
        return controller.textDocumentProxy.documentContextBeforeInput
    }

    /// 겹치는 앞부분은 남기고 다른 뒷부분만 지우고 넣는다(v1.6.0 — 계산은 KeyboardCore `ReplacementTrim`). 두 글은 메모리에서 견주기만 한다
    func replaceBackward(_ deleted: String, with inserted: String) {
        let plan = ReplacementTrim.plan(deleting: deleted, inserting: inserted)
        deleteBackward(plan.deleteCount)
        if !plan.insertion.isEmpty { insertText(plan.insertion) }
    }
}

/// 칩 확인의 키보드 쪽 — 커서 옮기기, 커서 주변 글 읽기, 시간 재기만 한다(판정은 KeyboardCore `CursorCheckCoordinator`).
/// 읽은 글은 확인 장치가 메모리에서 견주기만 한다 — 로그·파일·네트워크로 내보내지 않는다(보안 규칙). 비밀번호 칸은 읽지 않는다
@MainActor
private final class ProxyCursorCheckHost: CursorCheckHost {
    private weak var controller: KeyboardViewController?

    init(controller: KeyboardViewController) {
        self.controller = controller
    }

    func moveCursor(by offset: Int) {
        controller?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    func readCursorContext() -> CursorContext? {
        guard let controller, !controller.isSecureField else { return nil }
        let proxy = controller.textDocumentProxy
        return CursorContext(before: proxy.documentContextBeforeInput ?? "", after: proxy.documentContextAfterInput ?? "",
                             hasSelection: proxy.selectedText?.isEmpty == false)
    }

    /// 프록시에서 바로 읽지 않는다 — 비어 있으면 키보드가 죽는다(VC의 `documentIdentifier`)
    var currentDocumentIdentifier: UUID? { controller?.cursorCheckDocumentIdentifier() }

    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            action()
        }
    }
}

/// 지구본 키 — 시스템 요건. `handleInputModeList`에 연결된 UIKit 버튼이어야
/// 길게 눌러 키보드 목록을 띄우는 표준 동작이 나온다.
private struct InputModeSwitchButton: UIViewRepresentable {
    weak var controller: UIInputViewController?
    /// 그림 색 — 다른 키와 같은 테마의 키 글자색. 테마나 화면 밝기가 바뀌면 `updateUIView`로 다시 온다
    let color: Color

    func makeUIView(context: Context) -> UIButton {
        let button = GuardedInputModeButton(type: .system)
        button.acceptsPress = { [weak controller] location in
            (controller as? KeyboardViewController)?.acceptsKeyPress(at: location) ?? true
        }
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        if let controller {
            button.addTarget(controller,
                             action: #selector(UIInputViewController.handleInputModeList(from:with:)),
                             for: .allTouchEvents)
        }
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {
        uiView.tintColor = UIColor(color)
    }
}

/// 숫자 패드의 지구본 단추 — 키캡 터치 층을 지나지 않으므로 같은 판정을 여기서 한다(v1.6.0, PDR `key-after-panel-tap.md` 4절).
/// 판을 닫은 누름의 둘째 누름이면 그 터치를 `super`에 넘기지 않는다 — 넘기면 `handleInputModeList`가 짧은 탭을 다음 키보드로,
/// 길게 누르기를 키보드 목록으로 판정한다. **그 터치의 움직임·끝·취소도 넘기지 않는다**(시작 없는 끝을 받지 않게)
private final class GuardedInputModeButton: UIButton {

    /// 닿은 자리(창 좌표)의 누름을 받나 — 닿을 때 한 번 묻는다
    var acceptsPress: ((CGPoint) -> Bool)?
    /// 넘기지 않은 터치 — 손을 뗄 때까지 버린다
    private var refused: Set<ObjectIdentifier> = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let passed = touches.filter { touch in
            // 새로 닿은 터치다 — 끝을 못 받고 남은 옛 표시(같은 객체를 다시 쓴 경우)는 지우고 다시 묻는다
            refused.remove(ObjectIdentifier(touch))
            guard acceptsPress?(touch.location(in: nil)) ?? true else {
                refused.insert(ObjectIdentifier(touch))
                return false
            }
            return true
        }
        guard !passed.isEmpty else { return }
        super.touchesBegan(passed, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let passed = touches.filter { !refused.contains(ObjectIdentifier($0)) }
        guard !passed.isEmpty else { return }
        super.touchesMoved(passed, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let passed = forgetting(touches)
        guard !passed.isEmpty else { return }
        super.touchesEnded(passed, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        let passed = forgetting(touches)
        guard !passed.isEmpty else { return }
        super.touchesCancelled(passed, with: event)
    }

    /// 끝난 터치 가운데 넘긴 것만 남기고, 버린 것은 잊는다
    private func forgetting(_ touches: Set<UITouch>) -> Set<UITouch> {
        touches.filter { refused.remove(ObjectIdentifier($0)) == nil }
    }
}

/// 외부 채움글 읽기 결과의 캐시 키 — 세대 둘 + 켜진 내장(baseline에 든다)
private struct SnippetSourcesKey: Equatable {
    var userSnippetsGeneration: Int
    var packsGeneration: Int
    var builtInDisabled: Set<String>
}
