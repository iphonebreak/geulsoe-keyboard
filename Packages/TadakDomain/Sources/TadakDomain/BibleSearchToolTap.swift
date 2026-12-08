/// 툴바 '단어로 구절 찾기'를 눌렀을 때 **무엇을 할지** (2026-12-07 사장님 결정 — 도구가 늘 보인다).
///
/// 단어가 잡혀 개수가 있으면 배지로 그려지고 누르면 결과 판이 열린다(예전 그대로). 개수가 없으면 아이콘으로 그려지고, 누르면
/// **단어 없음 판**이 열린다 — 클립보드·이모지 도구처럼 자판 자리에 판이 열리고 가운데에
/// '단어를 찾을 수 없어요'(`BibleSearchText.noWordNotice`)가 보인다(같은 날 개정 — 처음엔 자판 위 2초 알림이었다).
/// 판의 '돌아가기'도 같은 탭이라, 판이 열려 있으면 어느 판이든 개수와 무관하게 닫는다.
///
/// ## 2026-12-08 개정 — 기능이 꺼져 있어도 도구가 보인다
///
/// 사장님 원문: 「구절 찾기도 툴바에서 항상 보이게 하자 / 툴바에서 누르고 기능이 꺼져 있는경우 켜달라고 내용에 보이도록 하자 /
/// 기본적으로 도구에서는 빠져있도록 하자」. 도구 칸은 이제 다른 도구처럼 `disabledTools`가 정하고(`KeyboardSettings.toolPages`),
/// 기능(채움글 > 성경 > '단어로 구절 찾기' ∧ 채움글 ∧ 성경 팩 — `KeyboardSettings.isBibleSearchFeatureOn`)이 꺼져 있으면
/// 누를 때 **꺼짐 판**을 연다 — 단어 없음 판과 같은 모양에 두 줄 안내(`BibleSearchText.featureOffLines`).
///
/// 판정은 여기 한 곳이다 — 익스텐션 타깃은 `swift test`가 닿지 않아서(`allowsBibleSearch`와 같은 이유).
/// 설계: `docs/v1.5.0/design-reviews/bible-tool-always-visible.md`
public enum BibleSearchToolTap: Equatable, Sendable {
    /// 열린 판(결과 판·단어 없음 판·꺼짐 판)을 닫는다
    case closePanel
    /// 찾은 구절 판을 연다
    case openPanel
    /// 단어 없음 판을 연다 — 자판 자리에 가운데 '단어를 찾을 수 없어요'와 '돌아가기'
    case openNoWordPanel
    /// 꺼짐 판을 연다 — 자판 자리에 가운데 '단어로 구절 찾기가 꺼져 있어요' / '글쇠 앱 툴바 탭의 채움글에서 켜 주세요'와 '돌아가기'
    case openFeatureOffPanel

    /// - Parameters:
    ///   - isPanelOpen: 구절 판(어느 판이든)이 지금 열려 있는가
    ///   - isFeatureOn: 기능이 켜져 있는가(`KeyboardSettings.isBibleSearchFeatureOn` — 비밀번호 칸은 보지 않는다,
    ///     비밀번호 칸에서는 도구 칸 자체가 접혀 누를 수 없다)
    ///   - matchCount: 지금 단어로 찾은 구절 수 — 없으면 nil(조립 지점의 `bibleMatchCount`, 0건도 nil로 온다)
    public static func action(isPanelOpen: Bool, isFeatureOn: Bool, matchCount: Int?) -> BibleSearchToolTap {
        if isPanelOpen { return .closePanel }
        // 꺼져 있으면 개수를 보지 않는다 — 검색이 돌지 않아 개수가 올 일도 없지만, 와도 그 판의 구절은 넣을 수 없는 기능의 것이다
        guard isFeatureOn else { return .openFeatureOffPanel }
        guard let matchCount, matchCount > 0 else { return .openNoWordPanel }
        return .openPanel
    }

    /// 열린 **꺼짐 판**을 그대로 둘까 — 후보 줄을 다시 낼 때마다(설정 즉시 반영 재로드 포함) 조립 지점이 묻는다.
    ///
    /// - 기능이 켜졌으면(설정 앱에서 켜고 돌아왔다) 닫는다 — 판이 '꺼져 있어요'라고 사실과 다른 말을 하게 된다.
    ///   다음 탭은 지금 상태대로(결과 판이나 단어 없음 판) 연다.
    /// - 비밀번호 칸이면 닫는다 — 그 칸에서는 도구 칸이 접혀 사라지고, 결과 판도 비밀번호 칸에서 닫힌다(합성 게이트).
    /// - 그 밖에는 둔다 — 꺼짐 판은 기능이 꺼져 있어서 연 판이라, 결과 판처럼 「게이트가 닫히면 닫기」를 걸면 열자마자 닫힌다.
    public static func keepsFeatureOffPanel(isFeatureOn: Bool, isSecureTextEntry: Bool?) -> Bool {
        !isFeatureOn && isSecureTextEntry != true
    }
}
