import Foundation
import Testing
@testable import KeyboardCore

// 낱말 칩 접기 — 두 찾기 판이 같이 쓰는 판정(PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md` 11절,
// `snippet-search-tool.md` '2026-12-22 개정 — 낱말 칩 접기'). 시각은 밖에서 넣는다(조립 지점은 `systemUptime`).

@Suite("낱말 칩 접기 — 판정 한 벌")
struct SearchWordFoldTests {

    private typealias Fold = SearchWordFold

    @Test("새 값은 접혀 있고 바뀐 적이 없다")
    func startsFolded() {
        #expect(Fold().isExpanded == false)
        #expect(Fold().changedAt == nil)
    }

    @Test("접힌 칩 누름(toggle) → 펼침 + 시각, 펼친 묶음의 toggle → 접힘 + 시각. 고른 칩은 그대로")
    func toggle() throws {
        let opened = try #require(Fold.step(.toggle, selectedIndex: 2, chipCount: 4, fold: Fold(), at: 10))
        #expect(opened.selectedIndex == 2)
        #expect(opened.fold.isExpanded)
        #expect(opened.fold.changedAt == 10)
        let closed = try #require(Fold.step(.toggle, selectedIndex: 2, chipCount: 4, fold: opened.fold, at: 11))
        #expect(closed.selectedIndex == 2)
        #expect(closed.fold.isExpanded == false)
        #expect(closed.fold.changedAt == 11)
    }

    @Test("펼친 칸에서 다른 칩 고름 → 그 칩 + 접힘 + 시각")
    func chooseOther() throws {
        let opened = try #require(Fold.step(.toggle, selectedIndex: 0, chipCount: 4, fold: Fold(), at: 1)).fold
        let chosen = try #require(Fold.step(.choose(3), selectedIndex: 0, chipCount: 4, fold: opened, at: 5))
        #expect(chosen.selectedIndex == 3)
        #expect(chosen.fold.isExpanded == false)
        #expect(chosen.fold.changedAt == 5)
    }

    @Test("고른 칩을 다시 누름 → 접기만(고른 칩 그대로 — 다시 찾지 않는다)")
    func chooseSameFoldsOnly() throws {
        let opened = try #require(Fold.step(.toggle, selectedIndex: 1, chipCount: 4, fold: Fold(), at: 1)).fold
        let folded = try #require(Fold.step(.choose(1), selectedIndex: 1, chipCount: 4, fold: opened, at: 2))
        #expect(folded.selectedIndex == 1)
        #expect(folded.fold.isExpanded == false)
        #expect(folded.fold.changedAt == 2)
    }

    @Test("VoiceOver 쓸기(adjust) → 다른 칩, 접힘·시각은 그대로. 끝·같은 번호는 아무 일 없음")
    func adjust() throws {
        let opened = try #require(Fold.step(.toggle, selectedIndex: 0, chipCount: 3, fold: Fold(), at: 1)).fold
        let next = try #require(Fold.step(.adjust(1), selectedIndex: 0, chipCount: 3, fold: opened, at: 9))
        #expect(next.selectedIndex == 1)
        #expect(next.fold == opened, "쓸어 바꿔도 펼침·접힘이 바뀌지 않는다")
        let folded = try #require(Fold.step(.adjust(2), selectedIndex: 1, chipCount: 3, fold: Fold(), at: 9))
        #expect(folded.fold == Fold())
        #expect(Fold.step(.adjust(1), selectedIndex: 1, chipCount: 3, fold: Fold(), at: 9) == nil)
        #expect(Fold.step(.adjust(3), selectedIndex: 1, chipCount: 3, fold: Fold(), at: 9) == nil)
        #expect(Fold.step(.adjust(-1), selectedIndex: 0, chipCount: 3, fold: Fold(), at: 9) == nil)
    }

    @Test("없는 번호를 고르면 아무 일 없음")
    func invalidChoose() {
        #expect(Fold.step(.choose(4), selectedIndex: 0, chipCount: 4, fold: Fold(), at: 1) == nil)
        #expect(Fold.step(.choose(-1), selectedIndex: 0, chipCount: 4, fold: Fold(), at: 1) == nil)
    }

    @Test("누름 판정 — 바뀐 지 0.4초 안이면 거절, 지나면 받음, 바뀐 적 없거나 칩이 없으면 받음")
    func tapGate() throws {
        // 바뀐 시각 0 — 경계 0.4를 부동소수 오차 없이 본다
        let opened = try #require(Fold.step(.toggle, selectedIndex: 0, chipCount: 2, fold: Fold(), at: 0)).fold
        #expect(Fold.tapQuietInterval == 0.4)
        #expect(Fold.accepts(.tap, fold: opened, at: 0) == false)
        #expect(Fold.accepts(.tap, fold: opened, at: 0.39) == false)
        #expect(Fold.accepts(.tap, fold: opened, at: 0.33) == false, "SE2에서 글이 들어간 두 번 누름 간격")
        #expect(Fold.accepts(.tap, fold: opened, at: 0.4))
        #expect(Fold.accepts(.tap, fold: opened, at: 5))
        #expect(Fold.accepts(.tap, fold: Fold(), at: 0), "바뀐 적 없음")
        #expect(Fold.accepts(.tap, fold: nil, at: 0), "낱말 칩이 없는 판")
    }

    @Test("VoiceOver 쓸기는 거르지 않는다 — 자리를 누르는 것이 아니다")
    func adjustIsNotFiltered() throws {
        let opened = try #require(Fold.step(.toggle, selectedIndex: 0, chipCount: 2, fold: Fold(), at: 100)).fold
        #expect(Fold.accepts(.adjust, fold: opened, at: 100))
        #expect(SearchWordAction.adjust(1).input == .adjust)
        #expect(SearchWordAction.toggle.input == .tap)
        #expect(SearchWordAction.choose(1).input == .tap)
    }

    @Test("빠르게 두 번 — 펼친 뒤 둘째 누름은 버려져 펼친 채로 남는다(판정 → 적용 차례)")
    func doubleTapStaysExpanded() throws {
        var fold = Fold()
        var selected = 0
        for (time, action) in [(10.0, SearchWordAction.toggle), (10.12, .choose(0))] {
            guard Fold.accepts(action.input, fold: fold, at: time),
                  let step = Fold.step(action, selectedIndex: selected, chipCount: 3, fold: fold, at: time) else { continue }
            fold = step.fold
            selected = step.selectedIndex
        }
        #expect(fold.isExpanded)
        #expect(selected == 0)
    }
}
