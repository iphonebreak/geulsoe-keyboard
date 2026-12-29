import Foundation
import Testing
@testable import KeyboardCore

/// 프록시처럼 **빈 값이 없다고 적혀 있지만 실제로는 비어 올 수 있는** 문서 번호
@MainActor
@Suite("문서 번호 읽기")
struct DocumentIdentifierTests {

    private final class Proxy: NSObject {
        var identifier: NSUUID?
        @objc func documentIdentifier() -> NSUUID? { identifier }
    }

    private let getter = #selector(Proxy.documentIdentifier)

    @Test("★ 칸에 이어지지 않아 번호가 비면 nil이다 — 죽지 않는다")
    func emptyIdentifier() {
        #expect(DocumentIdentifier.read(from: Proxy(), getter: getter) == nil)
    }

    @Test("번호가 있으면 그 값 그대로다 — 여러 번 읽어도 같다")
    func value() {
        let proxy = Proxy(), identifier = UUID()
        proxy.identifier = identifier as NSUUID
        for _ in 0..<100 { #expect(DocumentIdentifier.read(from: proxy, getter: getter) == identifier) }
    }
}
