import Foundation
import KeyboardCore
import TadakDomain
import Testing
@testable import PackImport

/// 풀어 쓴 한글(NFD)을 가져올 때 완성형으로 묶는다(1.6.1) — 채움글 찾기가 바이트로 견주어 풀어 쓴 본문을 못 찾았다
/// (`docs/v1.6.0/release/verify-joined-space-search.md`). 모든 가져오기 길이 지나는 `PackTextSanitizer` 한 곳에서 묶는다.
@Suite("풀어 쓴 한글 묶기")
struct HangulJamoComposeTests {

    private func nfd(_ text: String) -> String { text.decomposedStringWithCanonicalMapping }
    private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    // MARK: 묶는 규칙

    @Test("★ 풀어 쓴 한글은 완성형이 된다")
    func composesDecomposedHangul() {
        let text = nfd("주의 이름으로 모였네")
        #expect(bytes(text) != bytes("주의 이름으로 모였네"))          // 정말 풀어 쓴 글이다
        #expect(bytes(HangulJamoComposer.compose(text)) == bytes("주의 이름으로 모였네"))
    }

    @Test("★ 자모가 없는 글은 한 바이트도 바뀌지 않는다 — 호환 한자·결합 문자·이모지 포함", arguments: [
        "주의 이름으로 모였네",
        "\u{F900}\u{F91D} 豈",                // CJK 호환 한자 — 전체 NFC면 다른 한자가 된다
        "e\u{0301} a\u{0323}\u{0302}",       // 결합 문자 — 전체 NFC면 묶이거나 순서가 바뀐다
        "👨‍👩‍👧 가족 🇰🇷",
        "",
    ])
    func untouchedWithoutJamo(text: String) {
        #expect(bytes(HangulJamoComposer.compose(text)) == bytes(text))
    }

    @Test("★ 자모와 섞여 있어도 한글이 아닌 글자는 그대로다")
    func onlyJamoRunsChange() {
        let text = "\u{F900} " + nfd("사랑") + " e\u{0301}"
        #expect(bytes(HangulJamoComposer.compose(text)) == bytes("\u{F900} 사랑 e\u{0301}"))
    }

    @Test("받침 없는 완성형 뒤의 받침 자모도 묶는다 — '가' + 'ᆨ' = '각'")
    func syllablePlusFinal() {
        #expect(bytes(HangulJamoComposer.compose("가\u{11A8}")) == bytes("각"))
        #expect(bytes(HangulJamoComposer.compose("각\u{11A8}")) == bytes("각\u{11A8}"))   // 받침 있는 글자에는 붙지 않는다
    }

    @Test("묶이지 않는 자모는 그대로다 — 천지인 아래아·옛한글", arguments: [
        "\u{1100}\u{119E}",          // ᄀ + 아래아
        "\u{1100}\u{11A2}",          // ᄀ + 쌍아래아
        "\u{1112}\u{119E}\u{11AB}",  // 옛한글 ᄒᆞᆫ
        "\u{3131}\u{318D}",          // 호환 자모 ㄱㆍ — 첫가끝 자모가 아니라 손대지 않는다
    ])
    func uncomposableJamoStay(text: String) {
        #expect(bytes(HangulJamoComposer.compose(text)) == bytes(text))
    }

    // MARK: 가져오기 길

    @Test("★ CSV — 단축어, 제목, 본문, 팩 이름이 모두 묶이고 '정리' 수는 늘지 않는다")
    func csvComposes() throws {
        let csv = nfd("#이름,찬양 모음\r\n단축어,제목,본문\r\n주이름,주의 이름,주의 이름으로 모였네")
        let draft = try ImportHelper.draft(csv)
        let entry = try #require(draft.entries.first)
        #expect(bytes(entry.triggers[0]) == bytes("주이름"))
        #expect(bytes(entry.title) == bytes("주의 이름"))
        #expect(bytes(entry.body) == bytes("주의 이름으로 모였네"))
        #expect(bytes(draft.meta.name ?? "") == bytes("찬양 모음"))
        #expect(draft.sanitizedCharacterCount == 0)
        #expect(draft.skipped.isEmpty)
    }

    @Test("★ 완성형 CSV는 가져오기 전후 바이트가 같다")
    func nfcCSVIdentical() throws {
        let csv = "#이름,찬양 모음\r\n단축어,제목,본문\r\n주이름,주의 이름,주의 이름으로 모였네 \u{F900}"
        let plain = try ImportHelper.draft(csv)
        let entry = try #require(plain.entries.first)
        #expect(bytes(entry.body) == bytes("주의 이름으로 모였네 \u{F900}"))
        #expect(bytes(entry.title) == bytes("주의 이름"))
        #expect(bytes(plain.meta.name ?? "") == bytes("찬양 모음"))
    }

    @Test("xlsx도 같은 길을 지난다")
    func workbookComposes() throws {
        let data = WorkbookBuilder.workbook(grid: [["단축어", "본문"], [nfd("주이름"), nfd("주의 이름으로 모였네")]])
        let entry = try #require(try WorkbookHelper.draft(data).entries.first)
        #expect(bytes(entry.body) == bytes("주의 이름으로 모였네"))
        #expect(bytes(entry.triggers[0]) == bytes("주이름"))
    }

    @Test("번호형 본문도 묶인다")
    func numberedComposes() throws {
        let draft = try ImportHelper.draft(nfd("#틀,노래{n}장\r\n번호,제목,본문\r\n1,첫 노래,주의 이름으로"))
        let item = try #require(draft.items.first)
        #expect(bytes(item.body) == bytes("주의 이름으로"))
        #expect(bytes(item.title) == bytes("첫 노래"))
    }

    @Test("상한은 묶은 글로 센다 — 풀어 쓰면 바이트가 세 배라도 묶어서 안이면 받는다")
    func limitsCountComposedText() throws {
        let body = String(repeating: "각", count: 2_000)      // 완성형 6,000바이트, 풀어 쓰면 18,000바이트(> 12,000)
        #expect(!PackLimits.body.admits(nfd(body)))
        let draft = try ImportHelper.draft("단축어,본문\r\n각각," + nfd(body))
        #expect(draft.entries.first.map { bytes($0.body) } == bytes(body))
        #expect(draft.skipped.isEmpty)
    }

    @Test("앱에서 친 팩 이름도 묶인다")
    func formNameComposes() {
        #expect(bytes(PackTextSanitizer.sanitize(nfd("찬양 모음")).text) == bytes("찬양 모음"))
        #expect(PackTextSanitizer.sanitize(nfd("찬양 모음")).removed == 0)
    }

    // MARK: ★ 채움글 찾기

    @Test("★ 풀어 쓴 본문을 가져오면 채움글 찾기가 찾는다 — 똑같은 말, 붙인 말, 모두 무시", arguments: [
        ("이름으로", SnippetBodyRule.exact),
        ("이름 으로", .joined),
        ("이름으로모였", .anywhere),
    ])
    func searchFindsImportedBody(tail: String, rule: SnippetBodyRule) throws {
        let draft = try ImportHelper.draft(nfd("단축어,제목,본문\r\n찬양,찬양,주의 이름으로 모였네"))
        let pack = ExternalPack(name: "찬양", license: "", mode: .phrases, entries: draft.entries)
        let catalog = SnippetSourceComposer.compose(order: [.pack("p")], userEntries: [], packs: ["p": pack],
                                                    builtInGroups: []).searchCatalog
        let found = SnippetSearcher.search(tail: tail, isTruncated: false, in: catalog)
        #expect(found?.hits.bodies.count == 1)
        #expect(found?.hits.bodyRule == rule)
    }
}
