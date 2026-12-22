import Foundation

/// 채움글 찾기 — 커서 앞 글에서 **찾을 말**과 **지울 글**을 만든다(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 2절).
///
/// 재료는 `InputController.textTail`·`textTailIsTruncated` 둘뿐이다 — 호스트 문맥을 새로 읽지 않는다.
/// ★ 두 값 모두 **사용자 입력**이다. 화면과 찾기에만 쓰고 저장·로그·분석에 넣지 않는다(보안 규칙).
public struct SnippetSearchQuery: Equatable, Sendable {

    /// 찾을 말 — NFC, 안의 이어진 띄어쓰기는 한 칸. 판 맨 앞에 보이는 말도 이것이다
    public let text: String
    /// 지울 글 — 찾을 말의 첫 글자부터 **커서까지의 원문**(뒤에 띄어쓰기 없이 붙은 문장부호·낱자·이모지 포함). 언제나 꼬리의 끝이다.
    /// ~~뒤에 붙은 띄어쓰기도 든다~~ — 2026-12-22부터 찾을 말 뒤에 띄어쓰기가 있으면 찾지 않는다(`windows`)
    public let deletion: String
    /// 찾을 말에 든 낱말 수
    public let wordCount: Int

    /// 끝에서부터 보는 낱말 수 상한
    public static let maximumWordCount = 5

    /// 숫자로만 된 한 낱말이면 그 번호 — 번호형 팩의 번호와 **똑같이 적었을 때만**(`0405`는 nil)
    var number: Int? {
        guard wordCount == 1, let value = Int(text), String(value) == text else { return nil }
        return value
    }

    /// 다섯 낱말부터 하나까지, **긴 것부터**. 낱말이 없으면 빈 배열(= 훑어보기).
    ///
    /// **마지막 낱말 끝과 커서 사이에 띄어쓰기가 하나라도 있으면 낱말이 없는 것으로 본다**(2026-12-22 사장님 결정 —
    /// 「'사람 ' 이렇게 띄어쓰기가 들어가 있는경우 채움글 찾기가 되는데 성경 단어 찾기 처럼 안되게 하자」).
    /// `사람 `·`사람. `만이 아니라 다음 낱말의 첫 자음을 친 순간(`사람 ㅇ`)·천지인 점(`사람 ㆍ`)·`사람 .`도 찾지 않는다 —
    /// 꼬리 끝 글자만 보면 띄어쓰기에서 사라진 개수가 자음 하나에 되살아났다가 다음 글자에 바뀐다.
    /// 판정은 이 한 곳이다 — 도구 누름(`SnippetSearchGate.toolTap`)과 아이콘 개수(`SnippetSearchToolBadge.count`)가 모두 이 결과를 따른다.
    ///
    /// - Parameter isTruncated: 꼬리 앞이 잘렸나. 잘렸으면 맨 앞에서 시작하는 낱말은 반쪽일 수 있어 버린다
    public static func windows(inTail tail: String, isTruncated: Bool) -> [SnippetSearchQuery] {
        // 붙여넣은 글은 줄바꿈째 꼬리에 남는다 — 마지막 줄만 본다
        let lineStart = tail.lastIndex(where: \.isNewline).map { tail.index(after: $0) } ?? tail.startIndex
        let words = words(in: tail, from: lineStart).filter { !(isTruncated && $0.lowerBound == tail.startIndex) }
        guard let end = words.last?.upperBound, !tail[end...].contains(where: \.isWhitespace) else { return [] }
        let recent = words.suffix(maximumWordCount)
        return zip(recent, (1...recent.count).reversed()).map { word, count in
            SnippetSearchQuery(text: searchText(tail[word.lowerBound..<end]), deletion: String(tail[word.lowerBound...]), wordCount: count)
        }
    }

    /// 낱말 하나씩의 찾을 말 — 낱말마다 고르는 칩(2026-12-22 개정)의 재료. 꼬리 순서, 모두 `wordCount == 1`(숫자면 번호 일치가 걸린다).
    ///
    /// 낱말 나누기·마지막 줄·잘린 첫 낱말·띄어쓰기 뒤·다섯 낱말 상한은 `windows`와 **같은 규칙**이다 — 칩 낱말이 처음 찾기의 낱말과 같아야 한다.
    /// **마지막 낱말만 지울 글을 갖는다**(그 낱말부터 커서까지 — `windows`의 마지막과 같은 값). 앞쪽 낱말은 지우지 않으므로 지울 글이 빈 글이다.
    public static func words(inTail tail: String, isTruncated: Bool) -> [SnippetSearchQuery] {
        let lineStart = tail.lastIndex(where: \.isNewline).map { tail.index(after: $0) } ?? tail.startIndex
        let words = words(in: tail, from: lineStart).filter { !(isTruncated && $0.lowerBound == tail.startIndex) }
        guard let end = words.last?.upperBound, !tail[end...].contains(where: \.isWhitespace) else { return [] }
        let recent = Array(words.suffix(maximumWordCount))
        return recent.indices.map { index in
            let word = recent[index]
            let isLast = index == recent.count - 1
            return SnippetSearchQuery(text: searchText(tail[word]), deletion: isLast ? String(tail[word.lowerBound...]) : "", wordCount: 1)
        }
    }

    /// 낱말 구간들 — 시작은 늘 글자(Character) 경계다. 끝은 글자 안일 수 있다(음절에 붙은 옛 결합형 낱자는 낱말이 아니다)
    private static func words(in tail: String, from lineStart: String.Index) -> [Range<String.Index>] {
        var words: [Range<String.Index>] = []
        var start: String.Index?
        var index = lineStart
        while index < tail.endIndex {
            let next = tail.index(after: index)
            let wordEnd = SnippetSearchWord.wordEnd(of: tail[index..<next])
            if wordEnd > index {
                if start == nil { start = index }
                if wordEnd < next, let first = start {
                    words.append(first..<wordEnd)
                    start = nil
                }
            } else if let first = start {
                words.append(first..<index)
                start = nil
            }
            index = next
        }
        if let first = start { words.append(first..<tail.endIndex) }
        return words
    }

    private static func searchText(_ span: Substring) -> String {
        var result = ""
        var previousWasSpace = false
        for character in span {
            let isSpace = character.isWhitespace
            if !isSpace { result.append(character) } else if !previousWasSpace { result.append(" ") }
            previousWasSpace = isSpace
        }
        return result.precomposedStringWithCanonicalMapping
    }
}

/// 찾을 말을 나눌 때와 본문의 낱말 첫머리를 볼 때 **같이 쓰는** 낱말 글자 판정 — 글자·숫자는 낱말이고,
/// 띄어쓰기·문장부호·이모지·**낱자**(ㅅ, ㅏ, 천지인 ㆍ)는 경계다.
///
/// 채움글 칩의 `SnippetWordBoundary`와 **일부러 다르다** — 거기서는 낱자도 앞말의 일부다.
enum SnippetSearchWord {

    static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xAC00...0xD7A3: true
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xD7B0...0xD7FF, 0xFFA0...0xFFDC: false
        default: scalar.properties.isAlphabetic || scalar.properties.numericType != nil
        }
    }

    /// 글자 하나에서 낱말에 드는 부분의 끝 — 낱말 글자가 아니면 시작 자리.
    /// 자모를 풀어 쓴 음절(NFD)은 한 덩어리 낱말 글자이고, 완성 음절 뒤에 병합된 옛 낱자(`ᆢ`)는 뺀다
    static func wordEnd(of character: Substring) -> String.Index {
        guard let first = character.unicodeScalars.first else { return character.startIndex }
        if isConjoiningJamo(first) {
            let composed = String(character).precomposedStringWithCanonicalMapping
            return composed.unicodeScalars.first.map(isWordScalar) == true ? character.endIndex : character.startIndex
        }
        guard isWordScalar(first) else { return character.startIndex }
        return character.unicodeScalars.dropFirst().firstIndex(where: isConjoiningJamo) ?? character.endIndex
    }

    static func isConjoiningJamo(_ scalar: Unicode.Scalar) -> Bool {
        (0x1100...0x11FF).contains(scalar.value)
    }
}
