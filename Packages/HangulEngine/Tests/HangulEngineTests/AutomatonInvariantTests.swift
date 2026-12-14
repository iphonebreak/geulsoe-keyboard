import CryptoKit
import Foundation
import Testing

/// 오토마타 고정 시험 — `HangulAutomaton.swift`는 자판이 몇 개가 되든 **한 바이트도** 바뀌지 않는다.
///
/// 자판별 차이는 `JamoSource` 구현체 안에서만 처리한다(CLAUDE.md 입력 파이프라인 3층 분리).
/// 나랏글을 들이면서 오토마타를 자판별로 분기시키지 않았다는 증거를 파일 해시로 남긴다.
/// 이 시험이 깨졌다면 오토마타를 고친 것이다 — 해시를 바꾸기 전에 설계 문서
/// `docs/v1.5.0/design-reviews/naratgeul.md`의 오토마타 불변 절을 먼저 다시 정한다.
@Suite("오토마타 파일 고정")
struct AutomatonInvariantTests {

    /// `shasum -a 256 Sources/HangulEngine/HangulAutomaton.swift` — 나랏글 이식 전 기준(2026-11-26)
    static let pinnedSHA256 = "1b63f602da72d062805ab1807ca664f8a0f95fed1cb82d917e8837bdd85c72bb"

    @Test("HangulAutomaton.swift 해시가 고정값과 같다")
    func automatonSourceIsUnchanged() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // HangulEngineTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // HangulEngine
            .appendingPathComponent("Sources/HangulEngine/HangulAutomaton.swift")
        let data = try Data(contentsOf: url)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(digest == Self.pinnedSHA256)
    }
}
