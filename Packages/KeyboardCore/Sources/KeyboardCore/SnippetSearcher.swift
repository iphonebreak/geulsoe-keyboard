import TadakDomain

/// 한 찾을 말에 걸린 항목들 — 번호만 든다
public struct SnippetSearchHits: Equatable, Sendable {
    public let query: SnippetSearchQuery
    /// 단축어·제목·번호에 걸린 것 — 첫머리가 맞은 것이 앞
    public let titles: [SnippetSearchItemID]
    /// 내용에만 걸린 것
    public let bodies: [SnippetSearchItemID]
    /// 내용(`bodies`)을 어느 띄어쓰기 규칙으로 찾았나 — 형광펜·둘째 줄이 같은 규칙으로 칠한다(2026-12-23).
    /// 제목만 걸린 항목이 섞여 있어 차례로 추측하면 엉뚱한 자리를 칠하므로 값으로 든다
    public let bodyRule: SnippetBodyRule

    public var count: Int { titles.count + bodies.count }

    init(query: SnippetSearchQuery, titles: [SnippetSearchItemID], bodies: [SnippetSearchItemID], bodyRule: SnippetBodyRule = .exact) {
        self.query = query
        self.titles = titles
        self.bodies = bodies
        self.bodyRule = bodyRule
    }
}

public struct SnippetSearchResult: Equatable, Sendable {
    /// 하나라도 걸리는 **가장 긴 말**의 결과
    public let hits: SnippetSearchHits
    /// 마지막 낱말 하나의 결과 — 찾은 말이 **두 낱말 이상일 때만**(한 낱말이면 `hits`가 곧 그것이다).
    /// 낱말 칩의 마지막 낱말 칩이 이 값을 쓴다(2026-12-22 — 옛 다시 찾기 칩 `narrower`. 개수가 같아도 둔다: 지우는 글이 다르다).
    /// 값은 그 낱말 하나를 이 찾기에 넣은 것과 같다(`SnippetSearcher.wordHits` — 똑같은 말, 0이고 4글자 이상이면 모두 무시)
    public let lastWord: SnippetSearchHits?
}

/// 채움글 찾기(PDR `snippet-search-tool.md` 3절, 띄어쓰기 규칙은 `joined-space-search.md` 4절) — 도구를 **누를 때 한 번** 찾는다.
/// 도구 아이콘의 개수(2026-12-21, `SnippetSearchToolBadge`)도 이 함수를 그대로 부른다 — 누를 때 다시 찾아도 같은 값이다.
/// 범위는 가져온 팩과 내 채움글뿐이다(기본 제공 묶음은 건너뛴다, `SnippetSearchCatalog.Section.isWordSearchable`).
///
/// ## 한 창의 결과 = 단축어·제목 ∪ 내용 (2026-12-23)
///
/// - **단축어·제목**은 지금 그대로 띄어쓰기를 빼고 어디든(`SnippetEntry.normalizedTrigger`와 같은 규칙) — 이름이라 띄어쓰기가 뜻이 없다.
/// - **내용**은 문장이라 '내 가'와 '내가'가 다르다 — 구절 찾기와 같은 이유로 **모든 항목에서 똑같은 말(낱말 첫머리)을 먼저** 보고,
///   한 항목도 없을 때만 **붙인 말**(사용자가 띄운 자리만 본문 띄어쓰기를 넘음, 문턱 `SpacedQueryRule.allowsJoining`)을 본다.
///   제목 하나가 걸렸다고 내용 붙인 말을 막지 않는다('이름 으로' — 제목 1곡 + 내용 '이름으로' 8곡).
/// - 창은 다섯 낱말부터 하나까지 긴 것부터. **다섯~하나가 모두 0이면** 마지막에 내용 **모두 무시**(공백 뺀 4글자부터, 긴 창부터).
/// - 셋 다 낱말 첫머리에서 시작해야 맞고, 줄바꿈은 띄운 자리로 치지 않는다(`SnippetBodyRule`).
///
/// ## 지름길 두 갈래
///
/// 긴 말은 마지막 낱말로 끝나므로 긴 말이 걸리는 항목에는 마지막 낱말도 들어 있다 — 나머지 항목은 볼 필요가 없다.
/// - **똑같은 말 단계**: 마지막 낱말이 (제목에 어디든, 또는 내용에 낱말 첫머리로) 걸린 항목만 본다(지금 그대로).
/// - **붙인 말·모두 무시 단계**: 내용이 '이름으로'면 '으로'는 낱말 첫머리가 아니라 위 항목에서 빠진다. 그래서 **마지막 낱말이
///   내용에 띄어쓰기를 빼고 어디든 들어 있는 항목**만 본다(처음 쓸 때 한 번 모은다, `containsCompact`).
///   붙인 말·모두 무시로 긴 말이 맞으면 그 끝에 마지막 낱말이 띄어쓰기만 끼어 들어 있다. 그런 항목이 없으면 더 훑지 않는다.
///   지름길 없이 모두 훑으면 한 바퀴가 최대 아홉 번 더 돈다 — 3MB 한도 팩에서 실기 기준(50ms)에 닿을 수 있어 둔다.
public enum SnippetSearcher {

    /// - Returns: 낱말이 없거나 아무것도 걸리지 않으면 nil
    public static func search(tail: String, isTruncated: Bool, in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        search(SnippetSearchQuery.windows(inTail: tail, isTruncated: isTruncated), in: catalog)
    }

    static func search(_ windows: [SnippetSearchQuery], in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        guard let lastWord = windows.last else { return nil }
        let lastHits = hits(for: lastWord, in: catalog)
        let exactCandidates = endsWithWholeWord(windows) ? Set(lastHits.titles + lastHits.bodies) : nil
        var spaced = SpacedCandidates(lastWord: lastWord, catalog: catalog)
        func lastWordResult() -> SnippetSearchHits {
            lastHits.count > 0 ? lastHits : anywhereHits(for: lastWord, in: catalog, among: spaced.items)
        }

        // 창마다 단축어·제목 ∪ 내용(똑같은 말 → 없으면 붙인 말), 긴 창부터
        for query in windows.dropLast() {
            var found = hits(for: query, in: catalog, among: exactCandidates)
            if found.bodies.isEmpty, SpacedQueryRule.allowsJoining(query.text) {
                let joined = bodies(for: query, rule: .joined, in: catalog, among: spaced.items, excluding: Set(found.titles))
                if !joined.isEmpty {
                    found = SnippetSearchHits(query: query, titles: found.titles, bodies: joined, bodyRule: .joined)
                }
            }
            guard found.count > 0 else { continue }
            return SnippetSearchResult(hits: found, lastWord: lastWordResult())
        }
        if lastHits.count > 0 { return SnippetSearchResult(hits: lastHits, lastWord: nil) }

        // 다섯~하나가 모두 0 — 내용 모두 무시, 긴 창부터
        for query in windows where SpacedQueryRule.allowsAnywhere(query.text) {
            let anywhere = bodies(for: query, rule: .anywhere, in: catalog, among: spaced.items, excluding: [])
            guard !anywhere.isEmpty else { continue }
            let found = SnippetSearchHits(query: query, titles: [], bodies: anywhere, bodyRule: .anywhere)
            return SnippetSearchResult(hits: found, lastWord: query == lastWord ? nil : lastWordResult())
        }
        return nil
    }

    /// 낱말 하나를 이 찾기에 넣은 값 — 똑같은 말(`hits(for:)`), 0이고 공백 뺀 4글자 이상이면 내용 모두 무시.
    /// 낱말 칩의 수가 이것이다(구절 칩이 `cascade.search(tail: 낱말)`을 부르는 것과 맞춘다 — 한 낱말에는 붙인 말이 없다)
    static func wordHits(for query: SnippetSearchQuery, in catalog: SnippetSearchCatalog) -> SnippetSearchHits {
        let exact = hits(for: query, in: catalog)
        guard exact.count == 0, SpacedQueryRule.allowsAnywhere(query.text) else { return exact }
        var spaced = SpacedCandidates(lastWord: query, catalog: catalog)
        return anywhereHits(for: query, in: catalog, among: spaced.items)
    }

    /// 내용 모두 무시만 — 4글자 미만이면 빈 결과. `items`는 그 낱말이 띄어쓰기를 빼고 든 항목(`SpacedCandidates`)
    private static func anywhereHits(
        for query: SnippetSearchQuery, in catalog: SnippetSearchCatalog, among items: @autoclosure () -> [SnippetSearchItemID]
    ) -> SnippetSearchHits {
        guard SpacedQueryRule.allowsAnywhere(query.text) else { return SnippetSearchHits(query: query, titles: [], bodies: []) }
        let anywhere = bodies(for: query, rule: .anywhere, in: catalog, among: items(), excluding: [])
        return SnippetSearchHits(query: query, titles: [], bodies: anywhere, bodyRule: .anywhere)
    }

    /// 긴 말 안에서도 마지막 낱말이 낱말 첫머리인가. 옛 결합형 낱자에 바로 붙은 말(`가ᆢ나`)은 아니어서 항목을 줄이지 않고 모두 본다
    private static func endsWithWholeWord(_ windows: [SnippetSearchQuery]) -> Bool {
        guard let longest = windows.first, let lastWord = windows.last else { return true }
        return SnippetTextScanner(query: lastWord.text).wordStarts(in: longest.text).last?.upperBound == longest.text.utf8.count
    }

    /// 붙인 말·모두 무시 단계가 볼 항목 — 마지막 낱말이 내용에 띄어쓰기를 빼고 **어디든** 든 것. 처음 쓸 때 한 번 모은다
    private struct SpacedCandidates {
        let lastWord: SnippetSearchQuery
        let catalog: SnippetSearchCatalog
        private var cached: [SnippetSearchItemID]?

        init(lastWord: SnippetSearchQuery, catalog: SnippetSearchCatalog) {
            self.lastWord = lastWord
            self.catalog = catalog
        }

        /// 묶음·항목 차례 그대로
        var items: [SnippetSearchItemID] {
            mutating get {
                if let cached { return cached }
                let scanner = SnippetTextScanner(query: lastWord.text)
                var found: [SnippetSearchItemID] = []
                forEachBody(in: catalog) { id, body in
                    if scanner.containsCompact(in: body) { found.append(id) }
                }
                cached = found
                return found
            }
        }
    }

    /// 내용만 `rule`로 — `items` 차례 그대로, `excluding`(이미 제목으로 걸린 것)은 뺀다
    private static func bodies(
        for query: SnippetSearchQuery, rule: SnippetBodyRule, in catalog: SnippetSearchCatalog,
        among items: [SnippetSearchItemID], excluding: Set<SnippetSearchItemID>
    ) -> [SnippetSearchItemID] {
        guard !items.isEmpty else { return [] }
        let scanner = SnippetTextScanner(query: query.text)
        return items.filter { id in
            guard !excluding.contains(id), let body = catalog.body(id) else { return false }
            return scanner.firstWordStart(in: body, rule: rule) != nil
        }
    }

    /// 낱말로 찾는 묶음의 항목 본문을 차례대로
    private static func forEachBody(in catalog: SnippetSearchCatalog, _ body: (SnippetSearchItemID, String) -> Void) {
        for (sectionIndex, section) in catalog.sections.enumerated() where section.isWordSearchable {
            switch section.items {
            case .entries(let entries):
                for index in entries.indices { body(SnippetSearchItemID(section: sectionIndex, item: index), entries[index].body) }
            case .template(let template):
                for index in template.items.indices {
                    body(SnippetSearchItemID(section: sectionIndex, item: index), template.items[index].body)
                }
            }
        }
    }

    private enum Rank { case head, middle, body }

    /// 단축어·제목(어디든) ∪ 내용 똑같은 말(낱말 첫머리) — 한 창의 똑같은 말 단계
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
