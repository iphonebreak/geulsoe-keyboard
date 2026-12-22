import TadakDomain

/// 한 찾을 말에 걸린 항목들 — 번호만 든다
public struct SnippetSearchHits: Equatable, Sendable {
    public let query: SnippetSearchQuery
    /// 단축어·제목·번호에 걸린 것 — 첫머리가 맞은 것이 앞
    public let titles: [SnippetSearchItemID]
    /// 내용에만 걸린 것
    public let bodies: [SnippetSearchItemID]

    public var count: Int { titles.count + bodies.count }
}

public struct SnippetSearchResult: Equatable, Sendable {
    /// 하나라도 걸리는 **가장 긴 말**의 결과
    public let hits: SnippetSearchHits
    /// 마지막 낱말 하나의 결과 — 찾은 말이 **두 낱말 이상일 때만**(한 낱말이면 `hits`가 곧 그것이다). 처음 찾을 때 공짜로 나온다.
    /// 낱말 칩의 마지막 낱말 칩이 이 값을 쓴다(2026-12-22 — 옛 다시 찾기 칩 `narrower`. 개수가 같아도 둔다: 지우는 글이 다르다)
    public let lastWord: SnippetSearchHits?
}

/// 채움글 찾기(PDR `snippet-search-tool.md` 3절) — 도구를 **누를 때 한 번**, 마지막 낱말로 한 바퀴 훑고, 더 긴 말은 거기 걸린 항목에서만 본다.
/// 도구 아이콘의 개수(2026-12-21, `SnippetSearchToolBadge`)도 이 함수를 그대로 부른다 — 누를 때 다시 찾아도 같은 값이다.
/// 범위는 가져온 팩과 내 채움글뿐이다(기본 제공 묶음은 건너뛴다, `SnippetSearchCatalog.Section.isWordSearchable`).
public enum SnippetSearcher {

    /// - Returns: 낱말이 없거나 아무것도 걸리지 않으면 nil
    public static func search(tail: String, isTruncated: Bool, in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        search(SnippetSearchQuery.windows(inTail: tail, isTruncated: isTruncated), in: catalog)
    }

    static func search(_ windows: [SnippetSearchQuery], in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        guard let lastWord = windows.last else { return nil }
        let lastHits = hits(for: lastWord, in: catalog)
        // 더 긴 말은 마지막 낱말로 끝나므로, 긴 말이 걸리는 항목에는 마지막 낱말도 걸린다 — 나머지 항목은 볼 필요가 없다
        let candidates = endsWithWholeWord(windows) ? Set(lastHits.titles + lastHits.bodies) : nil
        for query in windows.dropLast() {
            let hits = hits(for: query, in: catalog, among: candidates)
            guard hits.count > 0 else { continue }
            return SnippetSearchResult(hits: hits, lastWord: lastHits)
        }
        return lastHits.count > 0 ? SnippetSearchResult(hits: lastHits, lastWord: nil) : nil
    }

    /// 긴 말 안에서도 마지막 낱말이 낱말 첫머리인가. 옛 결합형 낱자에 바로 붙은 말(`가ᆢ나`)은 아니어서 항목을 줄이지 않고 모두 본다
    private static func endsWithWholeWord(_ windows: [SnippetSearchQuery]) -> Bool {
        guard let longest = windows.first, let lastWord = windows.last else { return true }
        return SnippetTextScanner(query: lastWord.text).wordStarts(in: longest.text).last?.upperBound == longest.text.utf8.count
    }

    private enum Rank { case head, middle, body }

    /// - Parameter candidates: 볼 항목들. nil이면 모두
    static func hits(
        for query: SnippetSearchQuery, in catalog: SnippetSearchCatalog, among candidates: Set<SnippetSearchItemID>? = nil
    ) -> SnippetSearchHits {
        let scanner = SnippetTextScanner(query: query.text)
        let number = query.number
        var heads: [SnippetSearchItemID] = []
        var middles: [SnippetSearchItemID] = []
        var bodies: [SnippetSearchItemID] = []
        func add(_ rank: @autoclosure () -> Rank?, _ section: Int, _ item: Int) {
            let id = SnippetSearchItemID(section: section, item: item)
            guard candidates?.contains(id) ?? true else { return }
            switch rank() {
            case .head: heads.append(id)
            case .middle: middles.append(id)
            case .body: bodies.append(id)
            case nil: break
            }
        }
        // 기본 제공 묶음은 낱말로 찾지 않는다(2026-12-21) — 묶음 번호는 그대로 두고 건너뛰기만 한다(훑어보기 번호와 같은 자리)
        for (sectionIndex, section) in catalog.sections.enumerated() where section.isWordSearchable {
            switch section.items {
            case .entries(let entries):
                for index in entries.indices { add(rank(entries[index], scanner), sectionIndex, index) }
            case .template(let template):
                for index in template.items.indices { add(rank(template.items[index], scanner, number: number), sectionIndex, index) }
            }
        }
        return SnippetSearchHits(query: query, titles: heads + middles, bodies: bodies)
    }

    private static func rank(_ entry: SnippetEntry, _ scanner: SnippetTextScanner) -> Rank? {
        var isMiddle = false
        for trigger in entry.triggers {
            guard let match = scanner.compactMatch(in: trigger) else { continue }
            if match.isHead { return .head }
            isMiddle = true
        }
        if let match = scanner.compactMatch(in: entry.title) {
            if match.isHead { return .head }
            isMiddle = true
        }
        if isMiddle { return .middle }
        return scanner.firstWordStart(in: entry.body) == nil ? nil : .body
    }

    /// 번호형 — 번호와 **직접 적은** 제목만 본다. 번호 틀의 글자(「찬송가{n}장」)는 모든 항목에 걸리므로 보지 않는다
    private static func rank(_ item: PackTemplateItem, _ scanner: SnippetTextScanner, number: Int?) -> Rank? {
        if item.n == number { return .head }
        if let match = scanner.compactMatch(in: item.title) { return match.isHead ? .head : .middle }
        return scanner.firstWordStart(in: item.body) == nil ? nil : .body
    }
}
