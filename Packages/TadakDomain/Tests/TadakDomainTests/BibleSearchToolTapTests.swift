import Testing
@testable import TadakDomain

/// 구절 찾기 도구를 눌렀을 때 할 일 (2026-12-07 사장님 결정 — 도구가 늘 보인다).
///
/// 단어가 잡혀 개수가 있으면 지금처럼 결과 판을 열고, 없으면 **단어 없음 판**을 연다
/// (클립보드·이모지 도구처럼 자판 자리에 판이 열리고 가운데에 '단어를 찾을 수 없어요' — 같은 날 개정, 2초 알림을 대신한다).
/// 판이 열려 있으면 어느 판이든 닫는다(판의 '돌아가기'도 같은 탭이다).
@Suite("구절 찾기 도구 누름 — 결과 판·단어 없음 판 열기, 닫기")
struct BibleSearchToolTapTests {

    @Test("판이 열려 있으면 닫는다 — 개수와 무관(단어 없음 판도 같은 토글)")
    func closesOpenPanel() {
        #expect(BibleSearchToolTap.action(isPanelOpen: true, matchCount: 3) == .closePanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: true, matchCount: nil) == .closePanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: true, matchCount: 0) == .closePanel)
    }

    @Test("개수가 있으면 결과 판을 연다")
    func opensWithMatches() {
        #expect(BibleSearchToolTap.action(isPanelOpen: false, matchCount: 1) == .openPanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: false, matchCount: 1_000) == .openPanel)
    }

    @Test("★ 단어가 없으면(개수 없음·0건) 단어 없음 판을 연다")
    func noWordPanelWithoutWord() {
        #expect(BibleSearchToolTap.action(isPanelOpen: false, matchCount: nil) == .openNoWordPanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: false, matchCount: 0) == .openNoWordPanel)
    }

    @Test("문구 — 사장님이 고른 해요체 그대로")
    func noticeText() {
        #expect(BibleSearchText.noWordNotice == "단어를 찾을 수 없어요")
    }
}
