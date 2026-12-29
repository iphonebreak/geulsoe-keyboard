import Foundation
@testable import KeyboardCore

// 시험 도우미 — 낱말 칩 하나를 고른 값. 예전 제품 API(`selecting(_:)`·`choosingWord(_:)`) 자리였고,
// 2026-12-22 낱말 칩 접기부터 제품은 `applying(.choose(_:), at:)` 한 길만 쓴다. 고르기 결과(목록·종류·말)를 보는 시험이
// 그 길을 그대로 지나도록 여기서 감싼다 — 이미 고른 칩·없는 번호는 예전처럼 nil(접기만 하는 길은 `SearchWordFoldTests`가 본다)

extension BibleSearchWordChoices {
    func selecting(_ index: Int) -> BibleSearchWordChoices? {
        guard index != selectedIndex else { return nil }
        return applying(.choose(index), at: 0)
    }
}

extension SnippetSearchWordChoices {
    func selecting(_ index: Int) -> SnippetSearchWordChoices? {
        guard index != selectedIndex else { return nil }
        return applying(.choose(index), at: 0)
    }
}

extension SnippetSearchPanel {
    func choosingWord(_ index: Int) -> SnippetSearchPanel? {
        guard let choices = wordChoices, index != choices.selectedIndex else { return nil }
        return applyingWordAction(.choose(index), at: 0)
    }
}
