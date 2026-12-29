import Foundation
import TadakDomain

/// 내용(본문)을 어느 띄어쓰기 규칙으로 찾았나 — 한 찾기 결과에서 내용 단계는 하나다(PDR `joined-space-search.md` 4절).
///
/// - `exact` 똑같은 말 — 띄어쓰기까지 그대로(지금과 같다)
/// - `joined` 붙인 말 — 사용자가 띄운 자리에서만 본문 띄어쓰기가 있어도·없어도 맞는다
/// - `anywhere` 모두 무시 — 띄어쓰기를 어디서나 무시한다
///
/// 셋 다 **낱말 첫머리**에서 시작해야 맞고, **줄바꿈은 띄운 자리로 치지 않는다**(둘째 줄 글이 걸린 자리가 든 한 줄을 보인다).
public enum SnippetBodyRule: Hashable, Sendable {
    case exact, joined, anywhere
}

/// 채움글 글 안에서 찾을 말을 **UTF-8 바이트로 바로** 찾는다(PDR `snippet-search-tool.md` 3-2·9-1절).
///
/// 단축어·제목은 띄어쓰기를 빼고 어디든, 내용은 낱말 첫머리만 — 내용의 띄어쓰기 규칙은 `SnippetBodyRule`(똑같은 말 먼저,
/// 없으면 붙인 말, 끝으로 모두 무시 — 차례는 `SnippetSearcher`가 정한다, 2026-12-23 `joined-space-search.md` 4절).
///
/// 사본·색인을 만들지 않는다 — 메모리에 있는 글을 그 자리에서 훑고, 이어져 있지 않은 글만 그때 사본을 쓴다.
/// ★ 본문에 `String.contains`를 쓰지 않는다(맥에서도 866곡 한 바퀴에 82ms).
/// 자리는 모두 **UTF-8 바이트 자리**다. UTF-8은 글자 중간에서 우연히 맞는 일이 없어 시작 자리는 늘 글자의 첫 바이트다.
struct SnippetTextScanner {

    /// 본문용 — 찾을 말 그대로, A~Z는 소문자로
    private let needle: [UInt8]
    /// 단축어·제목용 — 띄어쓰기를 뺀 것. 내용의 붙인 말·모두 무시도 이 바이트로 찾는다
    private let compactNeedle: [UInt8]
    /// `compactNeedle` 바이트마다 '바로 앞에 사용자가 띄웠나' — 붙인 말의 표(글자 첫 바이트에만 참이 선다)
    private let typedGaps: [Bool]
    /// 찾을 말 첫 글자의 마지막 바이트 자리 — 한글 첫 바이트(`0xEA~0xED`)는 거의 모든 글자가 같아 이것부터 찾는다
    private let anchor: Int

    init(query: String) {
        needle = query.utf8.map(Self.folded)
        compactNeedle = SnippetEntry.normalizedTrigger(query).utf8.map(Self.folded)
        var gaps: [Bool] = []
        var pendingGap = false
        for character in query {
            if character.isWhitespace {
                pendingGap = !gaps.isEmpty
                continue
            }
            gaps += [pendingGap] + Array(repeating: false, count: character.utf8.count - 1)
            pendingGap = false
        }
        typedGaps = gaps
        anchor = max(0, (query.unicodeScalars.first.map { UTF8.width($0) } ?? 1) - 1)
    }

    // MARK: 내용 — 낱말 첫머리만

    /// 본문에서 낱말 첫머리에 있는 첫 자리. 없으면 nil.
    /// - Parameter rule: 띄어쓰기 규칙 — 붙인 말·모두 무시면 맞은 구간에 건너뛴 본문 띄어쓰기가 든다
    func firstWordStart(in text: String, rule: SnippetBodyRule = .exact) -> Range<Int>? {
        guard !needle.isEmpty else { return nil }
        return Self.withBytes(of: text) { nextWordStart(in: $0, from: 0, rule: rule) }
    }

    /// 낱말 첫머리에 있는 자리 전부(겹치지 않게) — 형광펜
    func wordStarts(in text: String, rule: SnippetBodyRule = .exact) -> [Range<Int>] {
        guard !needle.isEmpty else { return [] }
        return Self.withBytes(of: text) { bytes in
            var found: [Range<Int>] = []
            var from = 0
            while let range = nextWordStart(in: bytes, from: from, rule: rule) {
                found.append(range)
                from = range.upperBound
            }
            return found
        }
    }

    /// 띄어쓰기를 빼고 **어디든** 들어 있나(낱말 첫머리·줄바꿈을 보지 않는다) — 붙인 말·모두 무시 단계가 볼 항목을 미리 고른다.
    /// 붙인 말·모두 무시로 긴 말이 맞은 항목에는 마지막 낱말이 띄어쓰기만 끼어 들어 있다(`SnippetSearcher.search`)
    ///
    /// 한 줄 안의 띄어쓰기만 넘는다 — 뒤 단계가 줄을 건너 맞는 일이 없으므로 그것으로 충분하다. 첫 글자 앵커를 `memchr`로 찾는다
    /// (3MB 팩을 한 바이트씩 훑으면 맥에서도 몇 ms가 든다).
    func containsCompact(in text: String) -> Bool {
        guard !compactNeedle.isEmpty else { return false }
        return Self.withBytes(of: text) { bytes in
            var start = 0
            let lastStart = bytes.count - compactNeedle.count
            while start <= lastStart {
                guard let hit = nextAnchor(in: bytes, from: start + anchor, through: lastStart + anchor) else { return false }
                start = hit - anchor
                if spacedEnd(in: bytes, from: start, rule: .anywhere) != nil { return true }
                start += 1
            }
            return false
        }
    }

    private func nextWordStart(in bytes: UnsafeBufferPointer<UInt8>, from: Int, rule: SnippetBodyRule) -> Range<Int>? {
        let target = rule == .exact ? needle : compactNeedle
        guard !target.isEmpty else { return nil }
        var start = from
        let lastStart = bytes.count - target.count
        while start <= lastStart {
            // 앵커는 첫 글자 안이라 셋 모두 같은 자리다(첫 글자 앞에는 띄어쓰기가 없다)
            guard let hit = nextAnchor(in: bytes, from: start + anchor, through: lastStart + anchor) else { return nil }
            start = hit - anchor
            if Self.isWordStart(bytes, at: start) {
                if rule == .exact {
                    if matches(bytes, at: start) { return start..<(start + needle.count) }
                } else if let end = spacedEnd(in: bytes, from: start, rule: rule) {
                    return start..<end
                }
            }
            start += 1
        }
        return nil
    }

    /// 붙인 말·모두 무시로 `start`에서 맞으면 끝 자리. 본문 띄어쓰기는 **한 줄 안의 것만** 건너뛴다(줄바꿈은 경계).
    private func spacedEnd(in bytes: UnsafeBufferPointer<UInt8>, from start: Int, rule: SnippetBodyRule) -> Int? {
        var index = start
        var matched = 0
        while index < bytes.count {
            if matched > 0, let space = Self.inlineWhitespaceLength(bytes, at: index) {
                guard rule == .anywhere || typedGaps[matched] else { return nil }
                index += space
                continue
            }
            guard Self.folded(bytes[index]) == compactNeedle[matched] else { return nil }
            index += 1
            matched += 1
            if matched == compactNeedle.count { return index }
        }
        return nil
    }

    /// 한 줄 안의 띄어쓰기 글자 바이트 수 — 줄바꿈(LF·VT·FF·CR·NEL·줄/문단 구분자)은 nil. 띄어쓰기가 아니어도 nil
    private static func inlineWhitespaceLength(_ bytes: UnsafeBufferPointer<UInt8>, at index: Int) -> Int? {
        let length = whitespaceLength(bytes, at: index)
        guard length > 0 else { return nil }
        let byte = bytes[index]
        if (0x0A...0x0D).contains(byte) { return nil }
        if byte == 0xC2, index + 1 < bytes.count, bytes[index + 1] == 0x85 { return nil }
        if byte == 0xE2, index + 2 < bytes.count, bytes[index + 1] == 0x80, bytes[index + 2] == 0xA8 || bytes[index + 2] == 0xA9 {
            return nil
        }
        return length
    }

    private func nextAnchor(in bytes: UnsafeBufferPointer<UInt8>, from: Int, through last: Int) -> Int? {
        guard from <= last, let base = bytes.baseAddress else { return nil }
        let target = needle[anchor]
        // A~Z·a~z는 대소문자 두 바이트를 봐야 해서 하나씩 본다. 나머지는 memchr
        guard !(0x61...0x7A).contains(target) else {
            var index = from
            while index <= last {
                if Self.folded(bytes[index]) == target { return index }
                index += 1
            }
            return nil
        }
        guard let hit = memchr(base + from, Int32(target), last - from + 1) else { return nil }
        return base.distance(to: hit.assumingMemoryBound(to: UInt8.self))
    }

    private func matches(_ bytes: UnsafeBufferPointer<UInt8>, at start: Int) -> Bool {
        for offset in needle.indices where Self.folded(bytes[start + offset]) != needle[offset] { return false }
        return true
    }

    /// 바로 앞 글자가 낱말 글자가 아닌가. 앞 글자 **하나만** 풀어 본다 — 여러 바이트 문장부호(`“`, `·`)가 있으므로
    /// 「앞 바이트가 0x80 이상이면 낱말 속」으로 줄이지 않는다
    private static func isWordStart(_ bytes: UnsafeBufferPointer<UInt8>, at start: Int) -> Bool {
        var end = start
        while end > 0 {
            var lead = end - 1
            while lead > 0, bytes[lead] & 0xC0 == 0x80 { lead -= 1 }
            guard let scalar = decodedScalar(bytes[lead..<end]) else { return true }
            if SnippetSearchWord.isWordScalar(scalar) { return false }
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .enclosingMark, .spacingMark:
                end = lead   // 덧붙는 부호 — 그 앞의 바탕 글자를 본다(é를 풀어 쓴 e + 악센트, 1️⃣)
            default:
                // 자모를 풀어 쓴 음절의 중성·종성은 낱말 속이다. 홀로 선 낱자(ㅅ, ㆍ)는 경계다
                return !(0x1160...0x11FF).contains(scalar.value)
            }
        }
        return true
    }

    private static func decodedScalar(_ bytes: Slice<UnsafeBufferPointer<UInt8>>) -> Unicode.Scalar? {
        var decoder = UTF8()
        var iterator = bytes.makeIterator()
        guard case .scalarValue(let scalar) = decoder.decode(&iterator) else { return nil }
        return scalar
    }

    // MARK: 단축어·제목 — 띄어쓰기를 빼고 어디든

    /// 첫 자리와, 그것이 글의 첫머리인지
    func compactMatch(in text: String) -> (range: Range<Int>, isHead: Bool)? {
        Self.withBytes(of: text) { nextCompact(in: $0, from: 0) }
    }

    /// 자리 전부(겹치지 않게) — 형광펜
    func compactMatches(in text: String) -> [Range<Int>] {
        Self.withBytes(of: text) { bytes in
            var found: [Range<Int>] = []
            var from = 0
            while let match = nextCompact(in: bytes, from: from) {
                found.append(match.range)
                from = match.range.upperBound
            }
            return found
        }
    }

    /// 숫자만인 찾을 말이 **통째로 같은 수**로 든 첫 자리 — 숫자가 띄어쓰기 없이 이어져 있고 바로 앞뒤 글자가 ASCII 숫자가 아닐 때만
    /// (2026-12-29, 기본 제공 문구). '1'은 '헌법 1조'·'애국가 1절'에 맞고 '헌법 10조'·'헌법 21조'에는 안 맞는다
    func wholeNumberMatch(in text: String) -> (range: Range<Int>, isHead: Bool)? {
        Self.withBytes(of: text) { bytes in
            var from = 0
            while let match = nextCompact(in: bytes, from: from) {
                let before = match.range.lowerBound > 0 ? bytes[match.range.lowerBound - 1] : 0
                let after = match.range.upperBound < bytes.count ? bytes[match.range.upperBound] : 0
                let isContiguous = match.range.count == compactNeedle.count
                if isContiguous, !Self.isASCIIDigit(before), !Self.isASCIIDigit(after) { return match }
                from = match.range.lowerBound + 1
            }
            return nil
        }
    }

    @inline(__always)
    private static func isASCIIDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }

    private func nextCompact(in bytes: UnsafeBufferPointer<UInt8>, from: Int) -> (range: Range<Int>, isHead: Bool)? {
        guard let first = compactNeedle.first else { return nil }
        var isHead = from == 0
        var start = from
        while start < bytes.count {
            let space = Self.whitespaceLength(bytes, at: start)
            if space > 0 {
                start += space
                continue
            }
            if Self.folded(bytes[start]) == first, let end = compactEnd(in: bytes, from: start) { return (start..<end, isHead) }
            isHead = false
            start += 1
        }
        return nil
    }

    private func compactEnd(in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int? {
        var index = start
        var matched = 0
        while index < bytes.count {
            let space = matched > 0 ? Self.whitespaceLength(bytes, at: index) : 0
            if space > 0 {
                index += space
                continue
            }
            guard Self.folded(bytes[index]) == compactNeedle[matched] else { return nil }
            index += 1
            matched += 1
            if matched == compactNeedle.count { return index }
        }
        return nil
    }

    /// `Character.isWhitespace`인 글자의 바이트 수, 아니면 0 — `SnippetEntry.normalizedTrigger`가 빼는 것과 같은 글자들이다(시험이 견준다)
    static func whitespaceLength(_ bytes: UnsafeBufferPointer<UInt8>, at index: Int) -> Int {
        let byte = bytes[index]
        if byte < 0x80 { return byte == 0x20 || (0x09...0x0D).contains(byte) ? 1 : 0 }
        func next(_ offset: Int) -> UInt8 { index + offset < bytes.count ? bytes[index + offset] : 0 }
        switch byte {
        case 0xC2: return next(1) == 0x85 || next(1) == 0xA0 ? 2 : 0
        case 0xE1: return next(1) == 0x9A && next(2) == 0x80 ? 3 : 0
        case 0xE2:
            if next(1) == 0x80 { return (0x80...0x8A).contains(next(2)) || [0xA8, 0xA9, 0xAF].contains(next(2)) ? 3 : 0 }
            return next(1) == 0x81 && next(2) == 0x9F ? 3 : 0
        case 0xE3: return next(1) == 0x80 && next(2) == 0x80 ? 3 : 0
        default: return 0
        }
    }

    // MARK: 바이트

    /// 찾기와 같은 접기(A~Z만 소문자)를 한 글 — 찾기가 같게 보는 두 말을 같은 값으로 만든다(낱말 칩의 같은 낱말 견주기, 2026-12-22)
    static func foldedText(_ text: String) -> String {
        String(decoding: text.utf8.map(folded), as: UTF8.self)
    }

    @inline(__always)
    private static func folded(_ byte: UInt8) -> UInt8 {
        (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
    }

    private static func withBytes<Result>(of text: String, _ body: (UnsafeBufferPointer<UInt8>) -> Result) -> Result {
        if let result = text.utf8.withContiguousStorageIfAvailable(body) { return result }
        var copy = text
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable(body) ?? body(UnsafeBufferPointer(start: nil, count: 0))
    }
}
