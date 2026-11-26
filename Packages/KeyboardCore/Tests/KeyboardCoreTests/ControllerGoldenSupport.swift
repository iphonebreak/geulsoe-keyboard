import CryptoKit
import Foundation
@testable import KeyboardCore

// 세 자판 고정 기대값·나랏글 무작위 시험이 함께 쓰는 시험 도구.
//
// ★ 여기를 고치면 `ThreeLayoutControllerGoldenTests`의 기대값이 무의미해질 수 있다 — 문서 모형의 연산·문맥 규칙과
//   난수 생성기는 기대값을 뜬 뒤로 바꾸지 않는다. 새 동작이 필요하면 새 타입을 만든다.

/// 커서가 있는 가짜 호스트 문서 — 커서 자리에 넣고, 커서 앞을 지운다. 외부 커서 이동(`moveCursor`)을 흉내 낸다.
///
/// 연산은 순서대로 기록한다(`operations`). 커서 앞보다 많이 지우라고 하면 지울 수 있는 만큼만 지우고 `overDeletes`를 센다 —
/// 확정된 앞 글자 너머를 지우려 한 흔적이다. 시험 문자열만 다룬다(사용자 입력이 아니다).
@MainActor
final class CursorDocument: TextOutput {
    enum Operation: Equatable, CustomStringConvertible {
        case insert(String)
        case delete(Int)

        var description: String {
            switch self {
            case .insert(let text): "insert(\(text))"
            case .delete(let count): "delete(\(count))"
            }
        }
    }

    /// 문맥으로 돌려주는 커서 앞 글자 수 상한 — iOS `documentContextBeforeInput`의 약 300자
    static let contextLimit = 300

    private(set) var characters: [Character] = []
    private(set) var cursor = 0
    private(set) var operations: [Operation] = []
    private(set) var overDeletes = 0
    var hasSelectedText = false

    var text: String { String(characters) }

    func textBeforeCursor(limit: Int = CursorDocument.contextLimit) -> String {
        String(characters[max(0, cursor - limit)..<cursor])
    }

    func insertText(_ inserted: String) {
        operations.append(.insert(inserted))
        let added = Array(inserted)
        characters.insert(contentsOf: added, at: cursor)
        cursor += added.count
    }

    func deleteBackward(_ count: Int) {
        operations.append(.delete(count))
        let removable = min(count, cursor)
        if removable < count { overDeletes += 1 }
        characters.removeSubrange((cursor - removable)..<cursor)
        cursor -= removable
    }

    var documentContextBeforeInput: String? { textBeforeCursor() }

    /// 외부 커서 이동(사용자가 손으로 옮김). 문서는 그대로다
    func moveCursor(to position: Int) {
        cursor = min(max(0, position), characters.count)
    }

    /// 호스트가 문서 전체를 바꿈(자동 완성·붙여넣기 등 — 키보드가 모르는 편집). 커서는 끝으로 간다
    func hostReplaceAll(with replacement: String) {
        characters = Array(replacement)
        cursor = characters.count
    }

    /// 호스트가 커서 자리에 글을 넣음(키보드가 모르는 편집)
    func hostInsert(_ inserted: String) {
        let added = Array(inserted)
        characters.insert(contentsOf: added, at: cursor)
        cursor += added.count
    }
}

/// 시드 고정 난수 — SplitMix64. 표준 라이브러리 `random(in:using:)`의 알고리즘은 Swift 버전마다 바뀔 수 있어 쓰지 않는다
/// (바뀌면 컨트롤러가 그대로여도 기대값이 깨진다). 고르기는 나머지 연산 하나로만 한다.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< bound
    mutating func int(below bound: Int) -> Int {
        precondition(bound > 0)
        return Int(next() % UInt64(bound))
    }

    mutating func pick<T>(_ items: [T]) -> T {
        items[int(below: items.count)]
    }
}

enum GoldenHash {
    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
