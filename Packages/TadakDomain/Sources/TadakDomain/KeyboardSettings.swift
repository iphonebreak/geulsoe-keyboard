import Foundation

/// 설정 앱과 키보드 익스텐션이 공유하는 설정 스키마.
///
/// **동기화 방향은 단방향이다.** 설정 앱이 App Group에 쓰고, 키보드는 읽기만 한다.
/// App Group은 Full Access 없이도 **읽기**가 되기 때문에, 이 방향을 지키는 한
/// 사용자가 전체 접근을 꺼도 설정이 정상 반영된다. 익스텐션에서 쓰기를 추가하는 순간
/// 권한 분기가 따라붙으므로, 새 필드를 넣을 때 어느 쪽이 쓰는지 먼저 정한다.
public struct KeyboardSettings: Codable, Equatable, Sendable {

    // MARK: 자판

    public var enabledHangulLayouts: [HangulLayout]
    public var activeHangulLayout: HangulLayout
    /// 사용 안 함 — `keyboardHeightScale`로 대체됐다 (호환·마이그레이션 초기값용으로만 남긴다).
    public var keyboardHeight: KeyboardHeight
    /// 자판 높이 배율 (기본 1.0). 자판 216pt × 배율, 숫자 줄 44pt × 배율.
    /// 범위·clamp는 `heightScaleRange`/`clampedHeightScale`로 앱·익스텐션이 공유한다.
    public var keyboardHeightScale: Double

    /// 높이 배율 허용 범위 (설정 슬라이더·익스텐션 계산 공통 SSOT).
    public static let heightScaleRange: ClosedRange<Double> = 0.8...1.2

    /// 범위 밖 저장값(외부 쓰기 등)을 방어한 배율.
    public var clampedHeightScale: Double {
        min(max(keyboardHeightScale, Self.heightScaleRange.lowerBound), Self.heightScaleRange.upperBound)
    }
    /// 천지인 토글 확정까지 기다리는 시간(초)
    public var cheonjiinTimeout: TimeInterval
    /// 단모음 연타 승격(ㄱㄱ→ㄲ, ㅏㅏ→ㅑ)을 인정하는 시간(초)
    public var danmoeumTimeout: TimeInterval
    public var showsKeyPreview: Bool
    public var autoCapitalization: Bool
    /// 스페이스 두 번으로 마침표 입력
    public var doubleSpacePeriod: Bool
    /// 자판 상단 숫자 줄 (두벌식·단모음·쿼티 — 천지인·기호 제외, PDR toolbar-tools)
    public var numberRowEnabled: Bool
    /// 문자 키를 길게 눌러 기호 입력 (Gboard 배열 — 두벌식·단모음·쿼티, 천지인·기호 제외, PDR long-press-symbols).
    /// 기본 켬. 끄면 키 귀퉁이 힌트도 함께 사라진다.
    public var longPressSymbolsEnabled: Bool
    /// 숫자·기호 자판 모양 (v1.2.0, PDR `number-symbol-keypad.md`). **기본 쿼티형** — 기존 사용자는 그대로다.
    /// 키패드형이면 「123」이 숫자 페이지(3×4 + 연타 키 `.,*/`·`-+`)로 들어가고 기호 3페이지까지 한 키로 순환한다.
    /// 문자 키 길게 누르기 기호는 **스타일과 무관하게** 쿼티형 기호 자판에서 파생된다.
    public var symbolKeyboardStyle: SymbolKeyboardStyle

    // MARK: 자판 위치 (v1.5.0 W·P — PDR `wide-screen-keypad.md` 5절)

    /// 설정 앱에서 고른 자판 위치(기본 끔 = 꽉 채움). **키보드가 실제로 쓰는 값은 아니다** — 키보드는 툴바 「한 손 키보드」 도구로 옮긴 값을
    /// 자기 전용 컨테이너에 따로 기억하고, `KeypadPositionResolver.resolve`가 둘 중 마지막으로 고른 쪽을 고른다.
    /// 한쪽 위치를 쓸 수 없는 화면이면 저장값은 두고 꽉 채워 그린다(W4 — KeyboardCore `KeypadPlacementRule`).
    public var keypadPosition: KeypadPosition
    /// 설정 앱에서 **고를 때마다 +1**(같은 값을 다시 골라도 — `withKeypadPositionChosen`). 키보드 기억의 `seenRevision`과
    /// 「≠」이면 앱 값이 이긴다. 설정을 기본값으로 되돌리는 경로가 생기면 0으로 되돌리지 말고 **이전 값 + 1**로 올린다 —
    /// 키보드가 0을 본 기억을 들고 있으면 0 == 0이라 키보드 값이 이긴다.
    public var keypadPositionRevision: Int
    /// 작은 키패드 폭 단계(v1.5.0 14절 R4·R5, 기본 보통). **앱에서만 바꾼다** — 앱 → 키보드 읽기라 번호·거울·키보드 기억이 없다.
    /// 실제 폭은 KeyboardCore `KeypadPlacementRule`이 화면 판정과 함께 낸다.
    public var keypadWidthLevel: KeypadWidthLevel

    // MARK: 툴바

    public var suggestionsEnabled: Bool
    /// 추천단어 줄에 이모지 칩(`[🚗 자동차]`·`[🚗]`)을 함께 띄울지 (기본 켬, v1.3.0 ⑤ — PDR `emoji-word-suggestion.md`
    /// Q6·D1·D2). **추천단어(`suggestionsEnabled`)가 켜져 있을 때만 뜻이 있다** — 꺼져 있으면 설정 화면이 흐리게
    /// 비활성으로 보여 주고 값은 지킨다. 전체 접근 불필요(번들 사전 읽기뿐). 기본 켬은 출시 게이트(5-2절) 조건부다.
    public var emojiWordSuggestionsEnabled: Bool
    /// 복사한 인증번호를 툴바 칩으로 제안. **전체 접근이 있어야만 동작한다** —
    /// 없으면 조용히 비표시 (PDR verification-code-paste).
    public var verificationCodeSuggestionsEnabled: Bool
    /// 복사한 **일반 텍스트**를 툴바 칩으로 제안할지 (기본 켬, 2026-09-15 사용자 결정).
    ///
    /// `verificationCodeSuggestionsEnabled` 와 **따로 둔다.** 성격이 다르다 —
    /// 인증번호 칩은 숫자만 보이지만 이쪽은 **복사한 내용이 그대로 보인다.**
    /// 하나로 묶으면 "인증번호만 원하는" 사용자가 내용 노출을 끌 방법이 없어진다
    /// (설계 `docs/v1.0.0/design-reviews/paste-chip-plan.md` C-5).
    public var pasteSuggestionEnabled: Bool
    /// 클립보드 기록(툴바 클립보드 도구). 끄면 저장분을 즉시 삭제한다 — 보안 규칙 조항.
    /// 전체 접근 필요 (PDR clipboard-history).
    public var clipboardHistoryEnabled: Bool
    /// 추천단어 학습 초기화 신호. 앱이 저장소를 비우며 +1 하면, 키보드가 설정 재로드에서
    /// 변화를 보고 엔진을 재생성한다(세션 메모리 폐기). 저장소만 비우면 살아 있는
    /// 프로세스가 다음 학습 때 옛 단어를 되살린다 — PDR settings-app 결정 4.
    public var learningResetToken: Int
    /// 채움글(단축어 → 전문 자동완성) 전체 스위치.
    public var snippetsEnabled: Bool
    /// 성경 채움글 삽입 시 머리말을 앞에 넣을지 (기본 켬). 설정 앱 성경 팩 상세의 스위치 (2026-09-07).
    /// 머리말은 사용자가 친 단축어 원문 그대로다 — `창세기 1장 1절`을 쳤으면 `[창세기 1장 1절] ` (2026-09-14).
    public var bibleSnippetPrefixEnabled: Bool
    /// 이모지 「최근 사용」을 기억할지 (기본 켬, v1.2.0 ⑤ — PDR `emoji-recent-persist.md`).
    /// 기록은 **키보드 전용 컨테이너**에 있어 앱이 직접 못 지운다 — 끌 때 `emojiHistoryResetToken`을 올리면
    /// 키보드가 다음에 뜰 때(또는 다음 이모지 탭 때) 스스로 비운다.
    public var emojiHistoryEnabled: Bool
    /// 이모지 기록 초기화 신호 — `learningResetToken`과 같은 방식. 끄면 +1.
    public var emojiHistoryResetToken: Int
    /// 키보드가 종료 흔적(「열린 표시」·종료 의심 기록·카운터)을 만들어도 되는가 (기본 켬, 1.3.2 백로그 14 (가), 보안 규칙 N21).
    /// 설정 화면 스위치가 아니다 — 앱이 **이전 버전에서 이용 분석을 끈 선택**을 여기에 옮겨 적는다(PDR `keyboard-crashlytics.md` 2-8 ①).
    /// 키보드는 `false`를 읽으면 표시·대기·카운터를 지우고 새로 만들지 않는다. 앱→키보드 읽기라 전체 접근과 무관하다.
    public var keyboardExitTraceEnabled: Bool
    /// 「키보드 크래시 보고」 — 키보드 Crashlytics 스위치 (**기본 켜짐** — 사용자 결정 2026-10-26, 1.3.2 백로그 14 (나), 보안 규칙 N4′ ②).
    /// 키가 없는 옛 저장분(1.3.1 이하)도 켜짐으로 읽는다 — **이전 버전에서 이용 분석을 끈 사용자도 켬**(아래 독립 참조).
    /// 설정 앱 개인정보 처리방침 화면 「키보드 크래시 보고」 절의 스위치다. 키보드는 이것 ∧ 전체 접근 ∧ 번들 설정 파일이 모두 있을 때만 SDK를 시작한다
    /// (판정 KeyboardCore `KeyboardCrashReportGate`, 시작은 `Keyboard/KeyboardDiagnostics.swift`). **스택 전송만 제어한다** —
    /// 종료 흔적(`keyboardExitTraceEnabled`)과 무관하고, 앱의 옛 `AnalyticsConsent.crashlyticsEnabled`와도 독립이다(PDR 5-3).
    public var keyboardCrashReportEnabled: Bool
    /// 끈 내장 채움글 팩 id 목록 (`"bible"`, `"anthem"`). 옵트아웃이라 새 팩은 기본 켬.
    public var disabledSnippetPacks: [String]
    /// 날짜·시간 채움글 팩의 출력 형식 (v1.2.0, PDR `date-snippet-pack.md` 4절). 기본 **규범형**.
    /// 팩 켜기/끄기는 다른 팩과 같이 `disabledSnippetPacks`의 `"date"`로 한다.
    public var dateSnippetStyle: DateSnippetStyle

    /// 성경 키워드 검색(툴바 배지 + 구절 패널). **기본값은 꺼짐**(사용자 결정 2026-09-19).
    ///
    /// ## ★ 왜 `ToolbarTool` 케이스가 아니라 독립 `Bool`인가
    ///
    /// `disabledTools`가 **옵트아웃**이라(끈 것만 담는다) 새 케이스를 더하면
    /// **기존 사용자 전원에게 기본 켬**으로 나타난다 — 저장분 4종으로 돌려서 확인했다(반론자1 B-3).
    /// 「기본 꺼짐」 결정과 정면으로 어긋난다.
    ///
    /// 독립 `Bool`이면 디코더의 `decodeIfPresent` + 기본값 패턴이 그대로 먹어
    /// **구 저장분은 자동으로 꺼짐**으로 읽힌다. 마이그레이션 플래그가 필요 없는 이유다
    /// (`toolOrderMigratedV101` 같은 것을 또 만들지 않는다).
    public var bibleSearchEnabled: Bool
    public var defaultToolbarMode: ToolbarMode
    /// 사용 안 함 — `disabledTools`로 대체됐다. 화이트리스트는 새 도구가 구 저장분에서
    /// 조용히 꺼지는 문제가 있다 (PDR toolbar-tools 결정 2). 디코딩 호환용으로만 남긴다.
    public var enabledTools: [ToolbarTool]
    /// 끈 툴바 도구 목록 — 옵트아웃이라 새 도구는 기본 켬. **단 한 손 키보드·구절 찾기는 기본 꺼짐**(`defaultDisabledTools`, 2026-12-08 사장님 결정).
    /// 2026-12-08부터 구절 찾기도 여기로 넣고 뺀다(예전에는 채움글 > 성경 스위치가 칸을 정했다 — `ToolbarTool.bibleSearch` 주석).
    public var disabledTools: [ToolbarTool]
    /// 툴바 도구 표시 순서 (사용자 편집 가능). 목록에 없는 도구는 `orderedTools`가 뒤에 붙인다 —
    /// 새 도구가 추가돼도 구 저장분에서 사라지지 않는다.
    public var toolOrder: [ToolbarTool]
    /// 툴바 **2페이지**에 있는 도구 (v1.5.0, PDR `docs/v1.5.0/design-reviews/toolbar-pages.md`).
    ///
    /// **집합**이다 — 페이지 안 순서는 `toolOrder`가 정한다. 여기 없는 도구는 1페이지다(미래의 새 도구도 1페이지 끝 —
    /// `orderedTools`의 보정 그대로). 두 목록으로 나누지 않은 이유: 이관·`orderedTools`·`mergingHiddenTools`가 전부
    /// 한 줄 순서를 전제로 시험에 잠겨 있고, 집합 하나면 「한 도구는 한 페이지에만」이 구조로 보장된다.
    /// 키가 없는 옛 저장분은 기본값(`defaultSecondPageTools`)으로 읽혀 **이관 플래그가 필요 없다**(출시된 판에는 한 손 키보드 도구가 없었다).
    /// 그 옛 저장분은 한 손 키보드가 꺼짐으로 읽힌다(디코더 `init(from:)`의 2026-12-08 주석 참조).
    public var secondPageTools: [ToolbarTool]
    /// ★ 툴바 **고정 칸 배치** — 두 페이지 × 6칸, 칸마다 도구 또는 빈칸(v1.5.0, 2026-12-07 사장님 결정 「네이버식 고정 칸」,
    /// PDR `toolbar-pages.md` 「네이버식 고정 칸」). **nil이면 옛 저장 구조(`toolOrder`·`secondPageTools`)에서 앞 칸부터 채워 만든다** —
    /// 옛 저장분·새 설치는 이관 없이 그 배치이고, 설정 앱에서 처음 편집할 때 칸 배치가 저장된다. 읽을 때는 `effectiveToolSlots`를 쓴다.
    public var toolSlots: ToolbarSlots?

    /// 2페이지 기본값 — 한 손 키보드 하나. 1페이지는 1.4.0까지의 여섯 도구 그대로다(사장님 결정 2026-12-04)
    ///
    /// ★ 2026-12-08 개정(사장님 결정 「한손 키보드는 기본적으로 툴바에 두지 말자」): 한 손 키보드는 **기본 꺼짐**(`defaultDisabledTools`)이라
    /// 이 값은 이제 **켰을 때 가는 자리**일 뿐이다 — 기본 상태에서 2페이지는 비어 키보드에 없다(`toolPages`가 빈 페이지를 뺀다).
    /// 비우지 않은 이유: 「기본 순서로 되돌리기」를 한 손 키보드를 켠 채 누르면 이 값이 없을 때 1페이지가 일곱이 되어 내리기가 2페이지로 밀린다.
    public static let defaultSecondPageTools: [ToolbarTool] = [.oneHanded]
    /// 기본으로 꺼진 도구 — 구절 찾기·한 손 키보드(2026-12-08 사장님 결정 — 「한손 키보드는 기본적으로 툴바에 두지 말자」,
    /// 같은 날 「구절 찾기도 … 기본적으로 도구에서는 빠져있도록 하자」). 새 설치가 이 값으로 시작한다(1.4.x 이하 저장분은 디코더가 따로 정한다).
    /// 설정 앱 도구 편집의 아래 목록에는 보이고(툴바에 없어 흐리지 않음), 칸에 놓으면 켜진다.
    /// 그래서 새 설치의 1페이지는 `[◀ ▶ 클립보드 이모지 내리기 빈칸]`, 2페이지는 비어 키보드는 한 페이지다.
    /// 채움글 찾기(v1.6.0)도 처음에는 빼 둔다(사장님 결정 2026-12-17).
    public static let defaultDisabledTools: [ToolbarTool] = [.bibleSearch, .snippetSearch, .oneHanded]
    /// v1.0.1 툴바 순서 1회성 전환을 마쳤는가.
    ///
    /// **한 번 `true`가 되면 `toolOrder`를 다시는 자동으로 건드리지 않는다.** 값 비교만으로
    /// 판단하면, 마이그레이션 뒤 사용자가 스스로 옛 순서로 되돌려 놓았을 때 그것을 "아직
    /// 전환 안 된 구 저장분"으로 오인해 매번 다시 바꿔 버린다(영구 고착).
    public var toolOrderMigratedV101: Bool

    /// v1.1.0에서 `.bibleSearch`를 **도구 순서에 끼워 넣는 전환**을 마쳤는가.
    ///
    /// ## ★ 이 플래그는 **고착 방어가 아니라 기록**이다 — `toolOrderMigratedV101`과 다르다
    ///
    /// v1.0.1 것은 **값 비교**(`toolOrder == legacyDefaultToolOrder`)라 플래그가 없으면
    /// 사용자가 손수 옛 순서로 되돌릴 때마다 다시 덮어쓴다(영구 고착). 그래서 거기선 필수였다.
    ///
    /// 이번 것은 **존재 판정**(`toolOrder.contains(.bibleSearch)`)이라 성질이 다르다 —
    /// **한 번 끼우면 스스로 조건을 거짓으로 만든다.** 사용자가 📖를 맨 앞으로 옮겨 둬도
    /// 여전히 「있다」라서 다시 안 건드린다. 그래서 판정은 플래그를 **보지 않고** 돌리고,
    /// 플래그는 *이 저장분이 전환을 겪었는가*를 **다음 판이 알 수 있게** 남기는 용도다.
    ///
    /// ★ 디코더 기본값은 **반드시 리터럴 `false`**다. `base.`를 쓰면 `.default`가 `true`라
    /// 구 저장분 전부가 「전환 완료」로 읽혀 기록이 거짓이 된다(아래 v1.0.1 주석이 같은 함정을 적는다).
    public var bibleSearchInToolOrderMigrated: Bool

    /// v1.0.0까지의 툴바 기본 순서. **마이그레이션 판정에만 쓴다 — 값을 바꾸지 마라.**
    ///
    /// `ToolbarTool.allCases`로는 이 값을 얻을 수 없다. `dismiss`를 맨 끝으로 옮기는 순간
    /// `allCases`는 새 순서를 돌려주기 때문에, 구 순서는 리터럴로 박아 두어야 한다.
    public static let legacyDefaultToolOrder: [ToolbarTool] =
        [.dismiss, .cursorLeft, .cursorRight, .clipboard, .emoji]

    /// ★ 구 저장분의 `toolOrder`에 `.bibleSearch`를 **이모지 바로 뒤**로 끼운다 (v1.1.0).
    ///
    /// ## 왜 마이그레이션이 **반드시** 필요한가
    ///
    /// `orderedTools`가 빠진 도구를 **무조건 뒤에 붙이므로**, 그냥 두면 현실적인 v1.0.1 저장분
    /// 전부에서 📖이 **맨 끝(내리기 뒤)** 으로 간다. 더 급한 것은 그것이 *화면에만* 있는 값이
    /// 아니라는 점이다 — `ToolbarOrderPreview`가 `orderedTools`를 그대로 `toolOrder`에 되쓰므로
    /// **사용자가 순서 편집을 한 번만 건드리면 끝자리가 영구 저장돼 나중에 못 고친다.**
    ///
    /// ## 왜 「이모지 앵커」인가 — `dismiss` 앵커를 버린 이유
    ///
    /// 「이모지와 내리기 사이」가 기본 자리인데, 둘 중 무엇을 기준으로 삼느냐가 갈린다.
    /// `dismiss` 앵커(내리기 **앞**)는 **내리기를 1번으로 옮겨 둔 사용자**에게서 📖를
    /// **순서의 맨 앞에 꽂는다.** 사용자가 손수 정한 1번 자리를 빼앗는 것이 끝자리보다 나쁘다.
    /// 이모지 앵커는 이모지가 어디 있든 **문자 그대로 그 바로 뒤**라 그런 일이 없다.
    ///
    /// ## 되돌아가는 자리
    ///
    /// 이모지를 끈 사용자도 `toolOrder`에는 이모지가 남아 있다(끔은 `disabledTools`다).
    /// 그래도 방어로 `dismiss` 앞 → 맨 뒤 순으로 물러난다.
    ///
    /// ## 스플라이스 방식을 **쓰지 않았다**
    ///
    /// 「`allCases` 순서를 기준으로 다시 짜기」는 현실 저장분에서 결과가 같지만
    /// **기존 도구의 상대 순서를 바꾼다**(부분 저장분에서 「내리기」가 3번 → 6번).
    /// 사용자가 고른 순서를 건드리지 않는 것이 이 함수의 유일한 목적이다.
    public static func insertingBibleSearch(into order: [ToolbarTool]) -> [ToolbarTool] {
        // ★ 이미 있으면 **그대로 둔다** — 사용자가 옮겨 둔 자리를 되돌리지 않는다.
        //   이 한 줄이 「존재 판정은 스스로 조건을 거짓으로 만든다」의 실체다.
        guard !order.contains(.bibleSearch) else { return order }
        var result = order
        if let emoji = result.firstIndex(of: .emoji) {
            result.insert(.bibleSearch, at: emoji + 1)
        } else if let dismiss = result.firstIndex(of: .dismiss) {
            result.insert(.bibleSearch, at: dismiss)
        } else {
            result.append(.bibleSearch)
        }
        return result
    }

    /// 구 저장분의 `toolOrder`에 `.oneHanded`(한 손 키보드)를 **구절 찾기 바로 뒤**로 끼운다 (v1.5.0, PDR `wide-screen-keypad.md` 14-4절).
    ///
    /// `insertingBibleSearch`와 같은 이유로 필요하다 — 그냥 두면 `orderedTools`가 맨 끝(내리기 뒤)에 붙이고,
    /// 순서 편집을 한 번 건드리면 그 자리가 영구 저장된다. 앵커가 구절 찾기인 이유: 새 설치의 기본 자리(`allCases`)가
    /// 그 바로 뒤라 같은 자리에 맞추고, v1.1.0 이관 뒤로 구절 찾기는 `toolOrder`에 늘 있다(끔은 `toolOrder`가 아니라
    /// `disabledTools` — 2026-12-08 전에는 `bibleSearchEnabled`). 그래도 방어로 이모지 뒤 → 내리기 앞 → 맨 뒤 순으로 물러난다.
    /// **이미 있으면 그대로 둔다** — 사용자가 옮겨 둔 자리를 되돌리지 않는다(존재 판정이라 플래그가 필요 없다).
    /// 툴바 2페이지(`secondPageTools`) 뒤로 이 자리는 **한 줄 순서를 새 설치(`allCases`)와 같게 맞추는 것뿐**이다 —
    /// 한 손 키보드는 2페이지에 있으므로 1페이지 순서에 끼어들지 않는다.
    public static func insertingOneHanded(into order: [ToolbarTool]) -> [ToolbarTool] {
        guard !order.contains(.oneHanded) else { return order }
        var result = order
        if let bible = result.firstIndex(of: .bibleSearch) {
            result.insert(.oneHanded, at: bible + 1)
        } else if let emoji = result.firstIndex(of: .emoji) {
            result.insert(.oneHanded, at: emoji + 1)
        } else if let dismiss = result.firstIndex(of: .dismiss) {
            result.insert(.oneHanded, at: dismiss)
        } else {
            result.append(.oneHanded)
        }
        return result
    }

    /// 구 저장분의 `toolOrder`에 `.snippetSearch`(채움글 찾기)를 **구절 찾기 바로 뒤**로 끼운다(v1.6.0, PDR `snippet-search-tool.md` 7-3절).
    /// 앵커와 물러나는 순서는 `insertingOneHanded`와 같다. 한 손 키보드를 끼운 **뒤에** 부르면 `allCases`와 같은 순서가 된다.
    /// 켜고 끄는 판정은 여기가 아니라 디코더가 끼우기 **전에** 한다
    public static func insertingSnippetSearch(into order: [ToolbarTool]) -> [ToolbarTool] {
        guard !order.contains(.snippetSearch) else { return order }
        let index = order.firstIndex(of: .bibleSearch).map { $0 + 1 }
            ?? order.firstIndex(of: .emoji).map { $0 + 1 }
            ?? order.firstIndex(of: .dismiss)
            ?? order.endIndex
        return order[..<index] + [.snippetSearch] + order[index...]
    }

    /// 저장된 순서 + 누락된 도구(신규) 보정. 중복은 첫 등장만 남긴다.
    public var orderedTools: [ToolbarTool] {
        var seen = Set<ToolbarTool>()
        let ordered = toolOrder.filter { seen.insert($0).inserted }
        return ordered + ToolbarTool.allCases.filter { !seen.contains($0) }
    }

    // MARK: 피드백 — 진동은 Full Access 필요. 소리는 번들 클릭음을 자체 재생한다
    //       (크기 조절 요구 — 시스템 playInputClick은 크기를 못 바꾼다. PDR feedback-intensity)

    public var hapticEnabled: Bool
    /// 진동 세기 0.2~1.0 — `UIImpactFeedbackGenerator.impactOccurred(intensity:)`에 그대로 준다
    public var hapticIntensity: Double
    public var keySoundEnabled: Bool
    /// 클릭음 크기 0.1~1.0 — 시스템 볼륨에 대한 상대값
    public var keySoundVolume: Double

    public static let hapticIntensityRange: ClosedRange<Double> = 0.2...1.0
    public static let keySoundVolumeRange: ClosedRange<Double> = 0.1...1.0

    public var clampedHapticIntensity: Double {
        min(max(hapticIntensity, Self.hapticIntensityRange.lowerBound), Self.hapticIntensityRange.upperBound)
    }

    public var clampedKeySoundVolume: Double {
        min(max(keySoundVolume, Self.keySoundVolumeRange.lowerBound), Self.keySoundVolumeRange.upperBound)
    }

    // MARK: 표시

    public var appearance: Appearance
    /// 적용할 테마 id. `ThemeRepository`에 없는 id면 구현이 `system`으로 폴백한다.
    public var selectedThemeID: String
    /// '키만 테마 색'(v1.6.0) — 켜면 테마 색은 키에만 칠하고 키보드 배경은 iOS 판을 그대로 보인다. 기본 꺼짐
    public var themeColorsKeysOnly: Bool

    public init(
        enabledHangulLayouts: [HangulLayout] = [.dubeolsik],
        activeHangulLayout: HangulLayout = .dubeolsik,
        keyboardHeight: KeyboardHeight = .standard,
        keyboardHeightScale: Double = 1.0,
        cheonjiinTimeout: TimeInterval = 0.8,
        danmoeumTimeout: TimeInterval = 0.3,
        showsKeyPreview: Bool = true,
        autoCapitalization: Bool = true,
        doubleSpacePeriod: Bool = true,
        numberRowEnabled: Bool = false,
        longPressSymbolsEnabled: Bool = true,
        symbolKeyboardStyle: SymbolKeyboardStyle = .qwerty,
        keypadPosition: KeypadPosition = .full,
        keypadPositionRevision: Int = 0,
        keypadWidthLevel: KeypadWidthLevel = .standard,
        suggestionsEnabled: Bool = true,
        emojiWordSuggestionsEnabled: Bool = true,
        verificationCodeSuggestionsEnabled: Bool = true,
        pasteSuggestionEnabled: Bool = true,
        // **기본값이 끔이다** (사용자 결정 2026-09-11). 클립보드 기록은 사용자가 복사한 내용을
        // App Group에 남기는 유일한 경로 중 하나라, 켜는 것을 사용자가 **의식적으로 선택**하게 한다.
        //
        // 마이그레이션: 저장분에 이 키가 있으면 디코더가 그 값을 그대로 쓴다(`init(from:)` 참조).
        // 즉 **이미 켜 둔 사용자는 꺼지지 않는다.** 이 기본값은 키가 없는 경우에만 적용된다 —
        // 새 설치, 그리고 이 필드가 생기기 전(Phase 6 이전)의 저장분이다.
        clipboardHistoryEnabled: Bool = false,
        learningResetToken: Int = 0,
        emojiHistoryEnabled: Bool = true,
        emojiHistoryResetToken: Int = 0,
        keyboardExitTraceEnabled: Bool = true,
        keyboardCrashReportEnabled: Bool = true,
        snippetsEnabled: Bool = true,
        bibleSnippetPrefixEnabled: Bool = true,
        disabledSnippetPacks: [String] = [],
        dateSnippetStyle: DateSnippetStyle = .formal,
        bibleSearchEnabled: Bool = false,
        defaultToolbarMode: ToolbarMode = .tools,
        enabledTools: [ToolbarTool] = ToolbarTool.allCases,
        disabledTools: [ToolbarTool] = KeyboardSettings.defaultDisabledTools,
        toolOrder: [ToolbarTool] = ToolbarTool.allCases,
        secondPageTools: [ToolbarTool] = KeyboardSettings.defaultSecondPageTools,
        toolSlots: ToolbarSlots? = nil,
        // 신규 설치는 처음부터 새 순서라 전환할 것이 없다 — 완료로 시작한다.
        toolOrderMigratedV101: Bool = true,
        // 같은 이유 — `allCases`에 `.bibleSearch`가 이미 들어 있다.
        bibleSearchInToolOrderMigrated: Bool = true,
        hapticEnabled: Bool = true,
        hapticIntensity: Double = 0.6,
        keySoundEnabled: Bool = false,
        keySoundVolume: Double = 0.7,
        appearance: Appearance = .system,
        selectedThemeID: String = "system",
        themeColorsKeysOnly: Bool = false
    ) {
        self.enabledHangulLayouts = enabledHangulLayouts
        self.activeHangulLayout = activeHangulLayout
        self.keyboardHeight = keyboardHeight
        self.keyboardHeightScale = keyboardHeightScale
        self.cheonjiinTimeout = cheonjiinTimeout
        self.danmoeumTimeout = danmoeumTimeout
        self.showsKeyPreview = showsKeyPreview
        self.autoCapitalization = autoCapitalization
        self.doubleSpacePeriod = doubleSpacePeriod
        self.numberRowEnabled = numberRowEnabled
        self.longPressSymbolsEnabled = longPressSymbolsEnabled
        self.symbolKeyboardStyle = symbolKeyboardStyle
        self.keypadPosition = keypadPosition
        self.keypadPositionRevision = keypadPositionRevision
        self.keypadWidthLevel = keypadWidthLevel
        self.suggestionsEnabled = suggestionsEnabled
        self.emojiWordSuggestionsEnabled = emojiWordSuggestionsEnabled
        self.verificationCodeSuggestionsEnabled = verificationCodeSuggestionsEnabled
        self.pasteSuggestionEnabled = pasteSuggestionEnabled
        self.clipboardHistoryEnabled = clipboardHistoryEnabled
        self.learningResetToken = learningResetToken
        self.emojiHistoryEnabled = emojiHistoryEnabled
        self.emojiHistoryResetToken = emojiHistoryResetToken
        self.keyboardExitTraceEnabled = keyboardExitTraceEnabled
        self.keyboardCrashReportEnabled = keyboardCrashReportEnabled
        self.snippetsEnabled = snippetsEnabled
        self.bibleSnippetPrefixEnabled = bibleSnippetPrefixEnabled
        self.disabledSnippetPacks = disabledSnippetPacks
        self.dateSnippetStyle = dateSnippetStyle
        self.bibleSearchEnabled = bibleSearchEnabled
        self.defaultToolbarMode = defaultToolbarMode
        self.enabledTools = enabledTools
        self.disabledTools = disabledTools
        self.toolOrder = toolOrder
        self.secondPageTools = secondPageTools
        self.toolSlots = toolSlots
        self.toolOrderMigratedV101 = toolOrderMigratedV101
        self.bibleSearchInToolOrderMigrated = bibleSearchInToolOrderMigrated
        self.hapticEnabled = hapticEnabled
        self.hapticIntensity = hapticIntensity
        self.keySoundEnabled = keySoundEnabled
        self.keySoundVolume = keySoundVolume
        self.appearance = appearance
        self.selectedThemeID = selectedThemeID
        self.themeColorsKeysOnly = themeColorsKeysOnly
    }

    /// 영어 후보·영어 학습을 해도 되는가 — `추천단어 ∧ !secure`. 입력란·모드 조건은 KeyboardCore `EnglishSuggestionGate`.
    /// v1.5.0(사장님 결정 2026-11-26) — 「영어 추천단어」 스위치를 지우고 **「추천단어」 하나**가 한글·영어를 함께 켜고 끈다.
    /// 옛 저장분의 `englishSuggestionsEnabled` 키는 디코드에서 무시된다(속성이 없으므로) — 끈 사용자도 추천단어를 따른다
    public func allowsEnglishSuggestions(isSecureTextEntry: Bool?) -> Bool {
        suggestionsEnabled && isSecureTextEntry != true
    }

    /// 이모지 칩을 계산해도 되는가 — `추천단어 ∧ 추천단어에 이모지 ∧ !secure`
    /// (PDR `emoji-word-suggestion.md` 3-2절·5-3절, D2). 채움글 칩·✕ 억제 같은 툴바 우선순위는
    /// KeyboardCore `WordSuggestionGate`가 따로 본다. 식을 여기 두는 이유는 `allowsBibleSearch`와 같다 —
    /// 익스텐션 타깃은 `swift test`가 닿지 않는다. 전체 접근과 무관하다(번들 사전 읽기뿐 — 7절).
    public func allowsEmojiChips(isSecureTextEntry: Bool?) -> Bool {
        suggestionsEnabled && emojiWordSuggestionsEnabled && isSecureTextEntry != true
    }

    /// 도구 줄 이모지 배지(`[😊 20]`, v1.5.0)를 계산해도 되는가 — 이모지 칩 게이트 ∧ 이모지 도구 켬
    /// (PDR `emoji-tool-badge.md` — 두 스위치는 사장님 결정, 도구 켬은 배지가 그 도구의 자리라서).
    public func allowsEmojiToolBadge(isSecureTextEntry: Bool?) -> Bool {
        allowsEmojiChips(isSecureTextEntry: isSecureTextEntry) && !disabledTools.contains(.emoji)
    }

    /// 종료 흔적 허용만 바꾼 복사본 — 앱이 활성화될 때 이용 분석 저장값을 옮겨 적는다(값이 같으면 `==`라 저장이 일어나지 않는다)
    public func withExitTraceEnabled(_ enabled: Bool) -> KeyboardSettings {
        var copy = self
        copy.keyboardExitTraceEnabled = enabled
        return copy
    }

    /// 설정을 읽지 못했을 때 쓰는 기본값.
    ///
    /// 익스텐션 쪽에도 이 값이 있어야 App Group 접근이 실패해도 키보드가 동작한다.
    public static let `default` = KeyboardSettings()

    // MARK: - 구버전 호환 디코딩

    /// 필드를 추가할 때마다 여기서 `decodeIfPresent` + 기본값으로 읽는다.
    /// 사용자의 기기에 남아 있는 옛 JSON에는 새 키가 없다 — 일반 디코딩은 실패한다.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let base = KeyboardSettings.default
        // 자판 두 필드는 모르는 값에 강하게 읽는다(설계 naratgeul.md 3-4절, 결정 D3). 예전에는 다른 판의 자판 값 하나(나랏글을 고른 뒤
        // 진입점을 뺀 판으로 업데이트 등)가 throw해, 조립 지점의 `try?`가 **설정 전체**를 기본값으로 돌렸다(채움글·도구 순서·테마 전부).
        // 목록은 원시 문자열로 읽어 모르는 원소만 버리고(순서 유지), 활성 자판은 모르는 값이면 그 필드만 기본값이다.
        // 모양이 틀린 값(숫자·문자열 하나·원소 타입 섞임)도 그 필드만 기본값이다
        enabledHangulLayouts = (try? container.decodeIfPresent([String].self, forKey: .enabledHangulLayouts))
            .map { $0.compactMap(HangulLayout.init(rawValue:)) } ?? base.enabledHangulLayouts
        activeHangulLayout = (try? container.decodeIfPresent(HangulLayout.self, forKey: .activeHangulLayout)) ?? base.activeHangulLayout
        keyboardHeight = try container.decodeIfPresent(KeyboardHeight.self, forKey: .keyboardHeight) ?? base.keyboardHeight
        // 배율이 없는 구 저장분은 3단계 선택을 배율로 옮긴다 — 슬라이더의 5% 그리드에
        // 스냅해서 (compact 196/216→0.9, tall 244/216→1.15) 라벨이 "91%"처럼 어긋나지 않게
        // (PDR height-scale-and-feedback, 리뷰 반영)
        if let scale = try container.decodeIfPresent(Double.self, forKey: .keyboardHeightScale) {
            keyboardHeightScale = scale
        } else {
            let ratio = Double(keyboardHeight.points / KeyboardHeight.standard.points)
            keyboardHeightScale = (ratio / 0.05).rounded() * 0.05
        }
        cheonjiinTimeout = try container.decodeIfPresent(TimeInterval.self, forKey: .cheonjiinTimeout) ?? base.cheonjiinTimeout
        danmoeumTimeout = try container.decodeIfPresent(TimeInterval.self, forKey: .danmoeumTimeout) ?? base.danmoeumTimeout
        showsKeyPreview = try container.decodeIfPresent(Bool.self, forKey: .showsKeyPreview) ?? base.showsKeyPreview
        autoCapitalization = try container.decodeIfPresent(Bool.self, forKey: .autoCapitalization) ?? base.autoCapitalization
        doubleSpacePeriod = try container.decodeIfPresent(Bool.self, forKey: .doubleSpacePeriod) ?? base.doubleSpacePeriod
        numberRowEnabled = try container.decodeIfPresent(Bool.self, forKey: .numberRowEnabled) ?? base.numberRowEnabled
        longPressSymbolsEnabled = try container.decodeIfPresent(Bool.self, forKey: .longPressSymbolsEnabled) ?? base.longPressSymbolsEnabled
        // 모르는 값(다음 버전 저장분)은 기본값으로 — 설정 전체가 디코딩 실패로 날아가면 안 된다
        symbolKeyboardStyle = (try? container.decodeIfPresent(SymbolKeyboardStyle.self, forKey: .symbolKeyboardStyle)) ?? base.symbolKeyboardStyle
        // 같은 이유 — 모르는 위치 값(다음 버전 저장분)은 끔(꽉 채움)으로. 번호는 앱만 쓰는 정수라 다른 정수 필드와 같이 읽는다
        keypadPosition = (try? container.decodeIfPresent(KeypadPosition.self, forKey: .keypadPosition)) ?? base.keypadPosition
        keypadPositionRevision = try container.decodeIfPresent(Int.self, forKey: .keypadPositionRevision) ?? base.keypadPositionRevision
        // 모르는 단계(다음 버전 저장분)·틀린 형은 보통으로 — 설정 전체가 디코딩 실패로 날아가면 안 된다
        keypadWidthLevel = (try? container.decodeIfPresent(KeypadWidthLevel.self, forKey: .keypadWidthLevel)) ?? base.keypadWidthLevel
        suggestionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .suggestionsEnabled) ?? base.suggestionsEnabled
        emojiWordSuggestionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .emojiWordSuggestionsEnabled) ?? base.emojiWordSuggestionsEnabled
        verificationCodeSuggestionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .verificationCodeSuggestionsEnabled) ?? base.verificationCodeSuggestionsEnabled
        pasteSuggestionEnabled = try container.decodeIfPresent(Bool.self, forKey: .pasteSuggestionEnabled) ?? base.pasteSuggestionEnabled
        clipboardHistoryEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardHistoryEnabled) ?? base.clipboardHistoryEnabled
        learningResetToken = try container.decodeIfPresent(Int.self, forKey: .learningResetToken) ?? base.learningResetToken
        emojiHistoryEnabled = try container.decodeIfPresent(Bool.self, forKey: .emojiHistoryEnabled) ?? base.emojiHistoryEnabled
        emojiHistoryResetToken = try container.decodeIfPresent(Int.self, forKey: .emojiHistoryResetToken) ?? base.emojiHistoryResetToken
        keyboardExitTraceEnabled = try container.decodeIfPresent(Bool.self, forKey: .keyboardExitTraceEnabled) ?? base.keyboardExitTraceEnabled
        keyboardCrashReportEnabled = try container.decodeIfPresent(Bool.self, forKey: .keyboardCrashReportEnabled) ?? base.keyboardCrashReportEnabled
        snippetsEnabled = try container.decodeIfPresent(Bool.self, forKey: .snippetsEnabled) ?? base.snippetsEnabled
        bibleSnippetPrefixEnabled = try container.decodeIfPresent(Bool.self, forKey: .bibleSnippetPrefixEnabled) ?? base.bibleSnippetPrefixEnabled
        disabledSnippetPacks = try container.decodeIfPresent([String].self, forKey: .disabledSnippetPacks) ?? base.disabledSnippetPacks
        // 모르는 값(다음 버전이 형식을 더한 저장분)은 기본값으로 — 설정 전체가 디코딩 실패로 날아가면 안 된다
        dateSnippetStyle = (try? container.decodeIfPresent(DateSnippetStyle.self, forKey: .dateSnippetStyle)) ?? base.dateSnippetStyle
        bibleSearchEnabled = try container.decodeIfPresent(Bool.self, forKey: .bibleSearchEnabled) ?? base.bibleSearchEnabled
        defaultToolbarMode = try container.decodeIfPresent(ToolbarMode.self, forKey: .defaultToolbarMode) ?? base.defaultToolbarMode
        // 도구 목록은 raw 문자열로 읽어 관대하게 매핑한다 (구 "cursor" → 왼쪽·오른쪽, 미지 값 무시)
        enabledTools = try container.decodeIfPresent([String].self, forKey: .enabledTools)
            .map(ToolbarTool.decodeList) ?? base.enabledTools
        disabledTools = try container.decodeIfPresent([String].self, forKey: .disabledTools)
            .map(ToolbarTool.decodeList) ?? base.disabledTools
        let storedToolOrder = try container.decodeIfPresent([String].self, forKey: .toolOrder)
        toolOrder = storedToolOrder.map(ToolbarTool.decodeList) ?? base.toolOrder
        // v1.5.0 툴바 2페이지 — 키가 없으면(옛 저장분) 기본값 = 한 손 키보드만 2페이지. 빈 배열은 「2페이지 비움」 그대로.
        // 모양이 틀린 값(배열이 아님·원소 타입 섞임)은 **이 필드만** 기본값이다(`try?` — 위 자판 필드와 같은 이유)
        secondPageTools = (try? container.decodeIfPresent([String].self, forKey: .secondPageTools))
            .map(ToolbarTool.decodeList) ?? base.secondPageTools
        // v1.5.0 고정 칸 — 키가 없거나 모양이 틀리면 nil(옛 저장 구조에서 만든다). 모양이 틀려도 **이 필드만** 버린다
        toolSlots = try? container.decodeIfPresent(ToolbarSlots.self, forKey: .toolSlots)
        // ★ 2026-12-08 사장님 결정 — 한 손 키보드는 기본으로 툴바에 없다. 1.4.x 이하 저장분(1.5.0 툴바 키가 **둘 다** 없음)은
        //   이 도구를 모르던 판이라 꺼짐으로 읽는다. 그냥 두면 `effectiveToolSlots`가 꺼짐 목록에 없는 도구를 첫 빈칸에 넣어 다시 켠다.
        //   판정이 키의 **존재**라 플래그가 필요 없다 — 한 번 저장되면 `secondPageTools` 키가 생겨 다시 발동하지 않는다
        //   (그 뒤 사용자가 편집기에서 켠 한 손 키보드를 되끄지 않는다). 1.5.0 개발 빌드 저장분은 키가 있어 그대로다.
        //   `disabledTools` 키가 없는 저장분은 위에서 이미 기본값(`defaultDisabledTools`)이다
        //   **값이 아니라 키의 존재**를 본다(모양이 틀린 값도 1.5.0 저장분이다)
        //
        // ★ 같은 날 둘째 결정 — 구절 찾기도 칸을 `disabledTools`가 정한다(예전에는 채움글 > 성경 스위치가 정했고 `disabledTools`의 값은 무시했다).
        //   1.4.x 저장분은 **1.4.x에서 툴바에 도구가 보였으면 남기고, 아니면 뺀다**(사장님 답 「켜 둔 사람은 그대로」의 뜻).
        //   1.4.x 칸은 합성 게이트가 정했으므로 판정도 같다 — 스위치 ∧ 채움글 ∧ 성경 팩(`isBibleSearchFeatureOn`과 같은 정적 판정 — 세 값은 위에서 이미 읽었고, 저장 프로퍼티가 다 차기 전이라 계산 프로퍼티는 못 부른다).
        //   스위치만 켜고 채움글이나 성경 팩을 꺼 둔 사용자는 칸을 본 적이 없으니 빠진다. 비밀번호 칸은 저장값이 아니라 보지 않는다.
        //   남기는 쪽은 `disabledTools`에 `bibleSearch`가 있어도 지운다 — 1.4.x까지 그 값은 읽히지 않던 값이라(손으로 고친 저장분뿐) 지워도 사용자가 본 툴바가 그대로다.
        //   한 손 키보드와 같은 키 존재 판정이라 한 번 저장하면 다시 걸리지 않는다(그 뒤 스위치를 바꿔도 칸은 그대로).
        let hasToolbarKeysFromV150 = container.contains(.secondPageTools) || container.contains(.toolSlots)
        if !hasToolbarKeysFromV150 {
            if Self.isBibleSearchFeatureOn(
                switchOn: bibleSearchEnabled, snippetsEnabled: snippetsEnabled, disabledSnippetPacks: disabledSnippetPacks) {
                disabledTools.removeAll { $0 == .bibleSearch }
            } else if !disabledTools.contains(.bibleSearch) {
                disabledTools.append(.bibleSearch)
            }
            if !disabledTools.contains(.oneHanded) {
                disabledTools.append(.oneHanded)
            }
        }
        // ★ v1.6.0 채움글 찾기 — **저장된 `toolOrder` 문자열에 이름이 없으면** 이 도구를 모르던 판의 저장분이라 꺼짐으로 읽는다.
        //   그냥 두면 `effectiveToolSlots`가 첫 빈칸에 넣어 업데이트한 사람의 툴바에 저절로 생긴다.
        //   위 1.4.x 판정으로는 못 거른다 — 1.5.0 저장분에는 툴바 키가 이미 있다. 1.6.0부터는 켜졌든 꺼졌든 모든 도구가
        //   `toolOrder`에 적히므로 플래그가 필요 없다(한 번 저장하면 이름이 생겨 그 뒤로는 `disabledTools`를 그대로 믿는다).
        //   ★ 풀어낸 `toolOrder`가 아니라 **문자열 배열**로, 아래 전환·끼우기보다 **먼저** 본다 — 키가 없으면 풀어낸 값이
        //   `allCases`이고 1.0.1 전환도 `allCases`로 바꿔, 둘 다 「아는 저장분」으로 잘못 읽힌다.
        //   새 도구를 더할 때 이 방식을 쓴다. PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 7절
        let knowsSnippetSearch = storedToolOrder?.contains(ToolbarTool.snippetSearch.rawValue) ?? false
        if !knowsSnippetSearch, !disabledTools.contains(.snippetSearch) {
            disabledTools.append(.snippetSearch)
        }
        // v1.0.1 툴바 순서 1회성 전환.
        //
        // 기본값이 `base`가 아니라 **리터럴 `false`**인 것이 핵심이다. `base`(= `.default`)는
        // 신규 설치용이라 이 플래그가 `true`이고, 그것을 기본값으로 쓰면 키가 없는 **구 저장분이
        // 전부 "전환 완료"로 읽혀** 마이그레이션이 아무에게도 걸리지 않는다.
        toolOrderMigratedV101 = try container.decodeIfPresent(Bool.self, forKey: .toolOrderMigratedV101) ?? false
        if !toolOrderMigratedV101 {
            // 구 기본값 그대로 쓰던 사용자만 새 기본값으로 옮긴다. 손수 바꾼 순서는 존중한다.
            // (구 저장분의 단일 "cursor" 표기는 위 `decodeList`가 이미 둘로 펼친 뒤라 비교가 성립한다.)
            if toolOrder == KeyboardSettings.legacyDefaultToolOrder {
                toolOrder = ToolbarTool.allCases
            }
            toolOrderMigratedV101 = true
        }
        // v1.1.0 — `.bibleSearch`를 이모지 바로 뒤로 끼운다.
        //
        // ★ **플래그를 보지 않고 돌린다.** 판정이 존재 여부라 이미 있으면 함수가 그대로 돌려주고,
        //   한 번 끼우면 다시는 발동하지 않는다(자기 조건을 스스로 거짓으로 만든다).
        //   플래그를 게이트로 쓰면 얻는 것 없이 「플래그만 참인데 도구는 빠진」 상태가 생길 수 있다.
        //   기본값이 리터럴 `false`인 이유는 위 v1.0.1 주석과 같다 — `base`는 `.default`라 참이다.
        bibleSearchInToolOrderMigrated =
            try container.decodeIfPresent(Bool.self, forKey: .bibleSearchInToolOrderMigrated) ?? false
        toolOrder = KeyboardSettings.insertingBibleSearch(into: toolOrder)
        bibleSearchInToolOrderMigrated = true
        // v1.5.0 — 「한 손 키보드」 도구를 구절 찾기 바로 뒤로 끼운다(`insertingOneHanded`).
        //   구절 찾기와 같은 존재 판정이라 플래그를 두지 않는다 — 한 번 끼우면 다시 발동하지 않는다.
        toolOrder = KeyboardSettings.insertingOneHanded(into: toolOrder)
        // v1.6.0 — 채움글 찾기를 구절 찾기 바로 뒤로(위에서 켜고 끄기 판정이 끝난 뒤)
        toolOrder = KeyboardSettings.insertingSnippetSearch(into: toolOrder)
        hapticEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticEnabled) ?? base.hapticEnabled
        hapticIntensity = try container.decodeIfPresent(Double.self, forKey: .hapticIntensity) ?? base.hapticIntensity
        keySoundEnabled = try container.decodeIfPresent(Bool.self, forKey: .keySoundEnabled) ?? base.keySoundEnabled
        keySoundVolume = try container.decodeIfPresent(Double.self, forKey: .keySoundVolume) ?? base.keySoundVolume
        appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance) ?? base.appearance
        selectedThemeID = try container.decodeIfPresent(String.self, forKey: .selectedThemeID) ?? base.selectedThemeID
        themeColorsKeysOnly = try container.decodeIfPresent(Bool.self, forKey: .themeColorsKeysOnly) ?? base.themeColorsKeysOnly
    }
}

public enum HangulLayout: String, Codable, CaseIterable, Sendable {
    case dubeolsik
    case cheonjiin
    case danmoeum
    /// 나랏글(v1.5.0, 설계 `docs/v1.5.0/design-reviews/naratgeul.md`) — 4x4 격자, 획추가·쌍자음 키. 저장 원시값 `naratgeul`(바꾸면 고른 사용자의 설정이 두벌식으로 돌아간다)
    case naratgeul

    public var displayName: String {
        switch self {
        case .dubeolsik: "두벌식"
        case .cheonjiin: "천지인"
        case .danmoeum: "단모음"
        case .naratgeul: "나랏글"
        }
    }

    /// 3x4 그리드 자판인가. 레이아웃 높이 산정이 달라진다.
    public var isGridLayout: Bool {
        self != .dubeolsik
    }
}

public enum KeyboardHeight: String, Codable, CaseIterable, Sendable {
    case compact, standard, tall

    /// 자판 영역 높이(pt). 툴바 높이는 별도로 더한다.
    public var points: CGFloat {
        switch self {
        case .compact: 196
        case .standard: 216
        case .tall: 244
        }
    }
}

public enum ToolbarMode: String, Codable, CaseIterable, Sendable {
    case tools
    case suggestions
}

/// **선언 순서가 곧 툴바 기본 순서다** — `toolOrder` 기본값이 `allCases`이기 때문이다.
/// 순서를 바꾸면 기존 사용자에게도 영향이 가므로 `KeyboardSettings.legacyDefaultToolOrder`와
/// 마이그레이션(`toolOrderMigratedV101`)을 함께 보라.
public enum ToolbarTool: String, Codable, CaseIterable, Sendable {
    /// 커서 왼쪽/오른콽 — 원래 `cursor` 하나였던 것을 둘로 나눴다 (사용자 요청 2026-09-03:
    /// 각각 끄고 순서를 바꿀 수 있게). 구 저장분의 "cursor"는 `decodeList`가 둘로 펼친다.
    case cursorLeft
    case cursorRight
    case clipboard
    case emoji
    /// 「단어로 구절 찾기」 배지 — **v1.1.0에서 도구 순서에 들어왔다** (사용자 지시 2026-09-21).
    ///
    /// ## ★ 선언 자리가 곧 기본 자리다
    ///
    /// `toolOrder` 기본값이 `allCases`라 켰을 때 가는 자리는 `[◀ ▶ 클립 이모지 📖 내리기]`의 📖이다.
    /// 기존 사용자는 그것으로 안 되므로 `KeyboardSettings.insertingBibleSearch(into:)`가 따로 끼운다.
    ///
    /// ## ★ 2026-12-08부터 다른 도구처럼 `disabledTools`로 넣고 뺀다 — 기본 꺼짐
    ///
    /// 사장님 원문: 「구절 찾기도 툴바에서 항상 보이게 하자 / 툴바에서 누르고 기능이 꺼져 있는경우 켜달라고 내용에 보이도록 하자 /
    /// 기본적으로 도구에서는 빠져있도록 하자」. 그래서 **칸**은 툴바 편집(`disabledTools`, 기본 꺼짐 `defaultDisabledTools`)이,
    /// **기능**은 채움글 > 성경 > 「단어로 구절 찾기」(`isBibleSearchFeatureOn`)가 정한다 — 둘은 서로를 바꾸지 않는다.
    /// 기능이 꺼진 채 도구를 누르면 꺼짐 판이 열린다(`BibleSearchToolTap`). 칸이 접히는 것은 비밀번호 칸뿐이다.
    /// (2026-09-21~12-07에는 이 케이스만 `disabledTools`를 타지 않고 스위치가 칸을 정했다 — `isToggleableInSettings`, 지금은 없다.)
    case bibleSearch
    /// 「채움글 찾기」(v1.6.0) — 누르면 커서 앞 낱말로 채움글을 찾는다. 기본 꺼짐, 설정 스위치 없음(툴바에 두면 켜짐).
    /// 저장 이름 `"snippetSearch"`는 바꾸지 않는다 — 옛 저장분을 가르는 기준이다(디코더 주석).
    /// PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md`
    case snippetSearch
    /// 「한 손 키보드」 — 누르면 왼쪽 → 오른쪽 → 가운데 순환(v1.5.0, PDR `wide-screen-keypad.md` 14절 R1).
    /// **이 화면이 한쪽 위치를 쓸 수 있을 때만** 보인다(`visibleTools`의 `keypadPositionAvailable`). 기존 사용자는
    /// `KeyboardSettings.insertingOneHanded(into:)`가 구절 찾기 바로 뒤에 끼운다. 전체 접근 무관.
    case oneHanded
    /// 맨 끝 — v1.0.1에서 옮겼다 (사용자 요청: 자주 쓰는 도구를 앞으로).
    case dismiss

    // 「Full Access 없이 동작하는가」(`worksWithoutFullAccess` — 거짓은 클립보드 하나, 거짓이면 칸을 숨겼다)는 2026-12-09에 없앴다.
    // 사장님 결정: 클립보드도 툴바에 두면 늘 보이고, 전체 접근이 없으면 누를 때 안내 판을 연다(`ClipboardToolTap`).
    // 그래서 툴바 칸을 정하는 판정(`KeyboardSettings.showsOnKeyboard`)이 전체 접근을 더는 받지 않는다.


    /// 설정 앱 행·키보드 접근성 라벨 공용. **도구 이름의 출처다.**
    ///
    /// ## ★ 「유일한 자리」가 아니다 — 사실대로 적는다 (2026-09-22 정정)
    ///
    /// 예전 주석은 *"이 저장소에서 도구 이름이 나오는 유일한 자리 · 박힌 문자열 0건"*이라고
    /// 단언했는데 **틀렸다**(검증자 지적). 지금 이 값을 **읽어 쓰는 곳**과
    /// **글자로 남아 있는 곳**은 이렇다:
    ///
    /// | 어디 | 어떻게 |
    /// |---|---|
    /// | 키보드 툴바 버튼 접근성 라벨 | 읽어 쓴다 |
    /// | 설정 앱 순서 편집 스트립(아이콘 라벨·이름표) | 읽어 쓴다 |
    /// | 성경 배지 낭독(`BibleCountText.badgeAccessibilityLabel`) | 읽어 쓴다 |
    /// | 채움글 > 성경의 「단어로 구절 찾기」 스위치 제목 | 읽어 쓴다 (2026-09-22부터) |
    /// | UITests 배지 술어·자판 판별 | 읽어 쓴다 (2026-09-22부터) |
    /// | 채움글 > 성경 **푸터 문장** 안의 「단어로 구절 찾기」 | ★ **글자로 남아 있다** |
    ///
    /// 마지막 하나는 **문장 안이라 일부러 남겼다** — 이름을 보간하면 **조사가 따라가지 못한다**
    /// (지금은 받침 없는 「기」라 「도」가 맞지만 이름이 받침으로 끝나면 깨진다).
    /// 이름을 바꾸면 그 줄은 **사람이 읽고 고쳐야 한다.**
    ///
    /// ## 커서 두 개의 문구 이력 — **세 번째로 바꾸는 사람을 위해**
    ///
    /// | 언제 | 무엇 | 왜 |
    /// |---|---|---|
    /// | 2026-09-08 | 「커서 왼쪽으로」 → **「왼쪽으로 커서 이동」** | 방향이 먼저 와야 읽힌다 |
    /// | **2026-09-22** | 「오른쪽으로 커서 이동」 → **「우측 커서 이동」**(좌측도 같이) | **도구가 6개가 되며 SE에서 잘렸다** |
    ///
    /// 두 번째 개정의 근거는 **우리가 만든 잘림**이다 — `.bibleSearch`를 넣어 스트립이 6칸이
    /// 되면서 SE(375pt)에서 칸 폭이 좁아졌고, 검증자가 **실화면**에서
    /// 「오른쪽으로/로 커서…」가 잘리는 것을 확인했다
    /// (`docs/v1.1.0/release/verify-v110-copytrim.md` 0-2절, 증거
    /// `qa-evidence/verify-v110-copytrim/02-se-six-tools-truncated.png`).
    /// 텍스트 폭 실측: 최장 토막이 「오른쪽으로」 **47.6pt** → 「우측」 **19.0pt**.
    ///
    /// ★ **📖이 꺼진 사용자(5칸)는 잘리지 않았다.** 즉 이름이 나빠서가 아니라 **칸이 늘어서**다.
    /// 이름을 되돌리려면 먼저 칸 수를 5로 되돌리거나 스트립 레이아웃을 바꿔야 한다.
    public var displayName: String {
        switch self {
        case .dismiss: "키보드 내리기"
        case .cursorLeft: "좌측 커서 이동"
        case .cursorRight: "우측 커서 이동"
        case .clipboard: "클립보드"
        case .emoji: "이모지"
        // 설정 앱 채움글 > 성경의 스위치와 **같은 이름**이다 — 켜는 곳을 찾을 수 있어야 한다.
        //
        // ★ 「구절 찾기」에서 바꿨다 (사용자 지시 2026-09-22). 그 이름은 **주소로 찾는
        //   단축어와 구분이 안 됐다** — 이 기능의 정체는 「단어로」다.
        //   「성경」을 넣지 않는다: 도구 목록에서는 📖 아이콘이, 성경 화면에서는 제목이 그 몫을 한다.
        case .bibleSearch: "단어로 구절 찾기"
        case .snippetSearch: "채움글 찾기"
        // 애플 설정과 같은 말 — 설정 앱 「한 손 키보드」 줄과 같은 이름이다(v1.5.0)
        case .oneHanded: "한 손 키보드"
        }
    }

    /// SF Symbol 이름 — 키보드 툴바 도구 버튼과 설정 앱 도구 행이 같은 아이콘을 쓴다 (사용자 요청 2026-09-08).
    public var symbolName: String {
        switch self {
        case .dismiss: "keyboard.chevron.compact.down"
        case .cursorLeft: "chevron.left"
        case .cursorRight: "chevron.right"
        case .clipboard: "doc.on.clipboard"
        case .emoji: "face.smiling"
        // 툴바 배지(`KeyboardRootView.badgeCapsule`)와 같은 기호
        case .bibleSearch: "book"
        case .snippetSearch: "text.magnifyingglass"
        // 설정 앱 순서 편집의 고정 아이콘. 키보드 툴바는 지금 위치를 그린다(KeyboardUI — 14-4절)
        case .oneHanded: "keyboard.onehanded.left"
        }
    }

    /// 저장된 도구 목록을 관대하게 디코딩한다 — 모르는 값은 버리고(미래 스키마), 구 값
    /// `"cursor"`는 왼쪽·오른쪽 둘로 펼친다. 배열 디코딩이 한 원소 때문에 통째로 실패해
    /// 설정 전체가 기본값으로 떨어지는 일을 막는다.
    static func decodeList(_ rawValues: [String]) -> [ToolbarTool] {
        rawValues.flatMap { raw -> [ToolbarTool] in
            if raw == "cursor" { return [.cursorLeft, .cursorRight] }
            return ToolbarTool(rawValue: raw).map { [$0] } ?? []
        }
    }
}

public enum Appearance: String, Codable, CaseIterable, Sendable {
    case system, light, dark
}

/// 숫자·기호 자판 모양 (PDR `number-symbol-keypad.md`, 사장님 결정 — 설정에서 고른다).
///
/// | | 「123」을 누르면 | 페이지 |
/// |---|---|---|
/// | `qwerty` 쿼티형(기본) | 숫자 줄 + 기호 5행 | 123 ↔ #+= 두 페이지 |
/// | `keypad` 키패드형 | 3×4 숫자 + 연타 키 `.,*/`·`-+` | 숫자 1 + 기호 3 = 4페이지, 한 키로 순환(탭 다음·길게 이전) |
public enum SymbolKeyboardStyle: String, Codable, CaseIterable, Sendable {
    case qwerty, keypad

    /// 설정 화면에 보이는 이름
    public var displayName: String {
        switch self {
        case .qwerty: "쿼티형"
        case .keypad: "키패드형"
        }
    }
}

/// 날짜·시간 채움글의 출력 형식 (PDR `date-snippet-pack.md` 4-1절, 사장님 결정).
///
/// | | 날짜 | 시간 |
/// |---|---|---|
/// | `formal` 규범형(기본) | `2026. 9. 27.` | `21:54` |
/// | `common` 관행형 | `2026.09.27` | `21:54` |
/// | `korean` 한글형 | `2026년 9월 27일` | `오후 9시 54분` |
/// | `iso8601` 국제 표준(v1.3.1) | `2026-09-27` | `21:54` |
///
/// 규범·관행형·국제 표준은 24시간제, 한글형만 12시간제 — **기기의 12/24시간 설정은 읽지 않는다.**
/// 문자열 조립은 KeyboardCore `DateSnippetFormatter` 한 곳뿐이다.
///
/// 저장 값(raw value)은 바꾸지 않는다 — 모르는 값은 규범형으로 읽히므로 이름을 바꾸면 고른 형식이 조용히 사라진다.
public enum DateSnippetStyle: String, Codable, CaseIterable, Sendable {
    case formal, common, korean, iso8601

    /// 설정 화면에 보이는 이름
    public var displayName: String {
        switch self {
        case .formal: "규범형"
        case .common: "관행형"
        case .korean: "한글형"
        case .iso8601: "국제 표준(ISO 8601)"
        }
    }
}

public extension KeyboardSettings {

    /// ★ 성경 검색 **합성 게이트** — 지금 검색이 동작해도 되는가.
    ///
    /// 넷이 **모두 참**이어야 한다. 하나라도 거짓이면 스캔 0회·배지 없음·열린 패널 즉시 닫힘.
    ///
    /// | 게이트 | 왜 |
    /// |---|---|
    /// | `bibleSearchEnabled` | 사용자 스위치. **기본 꺼짐**(사용자 결정 2026-09-19) |
    /// | `snippetsEnabled` | 성경 검색은 채움글의 성경 팩 위에 선다 — 채움글을 끄면 함께 꺼진다 |
    /// | 성경 팩이 켜져 있음 | `disabledSnippetPacks`에 `bible`이 없어야 한다 |
    /// | secure가 아님 | 비밀번호 칸에서는 매칭·표시를 하지 않는다(보안 규칙) |
    ///
    /// ## ★ 왜 조립 지점이 아니라 여기 있나 (검증자 2절)
    ///
    /// 예전에는 이 식이 `KeyboardViewController`에 있었다. 익스텐션 타깃은 `swift test`가
    /// 닿지 않아서 **테스트가 같은 식을 복제**했고, 그러면 *"프로덕션을 고쳐도 테스트가 전부
    /// 통과한다"* — 단언 12개 중 프로덕션 논리를 지키는 것이 **0개**였다.
    /// 식을 도메인으로 옮겨 테스트가 **이 함수를 직접** 부른다.
    ///
    /// ## ★ `isSecureTextEntry`가 `Bool?`인 이유
    ///
    /// `UITextDocumentProxy.isSecureTextEntry`는 옵셔널이고, **nil은 「secure 아님」으로 본다**
    /// (모르면 막지 않는다 — 다른 게이트 셋이 이미 닫혀 있다). 예전 테스트는 `Bool`만 돌려
    /// **nil 경로가 비어 있었다.** 그 구분을 서명에 남긴다.
    func allowsBibleSearch(isSecureTextEntry: Bool?) -> Bool {
        isBibleSearchFeatureOn && isSecureTextEntry != true
    }

    /// 단어로 구절 찾기 **기능**이 켜져 있는가 — 스위치 ∧ 채움글 ∧ 성경 팩(위 합성 게이트에서 비밀번호 칸만 뺀 것).
    ///
    /// 툴바 도구를 눌렀을 때 결과·단어 없음 판을 열지, 꺼짐 판을 열지 가른다(`BibleSearchToolTap`, 2026-12-08).
    /// 비밀번호 칸을 보지 않는 이유: 그 칸에서는 도구 칸이 접혀 누를 수 없고, 꺼짐 판의 안내('채움글에서 켜 주세요')는
    /// 설정의 사실이라 입력란과 무관하다. 도구 **칸**은 이 값을 보지 않는다(`showsOnKeyboard` — `disabledTools`와 비밀번호 칸만).
    var isBibleSearchFeatureOn: Bool {
        Self.isBibleSearchFeatureOn(
            switchOn: bibleSearchEnabled, snippetsEnabled: snippetsEnabled, disabledSnippetPacks: disabledSnippetPacks)
    }

    /// 위 판정의 몸체 — 디코더의 1.4.x 이관이 모든 저장 프로퍼티를 채우기 **전에** 같은 판정을 써야 해서
    /// (`self`의 계산 프로퍼티는 그때 못 부른다) 값으로 받는 정적 함수로 뺐다. 판정은 이 한 곳뿐이다.
    static func isBibleSearchFeatureOn(switchOn: Bool, snippetsEnabled: Bool, disabledSnippetPacks: [String]) -> Bool {
        switchOn && snippetsEnabled && !disabledSnippetPacks.contains(SnippetPack.bible)
    }

    /// ★ 툴바 도구 행에 **실제로 그릴 도구 목록** (v1.1.0) — 1.5.0부터 `toolPages`의 칸을 순서대로 편 것이다.
    ///
    /// 칸 배치(`effectiveToolSlots`)에 필터를 건다.
    ///
    /// | 필터 | 적용 대상 |
    /// |---|---|
    /// | `disabledTools` | 모든 도구 (옵트아웃 — 2026-12-08부터 구절 찾기도) |
    /// | 비밀번호 칸 | `.bibleSearch`·`.snippetSearch` **전용** |
    /// | 한쪽 위치를 쓸 수 있는 화면 | `.oneHanded` **전용** |
    ///
    /// ## ★ 전체 접근은 보지 않는다 — 클립보드도 늘 보인다 (2026-12-09 사장님 결정)
    ///
    /// 예전(v1.0.0~1.5.0 개발 중)에는 전체 접근이 없으면 클립보드 칸을 접었다. 이제 툴바에 두었으면 칸이 있고,
    /// 누르면 전체 접근이 없을 때 안내 판이 열린다(`ClipboardToolTap`). 인자에서 `hasFullAccess`를 뺐다 —
    /// 받기만 하고 안 쓰는 인자는 「전체 접근이 칸을 정한다」로 읽힌다. 설계 `docs/v1.5.0/design-reviews/clipboard-tool-always-visible.md`
    ///
    /// ## ★ 구절 찾기는 툴바에 두면 **칸이 늘 있다** — 기능이 꺼져 있어도 (2026-12-07·12-08 사장님 결정)
    ///
    /// 개수는 그 칸을 **배지로 그릴지 아이콘으로 그릴지**만 정한다(뷰가 `bibleMatchCount`로 가른다).
    /// 아이콘일 때 누르면 자판 자리에 단어 없음 판('단어를 찾을 수 없어요'), 기능이 꺼져 있으면 꺼짐 판이 열린다(`BibleSearchToolTap`).
    /// 예전(v1.1.0~)에는 0건이면 칸을 없애 **도구 자리가 입력마다 움직였고**(`bible-badge-tool-order.md`), 2026-12-07~08 사이에는
    /// 기능 스위치(합성 게이트)가 칸을 정했다(`bible-tool-always-visible.md`). 이제 칸은 툴바 편집이, 기능은 채움글 > 성경이 정한다.
    /// 추천단어 줄의 배지(오른쪽 끝)는 그대로 합성 게이트와 개수만 본다 — 이 판정과 무관하다(도구를 빼도 배지는 뜬다).
    ///
    /// 「스위치가 켜져 있는데 `disabledTools`에 `bibleSearch`가 있는 저장분은 무해하게 둔다」던 옛 규칙은 2026-12-08에 없앴다 —
    /// 그 규칙은 이 목록의 `bibleSearch`를 읽지 않던 시절의 것이다. 이제 그 값은 「툴바에서 뺐다」는 정상 상태다.
    ///
    /// ## ★ 왜 조립 지점이 아니라 여기 있나
    ///
    /// `allowsBibleSearch`와 같은 이유다 — 익스텐션 타깃은 `swift test`가 닿지 않아
    /// 거기 두면 테스트가 식을 복제하고, 그러면 프로덕션을 고쳐도 테스트가 전부 통과한다.
    ///
    /// - Parameter keypadPositionAvailable: 이 화면이 한쪽 위치를 쓸 수 있는가(KeyboardCore `KeypadPlacement.kind != .full`).
    ///   거짓이면 「한 손 키보드」 도구를 뺀다 — 아이폰 가로·플로팅·Slide Over에서는 눌러도 그림이 바뀌지 않는다(14절 R1).
    func visibleTools(
        isSecureTextEntry: Bool?,
        keypadPositionAvailable: Bool
    ) -> [ToolbarTool] {
        toolPages(isSecureTextEntry: isSecureTextEntry, keypadPositionAvailable: keypadPositionAvailable)
            .flatMap { $0 }.compactMap { $0 }
    }

    /// 이 도구를 지금 키보드 툴바에 그리는가 — `visibleTools`·`toolPages`의 판정 하나(위 표의 세 필터)
    private func showsOnKeyboard(_ tool: ToolbarTool, isSecureTextEntry: Bool?, keypadPositionAvailable: Bool) -> Bool {
        guard tool != .oneHanded || keypadPositionAvailable else { return false }
        // 구절 찾기는 비밀번호 칸에서만 접는다 — 기능이 꺼져 있어도 칸은 있다(누르면 꺼짐 판, 2026-12-08)
        // 채움글 찾기도 같다(v1.6.0 — 채움글 사용이 꺼져 있으면 꺼짐 판)
        guard (tool != .bibleSearch && tool != .snippetSearch) || isSecureTextEntry != true else { return false }
        return !disabledTools.contains(tool)
    }

    /// ★ 키보드 도구 행의 **페이지들** — 페이지마다 **6칸**(`ToolbarSlots.slotsPerPage`, 빈칸은 nil), 보이는 도구가 있는 페이지만(0·1·2개).
    ///
    /// 칸 배치는 `effectiveToolSlots`(네이버식 고정 칸, 2026-12-07 사장님 결정). 지금 안 보이는 도구(`showsOnKeyboard` 거짓 —
    /// 한 손 키보드를 못 쓰는 화면, 비밀번호 칸의 구절 찾기. 전체 접근 없는 클립보드는 2026-12-09부터 접지 않는다)는 **칸을 접어 당긴다**(뒤 칸이 한 칸씩 당겨지고 끝에 빈칸 — 사장님 결정).
    /// 사용자가 비운 칸은 그대로 빈칸이다. **빈 페이지는 건너뛴다** — 2페이지가 비면 넘김 없이 한 줄, 1페이지가 비면 2페이지가 한 줄로 보인다.
    func toolPages(
        isSecureTextEntry: Bool?,
        keypadPositionAvailable: Bool
    ) -> [[ToolbarTool?]] {
        effectiveToolSlots
            .collapsing { tool in
                !showsOnKeyboard(tool, isSecureTextEntry: isSecureTextEntry, keypadPositionAvailable: keypadPositionAvailable)
            }
            .pages
            .filter { page in page.contains { $0 != nil } }
    }

    /// ★ 지금 쓰는 **칸 배치** — 저장된 칸(`toolSlots`)이 없으면 옛 저장 구조에서 앞 칸부터 채워 만들고, 어느 쪽이든 정규화한다.
    ///
    /// - 옛 구조: `orderedTools`를 `secondPageTools`로 두 페이지로 나눠 페이지마다 앞 칸부터(꺼진 도구 제외 — 2026-12-08부터 구절 찾기도 꺼져 있으면 칸이 없다).
    ///   그래서 옛 저장분·새 설치는 이관 없이 지금까지와 같은 순서다.
    /// - 정규화: 꺼진 도구(`disabledTools`)가 칸에 있으면 빈칸으로. 칸에도 꺼짐 목록에도 없는 도구(미래의 새 도구)는
    ///   1페이지 → 2페이지의 **첫 빈칸**에 넣는다(빈칸이 없으면 툴바에 없다). 12칸이라 읽을 때마다 해도 비용이 없다.
    var effectiveToolSlots: ToolbarSlots {
        let isOff: (ToolbarTool) -> Bool = { self.disabledTools.contains($0) }
        let base = toolSlots ?? {
            let onToolbar = orderedTools.filter { !isOff($0) }
            return ToolbarSlots.packed([onToolbar.filter { !secondPageTools.contains($0) },
                                        onToolbar.filter { secondPageTools.contains($0) }])
        }()
        var slots = base
        for tool in base.allTools where isOff(tool) {
            slots = slots.removing(tool)
        }
        for tool in ToolbarTool.allCases where !isOff(tool) && slots.position(of: tool) == nil {
            if let placed = (0..<ToolbarSlots.pageCount).lazy.compactMap({ slots.placingAtFirstBlank(tool, onPage: $0) }).first {
                slots = placed
            }
        }
        return slots
    }

    /// 「기본 순서로 되돌리기」 — 두 페이지 모두 기본 배치로 돌린 **새 값**. 켜고 끄기(`disabledTools`)는 건드리지 않는다.
    /// 칸 배치를 비워(nil) 켜진 도구가 기본 순서대로 앞 칸부터 채워진다. 한 손 키보드를 켜 두었으면 2페이지 첫 칸(`defaultSecondPageTools`),
    /// 꺼져 있으면(기본) 2페이지가 비어 키보드는 한 페이지다.
    func withDefaultToolOrder() -> KeyboardSettings {
        var copy = self
        copy.toolOrder = ToolbarTool.allCases
        copy.secondPageTools = KeyboardSettings.defaultSecondPageTools
        copy.toolSlots = nil
        return copy
    }
}
