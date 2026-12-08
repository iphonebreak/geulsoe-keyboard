import Testing
@testable import TadakDomain

/// 구절 찾기 도구를 눌렀을 때 할 일 (2026-12-07 사장님 결정 — 도구가 늘 보인다, 2026-12-08 개정 — 기능이 꺼져 있어도 보인다).
///
/// 단어가 잡혀 개수가 있으면 결과 판을 열고, 없으면 **단어 없음 판**을 연다
/// (클립보드·이모지 도구처럼 자판 자리에 판이 열리고 가운데에 '단어를 찾을 수 없어요').
/// **기능이 꺼져 있으면(스위치·성경 팩·채움글 중 하나라도 꺼짐) 꺼짐 판**을 연다 — 같은 모양에 두 줄 안내(2026-12-08 사장님 결정).
/// 판이 열려 있으면 어느 판이든 닫는다(판의 '돌아가기'도 같은 탭이다).
@Suite("구절 찾기 도구 누름 — 결과 판·단어 없음 판·꺼짐 판 열기, 닫기")
struct BibleSearchToolTapTests {

    @Test("판이 열려 있으면 닫는다 — 개수·기능 켜짐과 무관(단어 없음 판·꺼짐 판도 같은 토글)")
    func closesOpenPanel() {
        for featureOn in [true, false] {
            #expect(BibleSearchToolTap.action(isPanelOpen: true, isFeatureOn: featureOn, matchCount: 3) == .closePanel)
            #expect(BibleSearchToolTap.action(isPanelOpen: true, isFeatureOn: featureOn, matchCount: nil) == .closePanel)
            #expect(BibleSearchToolTap.action(isPanelOpen: true, isFeatureOn: featureOn, matchCount: 0) == .closePanel)
        }
    }

    @Test("개수가 있으면 결과 판을 연다")
    func opensWithMatches() {
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: true, matchCount: 1) == .openPanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: true, matchCount: 1_000) == .openPanel)
    }

    @Test("★ 단어가 없으면(개수 없음·0건) 단어 없음 판을 연다")
    func noWordPanelWithoutWord() {
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: true, matchCount: nil) == .openNoWordPanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: true, matchCount: 0) == .openNoWordPanel)
    }

    @Test("★ 기능이 꺼져 있으면 개수와 무관하게 꺼짐 판을 연다(2026-12-08)")
    func featureOffPanel() {
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: false, matchCount: nil) == .openFeatureOffPanel)
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: false, matchCount: 0) == .openFeatureOffPanel)
        // 꺼져 있으면 개수가 올 일이 없지만(검색 0회), 와도 꺼짐 판이다 — 결과 판의 구절 행은 넣을 수 없는 기능의 것이다
        #expect(BibleSearchToolTap.action(isPanelOpen: false, isFeatureOn: false, matchCount: 5) == .openFeatureOffPanel)
    }

    @Test("★ 꺼짐 판은 기능이 꺼져 있고 비밀번호 칸이 아닐 때만 남는다 — 앱에서 켜면(설정 즉시 반영) 닫는다")
    func keepsFeatureOffPanel() {
        #expect(BibleSearchToolTap.keepsFeatureOffPanel(isFeatureOn: false, isSecureTextEntry: false))
        #expect(BibleSearchToolTap.keepsFeatureOffPanel(isFeatureOn: false, isSecureTextEntry: nil))
        // 켜졌다 — 판이 '꺼져 있어요'라고 거짓말을 하게 된다
        #expect(!BibleSearchToolTap.keepsFeatureOffPanel(isFeatureOn: true, isSecureTextEntry: false))
        // 비밀번호 칸 — 도구 칸이 접혀 사라지는 자리라 판도 닫는다(결과 판이 비밀번호 칸에서 닫히는 것과 같다)
        #expect(!BibleSearchToolTap.keepsFeatureOffPanel(isFeatureOn: false, isSecureTextEntry: true))
    }

    @Test("문구 — 사장님이 고른 해요체 그대로")
    func noticeText() {
        #expect(BibleSearchText.noWordNotice == "단어를 찾을 수 없어요")
        #expect(BibleSearchText.featureOffLines == ["단어로 구절 찾기가 꺼져 있어요", "글쇠 앱 툴바 탭의 채움글에서 켜 주세요"])
        // 첫 줄의 기능 이름은 도구 이름과 같은 글자다 — 이름을 바꾸면 함께 바뀌어야 한다
        #expect(BibleSearchText.featureOffLines[0].hasPrefix(ToolbarTool.bibleSearch.displayName))
        // VoiceOver 알림은 두 줄을 한 문장씩 이어 읽는다
        #expect(BibleSearchText.featureOffNotice == "단어로 구절 찾기가 꺼져 있어요. 글쇠 앱 툴바 탭의 채움글에서 켜 주세요")
    }

    @Test("★ 기능 켜짐 = 스위치 ∧ 채움글 ∧ 성경 팩 — 비밀번호 칸은 보지 않는다")
    func featureOnIsSettingsOnly() {
        var settings = KeyboardSettings()
        #expect(!settings.isBibleSearchFeatureOn, "기본 꺼짐")
        settings.bibleSearchEnabled = true
        #expect(settings.isBibleSearchFeatureOn)
        var noSnippets = settings; noSnippets.snippetsEnabled = false
        var noPack = settings; noPack.disabledSnippetPacks = [SnippetPack.bible]
        #expect(!noSnippets.isBibleSearchFeatureOn)
        #expect(!noPack.isBibleSearchFeatureOn)
        // 합성 게이트는 이것 ∧ 비밀번호 칸 아님이다
        #expect(settings.allowsBibleSearch(isSecureTextEntry: false))
        #expect(!settings.allowsBibleSearch(isSecureTextEntry: true))
    }
}
