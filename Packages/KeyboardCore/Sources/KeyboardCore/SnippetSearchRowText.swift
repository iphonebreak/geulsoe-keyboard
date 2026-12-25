import TadakDomain

/// 글 한 줄과 형광펜 자리 — 자리는 이 글 안의 것이다
public struct SnippetSearchLine: Equatable, Sendable {
    public let text: String
    public let highlights: [Range<String.Index>]

    init(_ text: String, highlights: [Range<String.Index>] = []) {
        self.text = text
        self.highlights = highlights
    }
}

/// 채움글 찾기 판의 줄 하나에 보일 글(PDR `snippet-search-tool.md` 4-1·4-2절)
public struct SnippetSearchRowText: Equatable, Sendable {
    public let title: SnippetSearchLine
    /// 오른쪽 이름표. 훑어보기에서 단축어가 없는 글이면 nil
    public let badge: String?
    public let detail: SnippetSearchLine

    public var accessibilityLabel: String { SnippetSearchText.rowLabel(title: title.text, badge: badge) }
}

/// 줄 글을 만든다 — **그 줄을 그릴 때만** 부른다(목록은 번호만 든다).
///
/// 둘째 줄: 내용에서 걸렸으면 걸린 낱말이 든 줄, 단축어에서 걸렸고 제목에 그 말이 없으면 그 단축어, 나머지는 본문 첫 줄.
/// 본문 줄은 어느 쪽이든 낱말 첫머리만 칠한다 — 내용을 찾은 띄어쓰기 규칙(`SnippetSearchHits.bodyRule`, 2026-12-23)으로.
public struct SnippetSearchRowComposer {

    /// 둘째 줄 글이 못 쓰는 폭(pt) — 판 좌우 4씩, 줄 좌우 12씩, 여유 4
    private static let reservedRowWidth = 36.0

    private let panel: SnippetSearchPanel
    private let fit: BibleVersePreview.Fit
    /// 목록 판이면 지금 목록의 찾을 말(고른 낱말)의 스캐너, 훑어보기면 nil(형광펜 없음)
    private let scanner: SnippetTextScanner?
    private let number: Int?
    /// 내용을 찾은 띄어쓰기 규칙 — 본문 줄은 이 규칙으로만 칠한다(붙인 말 결과에서 모두 무시 자리를 칠하지 않는다)
    private let bodyRule: SnippetBodyRule

    public init(panel: SnippetSearchPanel, panelWidth: Double) {
        self.panel = panel
        fit = BibleVersePreview.Fit(panelWidth: panelWidth, reservedWidth: Self.reservedRowWidth)
        // 낱말 칩을 골랐으면 그 낱말에 칠한다(2026-12-22 — 구절 찾기와 같게 형광펜은 새 낱말)
        if let query = panel.searchedQuery {
            scanner = SnippetTextScanner(query: query.text)
            number = query.number
        } else {
            scanner = nil
            number = nil
        }
        bodyRule = panel.searchedBodyRule ?? .exact
    }

    public func row(_ id: SnippetSearchItemID) -> SnippetSearchRowText? {
        guard let item = panel.catalog.item(id) else { return nil }
        guard let scanner else {
            return SnippetSearchRowText(title: SnippetSearchLine(item.title), badge: browseBadge(item), detail: firstLine(item))
        }
        let title = Self.compactLine(item.title, scanner)
        return SnippetSearchRowText(title: title, badge: resultBadge(item), detail: resultDetail(item, title: title, scanner))
    }

    // MARK: 이름표

    private func resultBadge(_ item: SnippetSearchItem) -> String {
        numberBadge(item) ?? SnippetCandidateText.originName(item.origin)
    }

    private func browseBadge(_ item: SnippetSearchItem) -> String? {
        numberBadge(item) ?? item.triggers.first { !$0.isEmpty }.map(SnippetSearchText.triggerBadge)
    }

    private func numberBadge(_ item: SnippetSearchItem) -> String? {
        item.number.map { SnippetSearchText.numberBadge(origin: SnippetCandidateText.originName(item.origin), number: $0) }
    }

    // MARK: 둘째 줄

    private func firstLine(_ item: SnippetSearchItem) -> SnippetSearchLine {
        SnippetSearchLine(SnippetPreviewLine.firstLine(of: item.body))
    }

    private func resultDetail(_ item: SnippetSearchItem, title: SnippetSearchLine, _ scanner: SnippetTextScanner) -> SnippetSearchLine {
        let matchedTrigger = item.triggers.first { scanner.compactMatch(in: $0) != nil }
        let isNumberHit = item.number != nil && item.number == number
        if matchedTrigger == nil, !isNumberHit, scanner.compactMatch(in: item.ownTitle) == nil, let hit = scanner.firstWordStart(in: item.body, rule: bodyRule) {
            return bodyLine(item.body, hit: hit, scanner)
        }
        if let matchedTrigger, title.highlights.isEmpty {
            let prefix = Array(SnippetSearchText.triggerLinePrefix), trigger = Array(matchedTrigger)
            let marks = Self.characterRanges(of: scanner.compactMatches(in: matchedTrigger), in: trigger)
            return Self.line(prefix + trigger, marks: marks.map { $0.shifted(by: prefix.count) })
        }
        let line = SnippetPreviewLine.firstLine(of: item.body), characters = Array(line)
        return Self.line(characters, marks: Self.characterRanges(of: scanner.wordStarts(in: line, rule: bodyRule), in: characters))
    }

    /// 걸린 낱말이 든 본문 줄 — 길면 걸린 자리 둘레만. 칠할 자리는 **줄 전체에서** 찾은 뒤 창으로 옮긴다
    /// (잘린 창에서 찾으면 「송축하리」의 '축하'가 창 맨 앞에 와 낱말 첫머리로 보인다)
    private func bodyLine(_ body: String, hit: Range<Int>, _ scanner: SnippetTextScanner) -> SnippetSearchLine {
        let utf8 = body.utf8
        func isLineBreak(_ byte: UInt8) -> Bool { byte == 0x0A || byte == 0x0D }
        let hitStart = utf8.index(utf8.startIndex, offsetBy: hit.lowerBound)
        let lineStart = utf8[..<hitStart].lastIndex(where: isLineBreak).map { utf8.index(after: $0) } ?? utf8.startIndex
        let lineEnd = utf8[hitStart...].firstIndex(where: isLineBreak) ?? utf8.endIndex
        // 들여쓰기는 뺀다
        let line = String(body[lineStart..<lineEnd].drop(while: \.isWhitespace))
        let characters = Array(line)
        let marks = Self.characterRanges(of: scanner.wordStarts(in: line, rule: bodyRule), in: characters)
        guard let first = marks.first else { return SnippetSearchLine(line) }
        let window = BibleVersePreview.windowBounds(
            characterCount: characters.count, match: first, windowLength: fit.windowLength, pullLength: fit.visibleLength)
        let ellipsis = Array("...")
        let lead = window.lowerBound > 0 ? ellipsis : []
        let trail = window.upperBound < characters.count ? ellipsis : []
        return Self.line(lead + characters[window] + trail,
                         marks: marks.map { $0.clamped(to: window) }.filter { !$0.isEmpty }.map { $0.shifted(by: lead.count - window.lowerBound) })
    }

    // MARK: 바이트 자리 → 글자 자리

    private static func compactLine(_ text: String, _ scanner: SnippetTextScanner) -> SnippetSearchLine {
        let characters = Array(text)
        return line(characters, marks: characterRanges(of: scanner.compactMatches(in: text), in: characters))
    }

    private static func line(_ characters: [Character], marks: [Range<Int>]) -> SnippetSearchLine {
        let text = String(characters)
        return SnippetSearchLine(text, highlights: marks.map { mark in
            let start = text.index(text.startIndex, offsetBy: mark.lowerBound)
            return start..<text.index(start, offsetBy: mark.count)
        })
    }

    /// 오름차순 바이트 구간들을 그것이 걸친 글자 구간으로 — 글을 한 번만 훑는다
    private static func characterRanges(of byteRanges: [Range<Int>], in characters: [Character]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var index = 0, byte = 0
        for range in byteRanges {
            while index < characters.count, byte + characters[index].utf8.count <= range.lowerBound {
                byte += characters[index].utf8.count
                index += 1
            }
            let start = index
            while index < characters.count, byte < range.upperBound {
                byte += characters[index].utf8.count
                index += 1
            }
            if start < index { result.append(start..<index) }
        }
        return result
    }
}

private extension Range<Int> {
    func shifted(by offset: Int) -> Range<Int> { (lowerBound + offset)..<(upperBound + offset) }
}
