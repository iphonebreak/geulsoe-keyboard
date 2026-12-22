import Foundation

/// 낱말마다 고르는 칩 — 구절 찾기 판과 채움글 찾기 판이 **같이 쓰는** 것(v1.6.0, PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md`,
/// `snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩'). 두 도구가 '똑같이 움직인다'는 것을 이 한 곳이 지킨다.
///
/// 따로 두는 것: 낱말 나누기(구절 = 띄어쓰기, 채움글 = `SnippetSearchQuery.words`), 찾기와 수, 거르기 규칙, 판 상태, 세는 일의 배선.

/// 칩 종류 — 넣는 길이 칩마다 다르다
public enum SearchWordChipKind: Equatable, Sendable {
    /// 처음 찾은 말 — 그 말을 지우고 넣는다(지금 길)
    case first
    /// 마지막 낱말 — 그 낱말을 지우고 넣는다(커서 바로 앞이라 지울 수 있다)
    case lastWord
    /// 앞쪽 낱말 — 아무것도 지우지 않고 커서 자리에 넣는다
    case earlierWord
}

/// 앞쪽 낱말로 찾은 글을 넣을 때의 글
public enum SearchWordInsertion {

    /// 꼬리가 글자로 끝나면 앞에 띄어쓰기 하나를 더한다 — 친 글 바로 뒤에 붙지 않게.
    /// 꼬리가 비었거나 띄어쓰기·줄바꿈으로 끝나면 더하지 않는다(판이 열린 동안은 판을 닫는 기준이 이미 그런 꼬리를 막는다)
    /// - Parameter text: 넣을 글(구절은 머리말까지 붙인 글)
    public static func earlierWordText(_ text: String, tail: String) -> String {
        let needsSpace = tail.last.map { !$0.isWhitespace } ?? false
        return needsSpace ? " " + text : text
    }
}

// MARK: - 낱말 칩 접기 (2026-12-22, PDR `bible-search-word-chips.md` 11절 · `snippet-search-tool.md` '낱말 칩 접기')

/// 판의 누름이 어디서 왔나 — 손가락 누름은 접힘이 바뀐 직후 거르고, VoiceOver 위아래 쓸기는 거르지 않는다(자리를 누르는 것이 아니다)
public enum SearchPanelInput: Equatable, Sendable {
    /// 자리를 누름(목록 줄·책 칩·종류 칩·낱말 칩·접힌 칩, VoiceOver 두 번 탭 포함)
    case tap
    /// VoiceOver 위아래 쓸기(조절 가능한 요소의 늘리기·줄이기)
    case adjust
}

/// 낱말 칩 묶음에 하는 일
public enum SearchWordAction: Equatable, Sendable {
    /// 접힌 칩 누름(펼침) · 펼친 묶음 접기
    case toggle
    /// 펼친 칸의 칩 누름 — 다른 칩이면 그 칩을 고르고 접는다, 고른 칩이면 접기만 한다(다시 찾지 않는다)
    case choose(Int)
    /// VoiceOver 쓸기로 이웃 칩 고르기 — 접힘은 그대로
    case adjust(Int)

    public var input: SearchPanelInput {
        if case .adjust = self { return .adjust }
        return .tap
    }
}

/// 낱말 칩이 펼쳐졌나와 마지막으로 바뀐 시각 — 낱말 칩 값(`BibleSearchWordChoices`·`SnippetSearchWordChoices`) 안에 든다.
///
/// 판을 닫으면 칩 값이 사라지고, 열면 세기가 새 값을 끼우므로 **판은 늘 접힌 채 열린다** — 뷰 상태에 두지 않는다
/// (키보드의 SwiftUI 호스트는 다시 쓰여 뷰 상태가 남는다).
public struct SearchWordFold: Equatable, Sendable {

    /// 접힘이 바뀐 뒤 판의 누름을 버리는 시간 — 접고 펼치면 칩과 목록 자리가 옮겨 가, 빠르게 두 번 누르면 둘째 누름이 목록 줄에 떨어져
    /// 글이 들어간다(11-4절). 움직임(0.2초)보다 길다.
    /// 처음 0.3초였다 — SE2에서 약 0.33초 간격 두 번 누름의 둘째가 창 밖이라 목록 줄에 글이 들어갔다. 아이폰이 두 번 누름으로 보는
    /// 간격(0.35초 안팎)을 덮도록 0.4초로 늘렸다(2026-12-22 진행자 결정)
    public static let tapQuietInterval: TimeInterval = 0.4

    public let isExpanded: Bool
    /// 마지막으로 펼치거나 접은 시각(`systemUptime`). 한 번도 바뀌지 않았으면 nil
    public let changedAt: TimeInterval?

    public init() {
        self.init(isExpanded: false, changedAt: nil)
    }

    init(isExpanded: Bool, changedAt: TimeInterval?) {
        self.isExpanded = isExpanded
        self.changedAt = changedAt
    }

    /// 이 누름을 받나 — 손가락 누름은 접힘이 바뀐 뒤 0.4초 동안 버린다. 낱말 칩이 없는 판(`fold == nil`)·쓸기는 늘 받는다
    public static func accepts(_ input: SearchPanelInput, fold: SearchWordFold?, at now: TimeInterval) -> Bool {
        guard input == .tap, let changedAt = fold?.changedAt else { return true }
        return now - changedAt >= tapQuietInterval
    }

    /// 한 번 일한 결과 — 고른 칩 번호와 접힘
    public struct Step: Equatable, Sendable {
        public let selectedIndex: Int
        public let fold: SearchWordFold
    }

    /// 일 하나를 적용한다. 아무 일도 없으면 nil(없는 번호, 쓸기로 같은 번호)
    public static func step(
        _ action: SearchWordAction, selectedIndex: Int, chipCount: Int, fold: SearchWordFold, at now: TimeInterval
    ) -> Step? {
        switch action {
        case .toggle:
            return Step(selectedIndex: selectedIndex, fold: SearchWordFold(isExpanded: !fold.isExpanded, changedAt: now))
        case .choose(let index):
            guard (0..<chipCount).contains(index) else { return nil }
            return Step(selectedIndex: index, fold: SearchWordFold(isExpanded: false, changedAt: now))
        case .adjust(let index):
            guard (0..<chipCount).contains(index), index != selectedIndex else { return nil }
            return Step(selectedIndex: index, fold: fold)
        }
    }
}
