import Foundation
import TadakDomain

/// 구절 찾기 판의 낱말 칩 하나 — 처음 찾은 말이거나, 꼬리 마지막 줄의 낱말 하나.
///
/// 이름(`word`)·수·주소는 사용자가 친 글에서 나온다 — 화면에만 쓰고 저장·로그·분석에 넣지 않는다.
public struct BibleSearchWordChip: Equatable, Sendable {

    /// 넣는 길이 칩마다 다르다(PDR `bible-search-word-chips.md` 6절) — 채움글 찾기 판과 한 벌(`SearchWordChipKind`)
    public typealias Kind = SearchWordChipKind

    public let kind: Kind
    /// 칩 이름이자 찾은 말 — 사용자가 친 원문 그대로. 처음 칩이면 `BibleSearchResult.matchedQuery`
    public let word: String
    /// 그 말로 찾은 주소(랭킹 순, 최대 `BibleSearchCascade.defaultResultLimit`)
    public let matches: [BibleVerseMatch]

    public var count: Int { matches.count }

    public init(kind: Kind, word: String, matches: [BibleVerseMatch]) {
        self.kind = kind
        self.word = word
        self.matches = matches
    }
}

/// 구절 찾기 판 위 줄의 「처음 찾은 말 + 낱말들」 고르기(PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md` 2절·5절).
///
/// `[사람 예수(5)] [포도주(181)] [사람 999+] [예수 999+] | [전체(5)] …` — 맨 앞이 처음 찾은 말이고 처음엔 그것이 골라져 있다.
/// 낱말 칩이 하나도 안 생기면 `make`가 nil을 주고 판은 지금과 같다.
///
/// 낱말 나누기는 캐스케이드와 같게 **공백만** 본다(`BibleSearchCascade.search`) — 채움글 찾기의 문장부호 경계를 가져오면
/// 처음 찾은 말과 칩 낱말이 서로 다른 규칙으로 잘린다. 채움글 찾기 판도 같은 칩을 단다(2026-12-22 — `SnippetSearchWordChoices`).
/// 칩 종류·앞 띄어쓰기는 한 벌(`SearchWordChips.swift`)이고, 낱말 나누기·찾기·거르기가 달라 이 타입은 따로 둔다.
public struct BibleSearchWordChoices: Equatable, Sendable {

    /// 맨 앞은 늘 `.first`, 그 뒤는 꼬리 순서
    public let chips: [BibleSearchWordChip]
    /// 지금 고른 칩 번호 — 0이 처음 찾은 말
    public let selectedIndex: Int

    /// 펼쳤나·마지막으로 바뀐 시각(2026-12-22 접기) — 새로 만든 값은 늘 접혀 있다
    public let fold: SearchWordFold

    public var selected: BibleSearchWordChip { chips[selectedIndex] }

    init(chips: [BibleSearchWordChip], selectedIndex: Int = 0, fold: SearchWordFold = SearchWordFold()) {
        self.chips = chips
        self.selectedIndex = selectedIndex
        self.fold = fold
    }

    /// 접힌 칩 누름·펼친 칩 누름·VoiceOver 쓸기를 적용한 값(`SearchWordFold.step` — 두 판이 한 벌). 아무 일도 없으면 nil.
    /// 누름을 받을지(0.4초)는 부르는 쪽이 먼저 `SearchWordFold.accepts`로 본다
    public func applying(_ action: SearchWordAction, at now: TimeInterval) -> BibleSearchWordChoices? {
        guard let step = SearchWordFold.step(action, selectedIndex: selectedIndex, chipCount: chips.count, fold: fold, at: now) else {
            return nil
        }
        return BibleSearchWordChoices(chips: chips, selectedIndex: step.selectedIndex, fold: step.fold)
    }

    /// 칩을 만든다 — **주 스레드 밖에서** 부른다(낱말 다섯이면 훑기가 최대 다섯 바퀴 더 돈다, 3절).
    ///
    /// - Parameters:
    ///   - tail: 판을 열 때의 꼬리 — 도구 누름이 조합을 확정한 **뒤**(`InputController.textTail`)
    ///   - isTruncated: 48자 상한으로 꼬리 앞이 잘렸나(`textTailIsTruncated`) — 잘렸으면 맨 앞 낱말은 조각이라 칩이 되지 않는다
    ///   - first: 처음 결과(도구 아이콘의 수를 낸 그 결과). 꼬리가 그 말로 끝나지 않으면 nil(판이 곧 닫힌다)
    ///   - count: 낱말 하나를 캐스케이드에 넣은 것과 같은 찾기(`BibleSearchCascade.search(tail:)`) — 정확 먼저,
    ///     0개이고 공백 뺀 4글자 이상이면 띄어쓰기 무시로 한 번 더. 같은 규칙을 여기서 새로 짜지 않는다
    /// - Returns: 낱말 칩이 하나라도 남으면 값, 아니면 nil. 도중에 취소되면 nil
    public static func make(
        tail: String, isTruncated: Bool, first: BibleSearchResult, count: (String) -> BibleSearchResult?
    ) -> BibleSearchWordChoices? {
        guard !first.matches.isEmpty, tail.hasSuffix(first.typedText) else { return nil }
        var chips: [BibleSearchWordChip] = []
        for candidate in candidates(tail: tail, isTruncated: isTruncated, first: first) {
            guard !Task.isCancelled else { return nil }
            guard let found = count(candidate.word), !found.matches.isEmpty else { continue }
            chips.append(BibleSearchWordChip(kind: candidate.kind, word: candidate.word, matches: found.matches))
        }
        guard !Task.isCancelled, !chips.isEmpty else { return nil }
        let head = BibleSearchWordChip(kind: .first, word: first.matchedQuery, matches: first.matches)
        return BibleSearchWordChoices(chips: [head] + chips)
    }

    /// 셀 낱말과 종류(꼬리 순서) — 수를 세기 전에 거를 수 있는 것은 여기서 다 거른다(2절 표).
    static func candidates(
        tail: String, isTruncated: Bool, first: BibleSearchResult
    ) -> [(word: String, kind: BibleSearchWordChip.Kind)] {
        guard let lastCharacter = tail.last, !lastCharacter.isWhitespace else { return [] }
        // 처음 찾기가 보는 낱말과 같게 — 공백으로 나눈 마지막 다섯 낱말
        let words = tail.split(whereSeparator: { $0.isWhitespace }).suffix(BibleSearchCascade.wordWindowLimit)
        guard let lastWord = words.last else { return [] }
        // 마지막 줄의 낱말만 — 꼬리에는 앞 줄·붙여넣은 글이 남는다
        let lineStart = tail.lastIndex(where: { $0.isNewline }).map { tail.index(after: $0) } ?? tail.startIndex

        var seen = Set<Substring>()
        var picked: [(word: String, kind: BibleSearchWordChip.Kind)] = []
        // 뒤에서부터 — 같은 낱말은 마지막으로 나온 자리 하나만 남긴다
        for word in words.reversed() {
            guard word.startIndex >= lineStart else { break }
            guard seen.insert(word).inserted else { continue }
            if isTruncated, word.startIndex == tail.startIndex { continue }   // 잘린 낱말 조각
            guard word.count >= BibleSearchCascade.minimumQueryLength else { continue }
            let isLast = word.endIndex == lastWord.endIndex
            if isLast, word == first.typedText { continue }   // 처음 찾은 말과 같은 칩이 된다
            picked.append((String(word), isLast ? .lastWord : .earlierWord))
        }
        return picked.reversed()
    }

    /// VoiceOver 조정 가능한 요소의 값 — '포도주, 181건, 4개 중 2번째'. 앞쪽 낱말이면 끝에 '친 글은 그대로 둬요'
    /// (`BibleBookFilter.spokenValue`와 같은 모양, 수 표기는 부르는 쪽이 `BibleCountText`로 만든다)
    public func spokenValue(count: (Int) -> String) -> String {
        let chip = selected
        let value = "\(chip.word), \(count(chip.count)), \(chips.count)개 중 \(selectedIndex + 1)번째"
        return chip.kind == .earlierWord ? "\(value), \(BibleSearchText.keepsTypedTextNote)" : value
    }
}

/// 구절 줄 누름 — 넣을지, 어떻게 넣을지(6절). 조립 지점은 `insertSearched` 한 줄로 넣는다(채움글 찾기와 같은 배선).
public enum BibleSearchRowTap {

    /// - Parameters:
    ///   - isPanelOpen: 결과 판이 열려 있나. 첫 누름이 판을 닫으므로 빨리 두 번 누르면 둘째는 여기서 걸린다(세 종류 모두)
    ///   - rows: 지금 판의 줄 — 그 줄이 없으면(옛 낱말 목록의 늦은 누름) 넣지 않는다
    ///   - first: 처음 결과. 칩이 없으면(nil) 처음 칩을 고른 것과 같다
    ///   - tail: 지금 꼬리 — 앞쪽 낱말로 넣을 때 앞 띄어쓰기를 정한다
    /// - Returns: 처음·마지막 낱말은 `.replace`(지울 글 = 그 말, 칩 확인과 꼬리 정합은 넣는 쪽이 한다),
    ///   앞쪽 낱말은 `.insert(" " + 머리말 + 본문)` — 꼬리가 비었거나 띄어쓰기·줄바꿈으로 끝나면 앞 띄어쓰기 없음.
    ///   앞쪽 낱말은 지우지 않아 꼬리 정합이 없으므로 선택 영역·방금 넣은 뒤 보류를 여기서 본다(`ReplacementGate`)
    public static func insertion(
        row: BibleSearchRow, isPanelOpen: Bool, rows: [BibleSearchRow], first: BibleSearchResult?,
        choices: BibleSearchWordChoices?, prefixEnabled: Bool, tail: String,
        hasSelectedText: Bool, isHeldAfterInsertion: Bool
    ) -> SnippetSearchInsertion {
        guard isPanelOpen, let first, rows.contains(row) else { return .none }
        let chip = choices?.selected ?? BibleSearchWordChip(kind: .first, word: first.matchedQuery, matches: first.matches)
        // 머리말은 정규 표기 — 사용자가 친 말은 절 주소가 아니다(채움글 성경 경로의 `[창 1:1] `)
        let reference = row.reference(includingBook: true)
        let prefix = prefixEnabled ? "[\(reference)] " : nil
        func replacing(_ trigger: String) -> SnippetSearchInsertion {
            .replace(SnippetSuggestion(trigger: trigger, title: reference, body: row.text, prefix: prefix))
        }
        switch chip.kind {
        case .first:
            return replacing(first.typedText)
        case .lastWord:
            return replacing(chip.word)
        case .earlierWord:
            guard ReplacementGate.allowsSnippetInsertion(isHeldAfterInsertion: isHeldAfterInsertion,
                                                         hasSelectedText: hasSelectedText) else { return .none }
            let text = SnippetSuggestion(trigger: chip.word, title: reference, body: row.text, prefix: prefix).insertedText
            return .insert(SearchWordInsertion.earlierWordText(text, tail: tail))
        }
    }
}

/// 판을 열 때 낱말 수를 주 스레드 밖에서 센다(3절). 판을 열 때마다 세대를 올리고, 닫으면 취소한다 —
/// 늦게 온 결과는 **세대가 같고 ∧ 결과 판이 열려 있고 ∧ 처음 결과의 `typedText`가 같을 때만** 반영한다.
@MainActor
public final class BibleSearchWordCounter {

    /// 판을 열거나 닫을 때마다 오른다
    public private(set) var generation = 0

    private let count: @Sendable (String) -> BibleSearchResult?
    private var task: Task<Void, Never>?
    private var scanTask: Task<BibleSearchWordChoices?, Never>?

    public init(count: @escaping @Sendable (String) -> BibleSearchResult?) {
        self.count = count
    }

    public convenience init(cascade: BibleSearchCascade) {
        self.init(count: { cascade.search(tail: $0) })
    }

    deinit {
        task?.cancel()
        scanTask?.cancel()
    }

    /// 늦은 결과를 받아도 되나 — 순수 판정(시험이 고정한다)
    public static func accepts(
        countedGeneration: Int, currentGeneration: Int, isResultsPanelOpen: Bool,
        countedTypedText: String, currentTypedText: String?
    ) -> Bool {
        countedGeneration == currentGeneration && isResultsPanelOpen && countedTypedText == currentTypedText
    }

    /// 세기 시작 — 앞 세기는 취소한다.
    /// - Parameters:
    ///   - currentState: 결과가 왔을 때 지금 판이 결과 판으로 열려 있나, 지금 처음 결과의 `typedText`
    ///   - deliver: 받아도 될 때만 한 번 불린다(주 스레드)
    public func start(
        tail: String, isTruncated: Bool, first: BibleSearchResult,
        currentState: @escaping () -> (isResultsPanelOpen: Bool, typedText: String?),
        deliver: @escaping (BibleSearchWordChoices) -> Void
    ) {
        cancel()
        let counted = generation
        let count = self.count
        let scan = Task.detached(priority: .userInitiated) { () -> BibleSearchWordChoices? in
            BibleSearchWordChoices.make(tail: tail, isTruncated: isTruncated, first: first, count: count)
        }
        scanTask = scan
        task = Task { [weak self] in
            let choices = await scan.value
            guard let self else { return }
            if self.scanTask == scan { self.scanTask = nil }   // 주소(최대 다섯 x 1,000)를 붙들지 않는다
            guard !scan.isCancelled, let choices else { return }
            let state = currentState()
            guard Self.accepts(countedGeneration: counted, currentGeneration: self.generation,
                               isResultsPanelOpen: state.isResultsPanelOpen,
                               countedTypedText: first.typedText, currentTypedText: state.typedText) else { return }
            deliver(choices)
        }
    }

    /// 판을 닫음 — 세는 일을 멈추고 세대를 올려 늦은 결과를 버린다. `task` 핸들은 남긴다(시험이 끝을 기다린다 — 취소된 일은 곧 끝난다)
    public func cancel() {
        generation += 1
        task?.cancel()
        scanTask?.cancel()
        scanTask = nil
    }

    /// 시험용 — 지금 세는 일이 끝날 때까지 기다린다
    func waitUntilIdle() async {
        await task?.value
    }
}
