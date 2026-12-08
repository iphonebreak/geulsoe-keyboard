/// 툴바 '단어로 구절 찾기'를 눌렀을 때 **무엇을 할지** (2026-12-07 사장님 결정 — 도구가 늘 보인다).
///
/// 구절 찾기를 켜 두면 도구 칸이 늘 있다(`KeyboardSettings.toolPages`). 단어가 잡혀 개수가 있으면
/// 배지로 그려지고 누르면 결과 판이 열린다(예전 그대로). 개수가 없으면 아이콘으로 그려지고, 누르면
/// **단어 없음 판**이 열린다 — 클립보드·이모지 도구처럼 자판 자리에 판이 열리고 가운데에
/// '단어를 찾을 수 없어요'(`BibleSearchText.noWordNotice`)가 보인다(같은 날 개정 — 처음엔 자판 위 2초 알림이었다).
/// 판의 '돌아가기'도 같은 탭이라, 판이 열려 있으면 어느 판이든 개수와 무관하게 닫는다.
///
/// 판정은 여기 한 곳이다 — 익스텐션 타깃은 `swift test`가 닿지 않아서(`allowsBibleSearch`와 같은 이유).
/// 설계: `docs/design-reviews/bible-tool-always-visible.md`
public enum BibleSearchToolTap: Equatable, Sendable {
    /// 열린 판(결과 판·단어 없음 판)을 닫는다
    case closePanel
    /// 찾은 구절 판을 연다
    case openPanel
    /// 단어 없음 판을 연다 — 자판 자리에 가운데 '단어를 찾을 수 없어요'와 '돌아가기'
    case openNoWordPanel

    /// - Parameters:
    ///   - isPanelOpen: 구절 판(결과 판이든 단어 없음 판이든)이 지금 열려 있는가
    ///   - matchCount: 지금 단어로 찾은 구절 수 — 없으면 nil(조립 지점의 `bibleMatchCount`, 0건도 nil로 온다)
    public static func action(isPanelOpen: Bool, matchCount: Int?) -> BibleSearchToolTap {
        if isPanelOpen { return .closePanel }
        guard let matchCount, matchCount > 0 else { return .openNoWordPanel }
        return .openPanel
    }
}
