import Foundation
import Testing
import TadakDomain
@testable import TadakData

/// 성경 검색 실측 — **평소에는 돌지 않는다.**
///
/// ```sh
/// TADAK_BENCH=1 swift test --package-path Packages/TadakData -c release --filter BibleSearchBenchmark
/// ```
///
/// **★ filter 는 타입 이름이어야 한다** — `--filter 성능`(스위트 표시 이름)으로는
/// **0건이 실행되고 "통과"처럼 보인다**(반론자2 실측 2026-09-19). 릴리스 절차에 넣으면
/// 성능을 안 재고 잰 것으로 착각한다.
///
/// `-c release` 가 **필수다.** 디버그 빌드는 바운즈 체크 때문에 스캔이 수십 배 느려서
/// 그 숫자로는 아무 것도 판단할 수 없다. 근거 표는
/// `docs/v1.1.0/design-reviews/v1.1.0-round2-findings.md` A-1(macOS 호스트 / swiftc -O).
///
/// ## 최악은 11회다 (2026-12-23 — 붙인 말·가지치기 둘)
///
/// 이 파일은 한때 **8회·20회 계약을 코드로 박아 둔 곳**이었다. 계약 이력:
/// 8회(조사 결합 검사) → **5회**(말끝 떼기 제거) → **10회**(띄어쓰기 무시 추가, 정확 5 + 느슨 5)
/// → **11회**(붙인 말 추가 — 차례만 바꾸면 14회, 가지치기 둘로 줄였다.
/// 설계 `docs/v1.6.0/design-reviews/joined-space-search.md` 3-2절, 셈은 `BibleSearchCascade` 머리 주석).
/// 11회는 마지막 낱말이 한 글자이고 끝 두 낱말이 모두 한 글자일 때뿐이고, 그 밖은 9회다.
/// (반론 F-2 「성능 계약과 벤치 불일치」는 여기서 계속 닫혀 있다.)
///
/// ## ★ 여기서 재는 것은 호스트 숫자다 — 실기가 아니다
///
/// 계획서 3-2절이 *"macOS 비율 기준 자체를 폐기한다"* 고 못박았다. 이 수치는 **구현이
/// findings 수준인지 확인하는 용도**이지 실기 수용 기준이 아니다. 실기 실측은 릴리스 선행 조건이다.
@Suite(
    "성경 검색 성능",
    .enabled(if: ProcessInfo.processInfo.environment["TADAK_BENCH"] != nil)
)
struct BibleSearchBenchmark {

    /// findings A-1 의 표본들.
    private static let samples = ["사랑", "믿음", "소망", "평안", "감사", "은혜", "기도"]

    private func milliseconds(_ body: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// 여러 번 재서 **최소값**을 쓴다 — 최소값이 캐시·스케줄링 잡음이 가장 적게 섞인 값이다.
    private func best(of rounds: Int = 7, _ body: () -> Void) -> Double {
        (0..<rounds).map { _ in milliseconds(body) }.min() ?? 0
    }

    @Test("한 번 스캔 — findings A-1 표본")
    func singleScan() {
        let repository = BundledBibleRepository().makeSearcher()
        var report = "\n[한 번 스캔]\n"
        for sample in Self.samples {
            let count = repository.search(sample, limit: 100).count
            let ms = best { _ = repository.search(sample, limit: 100) }
            report += String(format: "  %@ %.2fms (%d건)\n", sample, ms, count)
        }
        print(report)
    }

    /// ★ **fixture 하나로는 최악을 못 본다** (2026-09-21 정정, 반론자1 A-1).
    ///
    /// 예전 벤치는 「둘 셋 넷 다섯 은혜로운말씀」 **하나**만 쓰고 5.51ms를 얻어
    /// *"예산 16.7ms의 35%"* 라고 적었다. **값은 재현되지만 fixture가 최악이 아니다** —
    /// 느슨 스캔 비용은 **앵커 히트 수**를 따라가 질의마다 10배까지 차이 난다
    /// (ko_50k 4,000낱말 전수: 중앙 0.90ms · p95 2.19ms · **최대 6.39ms**).
    ///
    /// 그래서 **실사용 문장**을 넣고 **최소·중앙·최대를 전부** 찍는다.
    /// `min`만 찍으면 사용자가 겪는 나쁜 쪽이 안 보인다.
    ///
    /// 한 바퀴는 **새 차례**(가지치기 둘 + 창마다 똑같은 말 → 붙인 말 + 모두 무시, 2026-12-23)다 — `newCascade`.
    @Test("★ 캐스케이드 한 바퀴 — 꼬리별 최소·중앙·최대")
    func worstCaseCascade() {
        let repository = BundledBibleRepository().makeSearcher()

        let tails = [
            ("벤치 fixture", "둘 셋 넷 다섯 은혜로운말씀"),
            ("실사용 문장", "그래서 내가 말했잖아 지금 당장 어디예요"),
            ("비싼 낱말 다섯", "위해서가 어디예요 자네에겐 시간이야 괴물이야"),
            ("앞 창이 걸림", "포도주 사람 예수"),
            ("붙인 말", "주 이름 으로"),
            ("붙인 말 셋", "하나님 의 사랑"),
        ]
        print("\n[캐스케이드 한 바퀴 — 40회]  예산 16.7ms")
        for (name, tail) in tails {
            var scans = 0
            let runs = (0..<40).map { _ in
                milliseconds { scans = 0; _ = Self.newCascade(tail, repository, scans: &scans) }
            }.sorted()
            let median = runs[runs.count / 2]
            print(String(format: "  %-16@ 최소 %5.2f / 중앙 %5.2f / 최대 %5.2f ms  훑기 %d회",
                         name as NSString, runs.first ?? 0, median, runs.last ?? 0, scans))
        }
    }

    /// ★ **지금(예전 차례)과 새 차례 견주기** (2026-12-23) — 같은 꼬리, 같은 실행에서 잰다(측정용 사본을 따로 두지 않는다).
    ///
    /// 꼬리는 단어 사전(`tools/data/ko_50k.txt`, 저장소 밖에 두지 않고 gitignore된 자리) 앞 3,000 낱말로 만든
    /// 다섯 낱말 300개 + 끝이 흔한 성경 낱말인 100개 + 예시. 사전이 없으면 예시만 잰다. 꼬리마다 5회 최소값.
    @Test("★ 지금과 새 차례 — 평균·최악·훑기")
    func oldVersusNewOrder() throws {
        let repository = BundledBibleRepository().makeSearcher()
        var tails: [String] = []
        let dictionary = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tools/data/ko_50k.txt")
        if let text = try? String(contentsOf: dictionary, encoding: .utf8) {
            let words = text.split(separator: "\n").prefix(3_000).compactMap { $0.split(separator: " ").first.map(String.init) }
            for i in 0..<300 { tails.append((0..<5).map { words[(i * 7 + $0 * 131) % words.count] }.joined(separator: " ")) }
            let common = ["사랑", "믿음", "은혜", "하나님", "예수", "기도", "말씀", "소망", "평안", "감사"]
            for i in 0..<100 {
                tails.append((0..<4).map { words[(i * 11 + $0 * 97) % words.count] }.joined(separator: " ") + " " + common[i % 10])
            }
        }
        tails += [
            "둘 셋 넷 다섯 은혜로운말씀", "그래서 내가 말했잖아 지금 당장 어디예요", "위해서가 어디예요 자네에겐 시간이야 괴물이야",
            "사랑 믿음 은혜 하나님 사람", "오늘 저녁 뭐 먹을까 사랑", "이 그 저 내 네 사랑", "포도주 사람 예수", "주 이름 으로",
            "주의 이름 으로", "믿음 으로", "하나님 의 사랑", "사랑 하는 자", "사랑 을", "이름 이", "여호와 는 나의 목자 시니",
            "사람 예수", "너는 가라", "오래참음", "오래 참음", "주의 이름으로", "아주", "사람 아주", "우리 가서",
        ]
        typealias Order = (String, BundledBibleSearcher, inout Int) -> String?
        let orders: [(String, Order)] = [("지금", Self.oldCascade), ("새 차례", Self.newCascade)]
        print("\n[지금과 새 차례 — 꼬리 \(tails.count)개, 5회 최소값]  평균ms / 최악ms / 평균 훑기 / 최대 훑기")
        for (name, order) in orders {
            var total = 0.0, worst = 0.0, scanTotal = 0, scanMax = 0
            for tail in tails {
                var scans = 0
                let ms = best(of: 5) { scans = 0; _ = order(tail, repository, &scans) }
                total += ms
                worst = max(worst, ms)
                scanTotal += scans
                scanMax = max(scanMax, scans)
            }
            print(String(format: "  %-8@ %5.2f / %5.2f / %4.1f / %d", name as NSString, total / Double(tails.count), worst,
                         Double(scanTotal) / Double(tails.count), scanMax))
        }
    }

    private static func windows(_ tail: String) -> [String] {
        let words = tail.split(whereSeparator: { $0.isWhitespace })
        guard let last = words.last else { return [] }
        return (1...min(words.count, 5)).map { String(tail[words[words.count - $0].startIndex..<last.endIndex]) }
    }

    private static func letters(_ text: String) -> Int { text.filter { !$0.isWhitespace }.count }

    /// 예전 차례(2026-09-21 ~ 12-22) — 창5~1 똑같은 말, 전부 0이면 창5~1 모두 무시.
    private static func oldCascade(_ tail: String, _ searcher: BundledBibleSearcher, scans: inout Int) -> String? {
        let all = windows(tail).reversed()
        for query in all where query.count >= 2 {
            scans += 1
            if !searcher.search(query, limit: 1_000).isEmpty { return query }
        }
        for query in all where letters(query) >= 4 {
            scans += 1
            if !searcher.searchIgnoringSpaces(query, limit: 1_000).isEmpty { return query }
        }
        return nil
    }

    /// 새 차례 — `KeyboardCore.BibleSearchCascade.search(tail:)`를 옮긴 것(TadakData는 KeyboardCore를 모른다).
    /// 가지치기 둘 → 창마다 똑같은 말 → 붙인 말(`SpacedQueryRule.allowsJoining`과 같은 문턱) → 모두 무시.
    private static func newCascade(_ tail: String, _ searcher: BundledBibleSearcher, scans: inout Int) -> String? {
        let all = windows(tail)
        guard let lastWord = all.first else { return nil }
        func exact(_ query: String) -> Bool? {
            guard query.count >= 2 else { return nil }
            scans += 1
            return !searcher.search(query, limit: 1_000).isEmpty
        }
        func joined(_ query: String) -> Bool {
            scans += 1
            return !searcher.searchJoiningTypedSpaces(query, limit: 1_000).isEmpty
        }
        func anywhere() -> String? {
            for query in all.reversed() where letters(query) >= 4 {
                scans += 1
                if !searcher.searchIgnoringSpaces(query, limit: 1_000).isEmpty { return query }
            }
            return nil
        }
        func allowsJoining(_ query: String) -> Bool {
            guard !query.contains(where: \.isNewline) else { return false }   // 줄바꿈은 띄운 자리가 아니다
            let parts = query.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { return false }
            return letters(query) >= 4
                || (letters(query) == 3 && parts.count == 2 && parts[1].count == 1
                    && BibleJoinedSpaceTests.joinableEndings.contains(parts[1].first!))
        }
        let lastWordHit = exact(lastWord)
        if lastWordHit == false { return anywhere() }
        var lastTwoJoined = false
        if all.count >= 2 {
            lastTwoJoined = joined(all[1])
            if !lastTwoJoined { return lastWordHit == true ? lastWord : anywhere() }
        }
        for size in stride(from: all.count, through: 1, by: -1) {
            let query = all[size - 1]
            if (size == 1 ? lastWordHit : exact(query)) == true { return query }
            if size >= 2, allowsJoining(query), size == 2 ? lastTwoJoined : joined(query) { return query }
        }
        return anywhere()
    }

    /// ★ **다섯 낱말 하나씩 세기** (v1.6.0, PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md` 3절).
    ///
    /// 구절 찾기 판을 열 때 꼬리의 낱말마다 `BibleSearchCascade.search(tail: 낱말)`을 한 번씩 부른다(주 스레드 밖).
    /// 낱말 하나짜리 꼬리의 캐스케이드는 **정확 한 번, 0건이고 공백 뺀 4글자 이상이면 느슨 한 번**이다
    /// (한 낱말에는 붙인 말이 없다 — 2026-12-23 차례에서도 그대로) —
    /// TadakData는 KeyboardCore를 모르므로 그 차례를 여기에 그대로 옮긴다(두 글자 미만은 세지 않는다).
    @Test("★ 다섯 낱말 하나씩 세기 — 판을 열 때")
    func fiveWordCounts() {
        let repository = BundledBibleRepository().makeSearcher()

        func count(_ word: String) -> Int {
            guard word.count >= 2 else { return 0 }
            let exact = repository.search(word, limit: 1_000)
            guard exact.isEmpty, word.count >= 4 else { return exact.count }
            return repository.searchIgnoringSpaces(word, limit: 1_000).count
        }

        let tails = [
            ("사장님 예시", "포도주 사람 예수"),
            ("실사용 문장", "그래서 내가 말했잖아 지금 당장 어디예요"),
            ("비싼 낱말 다섯", "위해서가 어디예요 자네에겐 시간이야 괴물이야"),
            ("흔한 낱말 다섯", "사랑 믿음 은혜 하나님 사람"),
        ]
        print("\n[다섯 낱말 하나씩 세기 — 40회]")
        for (name, tail) in tails {
            let words = tail.split(separator: " ").suffix(5).map(String.init)
            let counts = words.map(count)
            let runs = (0..<40).map { _ in milliseconds { for word in words { _ = count(word) } } }.sorted()
            print(String(format: "  %-16@ 최소 %5.2f / 중앙 %5.2f / 최대 %5.2f ms  %@",
                         name as NSString, runs.first ?? 0, runs[runs.count / 2], runs.last ?? 0,
                         counts.map(String.init).joined(separator: ",") as NSString))
        }
    }

    /// 느슨 스캔이 **정확 스캔보다 얼마나 비싼가** — 공백 건너뛰기 비교가 붙는 값이다.
    @Test("★ 띄어쓰기 무시 — 한 번 스캔 비용")
    func spaceInsensitiveCost() {
        let repository = BundledBibleRepository().makeSearcher()
        print("\n[띄어쓰기 무시 한 번]")
        for sample in ["오래참음", "태초에하나님이", "사랑", "은혜"] {
            let exact = best { _ = repository.search(sample, limit: 1_000) }
            let loose = best { _ = repository.searchIgnoringSpaces(sample, limit: 1_000) }
            let count = repository.searchIgnoringSpaces(sample, limit: 1_000).count
            print(String(format: "  %@ 정확 %.2fms / 느슨 %.2fms (%d건)", sample, exact, loose, count))
        }
    }

    /// ★ **꺼 둔 사용자가 빈도표 비용을 안 내는지** — 수치로 증명한다 (반론자1 A-6).
    ///
    /// 예전에는 `BundledBibleRepository.init`이 무조건 스캐너를 만들었고, 스캐너 init이
    /// 본문 4.4MB를 훑어 바이트 빈도표를 만들었다. 성경 검색은 **기본값이 꺼짐**인데
    /// 조립 지점이 저장소를 저장 프로퍼티로 들고 있어(성경 **채움글**이 쓴다)
    /// **모든 사용자가 키보드 등장마다** 그 값을 냈다.
    ///
    /// 이제 스캐너는 `makeSearcher()`로 분리됐다. 아래 둘의 차이가 **꺼 둔 사용자가 아끼는 값**이다.
    @Test("★ 저장소를 여는 비용 — 꺼짐 / 켜짐")
    func initCost() {
        // 꺼진 사용자 경로: 저장소만 연다(mmap + 헤더 검증). 빈도표 없음.
        let closed = best(of: 5) { _ = BundledBibleRepository() }
        // 켠 사용자 경로: 저장소 + 검색기(본문 전체 훑기 → 빈도표)
        let opened = best(of: 5) {
            let store = BundledBibleRepository()
            _ = store.makeSearcher()
        }
        // 검색기만 따로 — 이것이 예전에 모두가 내던 값이다
        let store = BundledBibleRepository()
        let searcherOnly = best(of: 5) { _ = store.makeSearcher() }

        print(String(
            format: "\n[init] 꺼짐 %.3fms / 켜짐 %.3fms / 검색기만 %.3fms  (차이가 꺼 둔 사용자가 아끼는 값)\n",
            closed, opened, searcherOnly
        ))
        // 꺼진 경로가 켠 경로보다 **확실히** 싸야 한다 — 아니면 분리가 안 된 것이다
        #expect(closed < opened)
    }
}
