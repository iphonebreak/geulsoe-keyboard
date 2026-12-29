import Foundation
import TadakDomain
import Testing
@testable import KeyboardCore

/// 2026-12-29 사장님 결정 — 기본 제공 문구(국가 상징문, 인사와 상용구)도 **단축어와 제목으로** 찾는다. 내용은 보지 않는다
/// (PDR `snippet-search-tool.md` '2026-12-29 개정'). 실제 내장 JSON 두 개를 읽는다
@Suite("채움글 찾기 — 기본 제공 문구는 단축어와 제목으로")
struct SnippetBuiltInSearchTests {

    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("TadakData/Sources/TadakData/Resources")

    /// JSON 원본 그대로(중복 포함) — 국가 상징문, 인사와 상용구
    static func rawEntries() throws -> [(packID: String, entries: [SnippetEntry])] {
        func load(_ name: String) throws -> [SnippetEntry] {
            try JSONDecoder().decode([SnippetEntry].self, from: Data(contentsOf: resources.appendingPathComponent("\(name).json")))
        }
        return [(SnippetPack.anthem, try load("Snippets")), (SnippetPack.greetings, try load("Greetings"))]
    }

    /// 가져온 팩(노래)이 앞에 있고 실제 기본 제공 둘이 뒤에 있는 재료
    static func bundledWithPack() throws -> SnippetSearchCatalog {
        SnippetSourceComposer.compose(order: [.pack("song")], userEntries: [], packs: ["song": SnippetSearcherTests.songs],
                                      builtInGroups: try rawEntries().map { .init(packID: $0.packID, entries: $0.entries) }).searchCatalog
    }

    private static func find(_ tail: String, in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        SnippetSearcher.search(tail: tail, isTruncated: false, in: catalog)
    }

    private static func ids(_ result: SnippetSearchResult?) -> [SnippetSearchItemID] {
        guard let result else { return [] }
        return result.hits.titles + result.hits.bodies
    }

    private static func builtInIDs(_ result: SnippetSearchResult?, in catalog: SnippetSearchCatalog) -> [SnippetSearchItemID] {
        ids(result).filter { if case .builtIn = catalog.sections[$0.section].origin { true } else { false } }
    }

    private static func tap(_ catalog: SnippetSearchCatalog, _ tail: String) -> SnippetSearchPanel? {
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: tail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { return nil }
        return panel
    }

    private static func badge(_ catalog: SnippetSearchCatalog, _ tail: String) -> Int? {
        SnippetSearchToolBadge.count(for: SnippetSearchTail(text: tail, isTruncated: false), in: catalog)
    }

    // MARK: 모든 단축어

    @Test("★ 기본 제공 두 팩의 모든 단축어(317개, 띄어쓰기를 뺀 것과 넣은 것 모두)를 치면 그 글이 목록에 있다 — 기본 제공만, 팩과 함께")
    func everyBundledTriggerFindsItsEntry() throws {
        let raw = try Self.rawEntries()
        #expect(raw.map(\.entries.count) == [270, 47])
        for catalog in [try SnippetSearcherTests.bundledCatalog(), try Self.bundledWithPack()] {
            var checked = 0
            for (_, entries) in raw {
                for entry in entries {
                    for trigger in entry.triggers {
                        for tail in Set([trigger, SnippetEntry.normalizedTrigger(trigger)]) {
                            let result = Self.find(tail, in: catalog)
                            let items = Self.ids(result).compactMap(catalog.item)
                            #expect(items.contains { $0.body == entry.body && $0.ownTitle == entry.title }, "\(tail)")
                            #expect(Self.badge(catalog, tail) == result?.hits.count, "\(tail)")
                            checked += 1
                        }
                    }
                }
            }
            #expect(checked >= 317)
        }
    }

    @Test("'국기맹세' — 합쳐진 옛 중복의 단축어로도 '국기에 대한 맹세'를 찾는다")
    func mergedTriggerIsSearchable() throws {
        let catalog = try SnippetSearcherTests.bundledCatalog()
        let items = Self.ids(Self.find("국기맹세", in: catalog)).compactMap(catalog.item)
        #expect(items.map(\.title) == ["국기에 대한 맹세"])
    }

    // MARK: 합친 단축어

    @Test("옛 중복을 합칠 때 단축어를 모은다 — 항목 수, 보이는 제목, 훑어보기 차례는 그대로, 띄어쓰기만 다른 단축어는 하나만")
    func deduplicationMergesTriggers() throws {
        let catalog = try SnippetSearcherTests.bundledCatalog()
        #expect(catalog.sections.map(\.count) == [137, 25])
        for (sectionIndex, (_, entries)) in try Self.rawEntries().enumerated() {
            // 정답 — 제목과 본문이 같은 첫 항목 자리에, 그 뒤 중복의 단축어(정규화가 같은 것은 뺌)를 차례대로 모은다
            var expected: [SnippetEntry] = []
            for entry in entries {
                guard let kept = expected.firstIndex(where: { $0.title == entry.title && $0.body == entry.body }) else {
                    expected.append(entry)
                    continue
                }
                let seen = expected[kept].triggers.map(SnippetEntry.normalizedTrigger)
                let added = entry.triggers.filter { !seen.contains(SnippetEntry.normalizedTrigger($0)) }
                expected[kept] = SnippetEntry(triggers: expected[kept].triggers + added, title: entry.title, body: entry.body)
            }
            let items = (0..<catalog.sections[sectionIndex].count).compactMap { catalog.item(SnippetSearchItemID(section: sectionIndex, item: $0)) }
            #expect(items.map(\.ownTitle) == expected.map(\.title))
            #expect(items.map(\.body) == expected.map(\.body))
            #expect(items.map(\.triggers) == expected.map(\.triggers))
            #expect(items.map(\.title) == expected.map { [$0.title, $0.primaryTrigger].first { !$0.isEmpty } ?? "" }, "보이는 제목 그대로")
        }
        let flag = try #require((0..<137).compactMap { catalog.item(SnippetSearchItemID(section: 0, item: $0)) }.first { $0.title == "국기에 대한 맹세" })
        #expect(flag.triggers == ["국기에 대한 맹세", "국기맹세"])
        let newYear = try #require((0..<25).compactMap { catalog.item(SnippetSearchItemID(section: 1, item: $0)) }.first { $0.title == "새해 인사" })
        #expect(newYear.triggers == ["새해인사"], "'새해 인사'는 띄어쓰기를 빼면 같아 하나만")
        let article = try #require((0..<137).compactMap { catalog.item(SnippetSearchItemID(section: 0, item: $0)) }.first { $0.title == "헌법 제1조" })
        #expect(article.triggers == ["헌법 1조", "헌법 제1조"])
    }

    @Test("내 채움글과 가져온 팩은 합치지 않는다 — 단축어도 그대로")
    func userEntriesNotMerged() {
        let a = SnippetSearcherTests.entry(["가"], "같은", "본문"), b = SnippetSearcherTests.entry(["나"], "같은", "본문")
        let catalog = SnippetSearcherTests.catalog(order: [.userSnippets], user: [a, b], packs: [:])
        #expect(catalog.itemCount == 2)
        #expect(catalog.item(SnippetSearchItemID(section: 0, item: 0))?.triggers == ["가"])
    }

    // MARK: 내용은 보지 않는다

    /// (꼬리, 그 꼬리가 내용에서 걸리는 단계) — 같은 본문을 내 채움글로 넣으면 그 단계로 걸린다(대조)
    static let bodyOnlyTails: [(tail: String, rule: SnippetBodyRule)] = [
        ("사랑", .exact), ("민주공화국", .exact), ("민주 공화국", .joined), ("주권은국민에게", .anywhere),
    ]

    @Test("★ 기본 제공 문구의 내용에만 있는 말로는 기본 제공 문구가 하나도 안 걸린다 — 똑같은 말, 붙인 말, 모두 무시 셋 다")
    func bodyOnlyWordsMissBuiltIns() throws {
        let raw = try Self.rawEntries()
        // 대조 — 같은 본문을 내 채움글로 넣으면 그 단계로 걸린다(그 단계까지 실제로 간다)
        let control = SnippetSearcherTests.catalog(
            order: [.userSnippets], user: raw.flatMap(\.entries).map { SnippetSearcherTests.entry([], "제목", $0.body) }, packs: [:])
        for (tail, rule) in Self.bodyOnlyTails {
            let result = try #require(Self.find(tail, in: control), "\(tail)")
            #expect(result.hits.bodyRule == rule && !result.hits.bodies.isEmpty, "\(tail)")
        }
        let bundled = try SnippetSearcherTests.bundledCatalog()
        let withPack = try Self.bundledWithPack()
        for (tail, _) in Self.bodyOnlyTails {
            #expect(Self.find(tail, in: bundled) == nil, "\(tail)")
            #expect(Self.builtInIDs(Self.find(tail, in: withPack), in: withPack).isEmpty, "\(tail)")
            #expect(Self.badge(bundled, tail) == nil, "\(tail)")
        }
        #expect(Self.tap(bundled, "사랑")?.content == .browse, "기본 제공만 — 안 걸리면 훑어보기")
        #expect(Self.tap(withPack, "민주공화국")?.content == .notFound(query: "민주공화국"), "가져온 팩이 있으면 안내")
        // 가져온 팩의 '사랑'(노래 셋)만 — 기본 제공 내용의 '사랑'은 섞이지 않는다
        #expect(Self.find("사랑", in: withPack)?.hits.count == 3)
    }

    // MARK: 숫자

    @Test("★ 숫자만 친 낱말은 기본 제공 문구에서 그 숫자가 통째로 같은 번호일 때만 — 1은 '애국가 1절', '헌법 제1조'이고 '헌법 제10조'는 아니다")
    func wholeNumbersOnBuiltIns() throws {
        let catalog = try SnippetSearcherTests.bundledCatalog()
        func titles(_ tail: String) -> [String] { Self.ids(Self.find(tail, in: catalog)).compactMap { catalog.item($0)?.title } }
        #expect(titles("1") == ["애국가 1절", "헌법 제1조"])
        #expect(titles("10") == ["헌법 제10조"])
        #expect(titles("130") == ["헌법 제130조"])
        #expect(titles("131").isEmpty)
        #expect(Self.find("131", in: catalog) == nil)
        #expect(titles("4") == ["애국가 4절", "헌법 제4조"])
        #expect(!titles("2").contains("헌법 제12조") && !titles("2").contains("헌법 제21조"))
        // 글자가 섞이면 지금 규칙 그대로 — 앞부분만 맞아도 된다(1, 10~19, 100~130)
        #expect(titles("헌법 1").count == 42)
        #expect(titles("헌법1").count == 42)
        #expect(titles("1조").contains("헌법 제11조"), "숫자만이 아니면 지금 규칙 그대로 어디든 — '1조'는 '제11조'에도 든다")
        for tail in ["1", "10", "130", "131", "헌법 1"] {
            #expect(Self.badge(catalog, tail) == Self.find(tail, in: catalog)?.hits.count, "\(tail)")
        }
    }

    @Test("가져온 팩과 내 채움글의 숫자 규칙은 그대로 — 1로 '헌법 10조'도 걸린다, 번호형은 번호가 똑같을 때만")
    func numbersUnchangedForUserAndPacks() {
        let catalog = SnippetSearcherTests.catalog(user: [SnippetSearcherTests.entry(["헌법 10조"], "내 헌법", "본문")])
        #expect(Self.find("1", in: catalog)?.hits.titles == [SnippetSearchItemID(section: 0, item: 0)])
        #expect(Self.find("40", in: catalog)?.hits.titles == [SnippetSearchItemID(section: 1, item: 0)])
        #expect(Self.find("4", in: SnippetSearcherTests.catalog()) == nil)
    }

    // MARK: 누름과 개수

    @Test("★ '새해인사' — 기본 제공만 켜 둬도, 가져온 팩이 있어도 목록. 모르는 말은 기본 제공만이면 훑어보기, 팩이 있으면 안내")
    func gateWithBuiltIns() throws {
        let bundled = try SnippetSearcherTests.bundledCatalog()
        let withPack = try Self.bundledWithPack()
        for catalog in [bundled, withPack] {
            let panel = try #require(Self.tap(catalog, "새해인사"))
            guard case .results(let result) = panel.content else { throw Unexpected() }
            #expect(Self.ids(result).compactMap { catalog.item($0)?.title } == ["새해 인사"])
            #expect(Self.badge(catalog, "새해인사") == panel.rows.count)
        }
        #expect(Self.tap(bundled, "컴퓨터")?.content == .browse)
        #expect(Self.badge(bundled, "컴퓨터") == nil)
        #expect(Self.tap(withPack, "컴퓨터")?.content == .notFound(query: "컴퓨터"))
        #expect(Self.badge(withPack, "컴퓨터") == nil)
    }

    @Test("★ 개수 = 누르면 열리는 목록의 전체 수 — 기본 제공만, 팩과 함께, 단축어와 낱말 여럿", arguments: [
        "새해인사", "새해 인사", "인사", "축하", "헌법", "헌법 1", "1", "10", "131", "애국가", "국기맹세", "사랑", "민주공화국", "노래", "405", "컴퓨터",
        "생일 축하 해요", "나의 감사 인사", "헌법 제1조",
    ])
    func badgeEqualsPanel(tail: String) throws {
        for catalog in [try SnippetSearcherTests.bundledCatalog(), try Self.bundledWithPack()] {
            let badge = Self.badge(catalog, tail)
            let panel = try #require(Self.tap(catalog, tail))
            guard case .results(let result) = panel.content else {
                #expect(badge == nil, "\(tail)")
                continue
            }
            let all = try #require(panel.filters.first { $0.scope == .all })
            #expect(badge == all.count && badge == result.hits.count && badge == panel.rows.count, "\(tail)")
        }
    }

    // MARK: 낱말 칩

    @Test("낱말 칩 '새해 인사' — 수는 새 범위(단축어와 제목)로 센다")
    func wordChipsUseNewScope() throws {
        let catalog = try SnippetSearcherTests.bundledCatalog()
        let first = try #require(Self.find("새해 인사", in: catalog))
        let choices = SnippetSearchWordChoices.make(tail: "새해 인사", isTruncated: false, first: first, catalog: catalog)
        // '새해'는 인사 본문 여덟 곳에도 있지만 제목이 '새해 인사'인 하나만, '인사'는 제목에 든 열셋
        #expect(SnippetWordFixture.summary(choices) == ["새해 인사|first|1", "새해|earlierWord|1", "인사|lastWord|13"])
    }

    private struct Unexpected: Error {}
}
