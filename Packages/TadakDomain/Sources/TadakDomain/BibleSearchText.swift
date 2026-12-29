/// 성경 검색 화면이 **읽어 주는 문자열**의 출처.
///
/// ## ★ 왜 도메인에 있나 — 세 타깃이 같은 값을 봐야 한다
///
/// 이 값들은 **프로덕션이 그리고 UITests가 술어로 찾는다.** 그런데 둘은 서로를 못 본다 —
/// UITests는 앱 타깃 번들이고 `KeyboardUI`·`KeyboardCore`는 앱에만 링크된다.
/// 그래서 문자열이 양쪽에 **따로 박혔고**, 이름이 바뀔 때마다 한쪽만 고쳐져 깨졌다:
///
/// | 언제 | 무엇이 깨졌나 |
/// |---|---|
/// | 2026-09-22 오전 | 배지 술어 3곳이 옛 이름(`"성경 구절 "`)이라 **형광펜 8조합을 못 쟀다** |
/// | 2026-09-22 오후 | 책 필터 술어가 실제 라벨과 어긋나 **패널 책 필터를 검증 못 했다** |
///
/// **`TadakDomain`은 의존성 0이라 세 곳 모두가 본다** — `KeyboardCore`·`KeyboardUI`는 물론
/// `TadakUITests`도 2026-09-22부터 이것을 링크한다(`project.yml`).
/// 그러니 **여기 한 곳에 두면 갈릴 수가 없다.**
///
/// ★ 새 문자열을 UI 파일에 직접 박지 마라. 테스트가 찾아야 하는 것이면 여기로 올려라.
public enum BibleSearchText {

    /// 패널의 책 필터 줄이 읽어 주는 이름. 줄 전체가 **하나의 조절 가능한 요소**다
    /// (칩 하나하나는 접근성 트리에 없다 — `BibleSearchPanelView.bookFilterBar` 주석).
    public static let bookFilterLabel = "책 고르기"

    /// 책을 고르지 않았을 때의 필터 이름. 필터 줄의 **첫 항목**이고, 읽어 주는 값이
    /// 「전체, 517건, 4개 중 1번째」처럼 이 이름으로 시작한다.
    public static let allBooksName = "전체"

    /// 판 위 줄의 낱말 칩 묶음이 읽어 주는 이름(v1.6.0) — 책 필터 줄처럼 묶음 전체가 **하나의 조절 가능한 요소**다
    /// (PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md` 7절).
    public static let wordChoiceLabel = "찾을 말"

    /// 낱말 칩 묶음의 힌트 — 책 필터 줄의 힌트와 같은 모양
    public static let wordChoiceHint = "위아래로 쓸어서 찾을 말을 바꿔요"

    /// 앞쪽 낱말을 골랐을 때 값 끝에 붙인다 — 그 목록의 구절은 친 글을 지우지 않고 넣는다
    public static let keepsTypedTextNote = "친 글은 그대로 둬요"

    /// 패널을 닫고 자판으로 돌아가는 막대.
    public static let backToKeyboardLabel = "자판으로 돌아가기"

    /// 단어가 없을 때 구절 찾기 도구를 누르면 열리는 **단어 없음 판** 가운데 문구(2026-12-07 사장님 결정 — 해요체).
    /// 판이 열릴 때 VoiceOver에도 같은 문장을 알림으로 읽어 준다.
    public static let noWordNotice = "단어를 찾을 수 없어요"

    /// 기능이 꺼져 있을 때 구절 찾기 도구를 누르면 열리는 **꺼짐 판** 가운데 두 줄(2026-12-08 사장님 결정 — 문구는 사장님이 쓴 그대로).
    /// 기능 = 채움글 > 성경 > '단어로 구절 찾기' ∧ 채움글 ∧ 성경 팩(`KeyboardSettings.isBibleSearchFeatureOn`).
    /// 첫 줄의 기능 이름은 도구 이름(`ToolbarTool.bibleSearch.displayName`)과 같은 글자다 — 시험이 고정한다.
    public static let featureOffLines = ["단어로 구절 찾기가 꺼져 있어요", "글쇠 앱 툴바 탭의 채움글에서 켜 주세요"]

    /// 꺼짐 판이 열릴 때 VoiceOver가 읽는 알림 — 두 줄을 한 문장씩 마침표로 잇는다(줄바꿈은 소리로 나지 않는다)
    public static var featureOffNotice: String { featureOffLines.joined(separator: ". ") }
}

public extension ToolbarTool {

    /// 성경 배지가 읽어 주는 문장의 **앞부분**(건수 앞까지).
    ///
    /// ## ★ 규약이 세 곳에 복제돼 있던 것을 여기로 모았다 (2026-09-22)
    ///
    /// 검증자가 짚었다 — 같은 식(`"…, "`)이 **세 번** 적혀 있었다:
    /// `UITests` 상수 · `KeyboardUI.BibleCountText` · 그 계약 테스트.
    /// 계약 테스트가 UITests 상수를 **참조하지 않고 세 번째로 다시 적어서**,
    /// *UITests만 혼자 고치면 어떤 테스트도 울지 않는* 상태였다.
    ///
    /// 「패키지 테스트가 앱 타깃 파일을 못 본다」는 한계는 진짜지만,
    /// **셋 다 `TadakDomain`은 본다.** 그래서 한계를 우회하지 않고 **출처를 아래로 내렸다.**
    ///
    /// 쉼표로 끊는 이유: 붙이면 *「단어로 구절 찾기」가 517건*으로 들려 뜻이 뒤집힌다.
    static var bibleBadgeLabelPrefix: String {
        "\(ToolbarTool.bibleSearch.displayName), "
    }
}
