import Foundation
import TadakDomain

/// 채움글 찾기 판의 낱말 칩 하나 — 처음 찾은 말이거나, 꼬리 마지막 줄의 낱말 하나.
///
/// 이름·수·목록은 사용자가 친 글에서 나온다 — 화면에만 쓰고 저장·로그·분석에 넣지 않는다.
public struct SnippetSearchWordChip: Equatable, Sendable {

    public let kind: SearchWordChipKind
    /// 그 말로 찾은 결과. 찾을 말(`hits.query`)의 지울 글은 처음·마지막 낱말만 있다(앞쪽 낱말은 빈 글)
    public let hits: SnippetSearchHits

    /// 칩 이름 — 찾을 말(NFC, 이어진 띄어쓰기는 한 칸)
    public var word: String { hits.query.text }
    public var count: Int { hits.count }
}

/// 채움글 찾기 판 위 줄의 「처음 찾은 말 + 낱말들」 고르기(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md`
/// '2026-12-22 개정 — 낱말마다 고르는 칩'). 구절 찾기 칩(`BibleSearchWordChoices`)과 같게 움직인다.
///
/// `[나 같은 죄인(1)] [나(2)] [같은(2)] [죄인(2)] | [전체(1)] …` — 맨 앞이 처음 찾은 말이고 처음엔 그것이 골라져 있다.
/// 낱말 칩이 하나도 안 생기면 `make`가 nil을 주고 판은 지금과 같다.
///
/// 구절 찾기와 다른 것(설계 '다른 것 1'): 낱말 나누기는 처음 찾기와 같은 `SnippetSearchQuery.words`(문장부호·이모지·낱자도 경계),
/// 한 글자·숫자 낱말도 칩(숫자는 번호 일치), 같은 낱말은 찾기와 같은 접기(영어 대소문자 무시)로 견준다.
public struct SnippetSearchWordChoices: Equatable, Sendable {

    /// 맨 앞은 늘 `.first`, 그 뒤는 꼬리 순서
    public let chips: [SnippetSearchWordChip]
    /// 지금 고른 칩 번호 — 0이 처음 찾은 말
    public let selectedIndex: Int

    /// 펼쳤나·마지막으로 바뀐 시각(2026-12-22 접기) — 새로 만든 값은 늘 접혀 있다
    public let fold: SearchWordFold

    public var selected: SnippetSearchWordChip { chips[selectedIndex] }

    init(chips: [SnippetSearchWordChip], selectedIndex: Int = 0, fold: SearchWordFold = SearchWordFold()) {
        self.chips = chips
        self.selectedIndex = selectedIndex
        self.fold = fold
    }

    /// 접힌 칩 누름·펼친 칩 누름·VoiceOver 쓸기를 적용한 값(`SearchWordFold.step` — 두 판이 한 벌). 아무 일도 없으면 nil.
    /// 누름을 받을지(0.4초)는 부르는 쪽이 먼저 `SearchWordFold.accepts`로 본다
    public func applying(_ action: SearchWordAction, at now: TimeInterval) -> SnippetSearchWordChoices? {
        guard let step = SearchWordFold.step(action, selectedIndex: selectedIndex, chipCount: chips.count, fold: fold, at: now) else {
            return nil
        }
        return SnippetSearchWordChoices(chips: chips, selectedIndex: step.selectedIndex, fold: step.fold)
    }

    /// 칩을 만든다 — **주 스레드 밖에서** 부른다(앞쪽 낱말마다 재료를 한 바퀴 더 훑는다, 설계 '다른 것 3').
    ///
    /// - Parameters:
    ///   - tail: 판을 열 때의 꼬리 — 도구 누름이 조합을 확정한 **뒤**(`InputController.textTail`)
    ///   - isTruncated: 48자 상한으로 꼬리 앞이 잘렸나 — 잘렸으면 맨 앞 낱말은 조각이라 칩이 되지 않는다
    ///   - first: 처음 결과(판을 연 그 결과). 꼬리가 그 지울 글로 끝나지 않으면 nil(판이 곧 닫힌다)
    ///   - catalog: 판의 재료 — 찾기와 같은 범위(`SnippetSearcher.wordHits` — 기본 제공 묶음의 헌법은 단축어와 제목만)
    /// - Returns: 낱말 칩이 하나라도 남으면 값, 아니면 nil. 도중에 취소되면 nil
    public static func make(
        tail: String, isTruncated: Bool, first: SnippetSearchResult, catalog: SnippetSearchCatalog
    ) -> SnippetSearchWordChoices? {
        guard first.hits.count > 0, tail.hasSuffix(first.hits.query.deletion) else { return nil }
        var chips: [SnippetSearchWordChip] = []
        for candidate in candidates(tail: tail, isTruncated: isTruncated, first: first) {
            guard !Task.isCancelled else { return nil }
            // 마지막 낱말은 처음 찾기가 이미 훑었다(`lastWord`) — 다시 세지 않는다
            // 수는 그 낱말 하나를 찾기에 넣은 값이다(똑같은 말, 0이고 4글자 이상이면 내용 모두 무시 — 2026-12-23)
            let hits = candidate.kind == .lastWord
                ? first.lastWord ?? SnippetSearcher.wordHits(for: candidate.query, in: catalog)
                : SnippetSearcher.wordHits(for: candidate.query, in: catalog)
            guard hits.count > 0 else { continue }
            chips.append(SnippetSearchWordChip(kind: candidate.kind, hits: hits))
        }
        guard !Task.isCancelled, !chips.isEmpty else { return nil }
        return SnippetSearchWordChoices(chips: [SnippetSearchWordChip(kind: .first, hits: first.hits)] + chips)
    }

    /// 셀 낱말과 종류(꼬리 순서) — 수를 세기 전에 거를 수 있는 것은 여기서 다 거른다
    static func candidates(
        tail: String, isTruncated: Bool, first: SnippetSearchResult
    ) -> [(query: SnippetSearchQuery, kind: SearchWordChipKind)] {
        let words = SnippetSearchQuery.words(inTail: tail, isTruncated: isTruncated)
        var seen = Set<String>()
        var picked: [(query: SnippetSearchQuery, kind: SearchWordChipKind)] = []
        // 뒤에서부터 — 같은 낱말은 마지막으로 나온 자리 하나만 남긴다(마지막 자리면 마지막 낱말 종류)
        for (index, word) in words.enumerated().reversed() {
            guard seen.insert(SnippetTextScanner.foldedText(word.text)).inserted else { continue }
            let isLast = index == words.count - 1
            if isLast, first.hits.query.wordCount == 1 { continue }   // 처음 찾은 말이 곧 마지막 낱말 — 같은 칩이 된다
            picked.append((word, isLast ? .lastWord : .earlierWord))
        }
        return picked.reversed()
    }

    /// VoiceOver 조정 가능한 요소의 값 — '나, 2개, 4개 중 2번째'. 앞쪽 낱말이면 끝에 '친 글은 그대로 둬요'(구절 찾기와 같은 모양·같은 문구)
    public var spokenValue: String {
        let chip = selected
        let value = "\(SnippetSearchText.spokenCount(name: chip.word, count: chip.count)), \(chips.count)개 중 \(selectedIndex + 1)번째"
        return chip.kind == .earlierWord ? "\(value), \(BibleSearchText.keepsTypedTextNote)" : value
    }
}

/// 판을 연 뒤 낱말 수를 주 스레드 밖에서 센다(설계 '다른 것 3'). 판을 열 때마다 세대를 올리고, 닫으면 취소한다 —
/// 늦게 온 결과는 **세대가 같고 ∧ 지금 판이 같은 처음 결과로 열려 있을 때만** 반영한다.
/// 구절 찾기의 `BibleSearchWordCounter`와 같은 모양이다(찾는 함수·결과 타입이 달라 따로 둔다 — 설계 '같이 쓸 코드와 따로 둘 코드').
@MainActor
public final class SnippetSearchWordCounter {

    /// 판을 열거나 닫을 때마다 오른다
    public private(set) var generation = 0

    private var task: Task<Void, Never>?
    private var scanTask: Task<SnippetSearchWordChoices?, Never>?

    public init() {}

    deinit {
        task?.cancel()
        scanTask?.cancel()
    }

    /// 늦은 결과를 받아도 되나 — 순수 판정(시험이 고정한다)
    public static func accepts(
        countedGeneration: Int, currentGeneration: Int, countedFirst: SnippetSearchResult, currentPanel: SnippetSearchPanel?
    ) -> Bool {
        countedGeneration == currentGeneration && currentPanel?.firstResult == countedFirst
    }

    /// 세기 시작 — 앞 세기는 취소한다.
    /// - Parameters:
    ///   - currentPanel: 결과가 왔을 때의 지금 판
    ///   - deliver: 받아도 될 때만 한 번 불린다(주 스레드)
    public func start(
        tail: String, isTruncated: Bool, first: SnippetSearchResult, catalog: SnippetSearchCatalog,
        currentPanel: @escaping () -> SnippetSearchPanel?,
        deliver: @escaping (SnippetSearchWordChoices) -> Void
    ) {
        cancel()
        let counted = generation
        let scan = Task.detached(priority: .userInitiated) { () -> SnippetSearchWordChoices? in
            SnippetSearchWordChoices.make(tail: tail, isTruncated: isTruncated, first: first, catalog: catalog)
        }
        scanTask = scan
        task = Task { [weak self] in
            let choices = await scan.value
            guard let self else { return }
            if self.scanTask == scan { self.scanTask = nil }   // 항목 번호(낱말 넷이면 많아야 수백 KB)를 붙들지 않는다
            guard !scan.isCancelled, let choices else { return }
            guard Self.accepts(countedGeneration: counted, currentGeneration: self.generation,
                               countedFirst: first, currentPanel: currentPanel()) else { return }
            deliver(choices)
        }
    }

    /// 판을 닫음 — 세는 일을 멈추고 세대를 올려 늦은 결과를 버린다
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
