import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

/// 채움글 찾기 한 번의 비용 — 지금(예전 차례)과 새 차례(붙인 말·모두 무시, 2026-12-23) — **평소에는 돌지 않는다.**
///
/// ```sh
/// TADAK_BENCH=1 swift test --package-path Packages/KeyboardCore -c release --filter SnippetSearchBenchmark
/// ```
///
/// filter는 **타입 이름**이어야 한다(`DateSnippetBenchmark` 주석과 같은 함정). `-c release`가 필수다.
///
/// 재료는 저장소 안의 기본 제공 글(국가 상징문·헌법·인사, 약 120KB)을 **내 채움글로** 실은 것 — 한 벌과, 스물다섯 벌(약 3MB,
/// 팩 한도 크기)이다. 저장소 밖 자료를 읽지 않는다. ★ 호스트(macOS) 숫자다 — 자릿수를 보는 용도이지 실기 수용 기준이 아니다.
@Suite(
    "채움글 찾기 — 성능",
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["TADAK_BENCH"] != nil)
)
struct SnippetSearchBenchmark {

    private static let tails = [
        "이름 으로", "국민 의", "대한민국 헌법", "가갸 거겨 고교 구규 그기", "오늘 저녁 뭐 먹을까 사랑", "자유민주적기본질서", "법률 로",
    ]

    private func milliseconds(_ body: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// 예전 차례(2026-12-22까지) — 창마다 단축어·제목 ∪ 내용 똑같은 말, 마지막 낱말에 걸린 항목에서만
    private static func oldSearch(_ windows: [SnippetSearchQuery], in catalog: SnippetSearchCatalog) -> Int {
        guard let lastWord = windows.last else { return 0 }
        let lastHits = SnippetSearcher.hits(for: lastWord, in: catalog)
        let candidates = Set(lastHits.titles + lastHits.bodies)
        for query in windows.dropLast() {
            let hits = SnippetSearcher.hits(for: query, in: catalog, among: candidates)
            if hits.count > 0 { return hits.count }
        }
        return lastHits.count
    }

    @Test("★ 지금과 새 차례 — 꼬리마다 20회 최댓값")
    func oldVersusNew() throws {
        let entries = try SnippetCandidatesBenchmark.bundledEntries().map {
            SnippetEntry(triggers: [], title: $0.title, body: $0.body)
        }
        for (name, copies) in [("한 벌", 1), ("스물다섯 벌", 25)] {
            let catalog = SnippetSearcherTests.catalog(
                order: [.userSnippets], user: Array(repeating: entries, count: copies).flatMap { $0 }, packs: [:])
            var report = "\n[\(name) \(entries.count * copies)개]  지금 / 새 차례 / 지름길 없이 (ms, 최댓값) 수\n"
            for tail in Self.tails {
                let windows = SnippetSearchQuery.windows(inTail: tail, isTruncated: false)
                let old = (0..<20).map { _ in milliseconds { _ = Self.oldSearch(windows, in: catalog) } }.max() ?? 0
                let new = (0..<20).map { _ in milliseconds { _ = SnippetSearcher.search(windows, in: catalog) } }.max() ?? 0
                let full = (0..<5).map { _ in milliseconds { _ = SnippetSearcherTests.longestFirst(windows, in: catalog) } }.max() ?? 0
                let counts = "\(Self.oldSearch(windows, in: catalog)) → \(SnippetSearcher.search(windows, in: catalog)?.hits.count ?? 0)"
                report += String(format: "  %@ %6.2f / %6.2f / %6.2f  %@\n", tail, old, new, full, counts)
            }
            print(report)
        }
    }
}
