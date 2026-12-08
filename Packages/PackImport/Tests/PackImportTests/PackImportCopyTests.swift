import Foundation
import Testing
import TadakDomain
@testable import PackImport

// 외부 채움글 1-c 4단계 — 가져오기 문구 표 `PackImportCopy`(계획서 `external-snippet-packs-1c-plan.md` 4-4절 · 5절 4행 ②,
// 시안 `docs/v1.3.0/design/external-snippet-packs/index.html` 3-A·3-B·3-E·4-A~4-C·4-E~4-I, 4-G 표). 판이 바꾸는 줄은 `PackCopySetTests`가 두 판으로 본다(1.3.0은 xlsx 중심판 — R38, CSV 전용판의 AC-35는 `PackCopyLintTests`).
// 사유 → 문구 매핑은 **전부**(새 사유가 생기면 아래 `exhaustive` switch가 컴파일되지 않는다). 오류 문구에 파일 내용·파일 이름이 없다(AC-34).
// 숫자 검사는 1~3단계와 같은 잣대 — 숫자는 위치·개수·필드 상한(편집기가 이미 보이는 값)만 허용한다. U6·금칙어·xlsx(AC-35)는 6단계 `PackCopyLintTests`가 한 곳에서 본다.

// MARK: - 사유 전부

/// 컴파일러가 빠짐을 잡는다 — `PackImportFailure`에 사유를 더하면 이 switch가 깨져 문구 매핑을 같이 더하게 된다
private func exhaustive(_ failure: PackImportFailure) {
    switch failure {
    case .fileTooLarge, .emptyFile, .unsupportedEncoding, .invalidUTF8AfterBOM, .invalidUTF16, .encodingDoesNotMatchBOM, .undecodable,
         .quote, .tooManyLines, .tooManyRecords, .headerNotRecognized, .columnCountMismatch, .duplicateHeader, .duplicateHeaderAlias,
         .mixedModeHeader, .missingRequiredColumn, .tooManyColumns, .metaAfterHeader, .duplicateMeta, .duplicateSourceMeta, .unknownMeta,
         .unsupportedEscapeMeta, .metaValueCount, .metaTooManyCells, .templateInPhrasesMode,
         .mergedHeaderOrMeta, .nonTextHeaderCell, .workbook:
        break
    }
}

private func exhaustive(_ reason: SkipReason) {
    switch reason {
    case .columnCount, .missingNumber, .invalidNumber, .numberOutOfRange, .missingTrigger, .tooManyTriggers, .triggerTooLong,
         .emptyBody, .titleTooLong, .bodyTooLong, .formula, .dateFormat, .booleanOrError, .numberCell, .merged:
        break
    }
}

/// 위치는 시안 4-F·4-G 예시 값(12번째 항목 · 40번째 줄) — 숫자 검사가 이 둘만 지운다
private let failureTable: [(PackImportFailure, String)] = [
    (.fileTooLarge, "파일이 너무 커요. 항목을 나눠 여러 팩으로 만들어 주세요."),
    (.emptyFile, "파일에 내용이 없어요. 머리글을 쓰고 그 아래에 항목을 넣어 주세요."),
    (.unsupportedEncoding, "이 파일의 글자 방식은 지원하지 않아요. 'CSV UTF-8'로 저장해 주세요."),
    (.invalidUTF8AfterBOM, "UTF-8이라고 표시된 파일인데 깨진 글자가 있어요. 파일이 손상됐을 수 있어요."),
    (.invalidUTF16, "UTF-16이라고 표시된 파일인데 깨진 글자가 있어요. 파일이 손상됐을 수 있어요. 'CSV UTF-8'로 다시 저장해 주세요."),
    (.encodingDoesNotMatchBOM, "파일이 알리는 글자 방식과 달라요. 파일에 맞는 방식을 골라 주세요."),
    (.undecodable(.utf8), "고른 글자 방식으로는 읽을 수 없어요. 다른 방식을 골라 보세요."),
    (.undecodable(.cp949), "고른 글자 방식으로는 읽을 수 없어요. 다른 방식을 골라 보세요."),
    (.quote(CSVQuoteError(kind: .unterminated, record: 12, line: 40)), "12번째 항목(40번째 줄) 근처에서 따옴표가 닫히지 않았어요."),
    (.quote(CSVQuoteError(kind: .characterAfterClosingQuote, record: 12, line: 40)),
     "12번째 항목(40번째 줄) 근처에서 닫는 따옴표 뒤에 글자가 더 있어요. 칸 안의 따옴표는 두 번(\"\") 써 주세요."),
    (.tooManyLines, "항목이 너무 많아요. 여러 팩으로 나눠 주세요."),
    (.tooManyRecords, "항목이 너무 많아요. 여러 팩으로 나눠 주세요."),
    (.headerNotRecognized, "머리글을 찾지 못했어요. 머리글 위에는 정보 줄(#...)과 빈 줄만 둘 수 있어요."),
    (.columnCountMismatch(record: 12, line: 40), "칸 수가 머리글과 달라요. 12번째 항목(40번째 줄) 근처의 쉼표나 따옴표를 확인해 주세요."),
    (.duplicateHeader, "같은 이름의 열이 두 번 있어요. 하나만 남겨 주세요."),
    (.duplicateHeaderAlias, "같은 뜻의 열이 두 개 있어요(예: '본문'과 'body'). 하나만 남겨 주세요."),
    (.mixedModeHeader, "'번호'와 '단축어' 열을 함께 쓸 수 없어요. 팩 하나는 한 종류예요."),
    (.missingRequiredColumn, "꼭 필요한 열이 없어요. '본문' 열과 '번호'나 '단축어' 열을 넣어 주세요."),
    (.tooManyColumns, "칸이 너무 많아요. 필요한 칸만 남겨 주세요."),
    (.metaAfterHeader(record: 12, line: 40), "'#이름' 같은 정보 줄은 머리글 위에 있어야 해요. 정렬하다 아래로 내려갔는지 확인해 주세요."),
    (.duplicateMeta(record: 12, line: 40), "같은 정보 줄(#이름, #틀, #출처)이 두 번 있어요. 하나만 남겨 주세요."),
    (.duplicateSourceMeta(record: 12, line: 40), "'#출처'와 '#권리'는 같은 정보 줄이에요. 하나만 남겨 주세요."),
    (.unknownMeta(record: 12, line: 40), "모르는 정보 줄(#...)이 있어요. 정보 줄은 '#이름', '#틀', '#출처'만 쓸 수 있어요."),
    (.unsupportedEscapeMeta(record: 12, line: 40), "'#escape' 줄은 아직 쓸 수 없어요. 그 줄을 지우고 다시 가져와 주세요."),
    (.metaValueCount(record: 12, line: 40), "정보 줄의 칸 수가 맞지 않아요. '#이름', '#출처'는 값 하나, '#틀'은 1~8개예요."),
    (.metaTooManyCells(record: 12, line: 40), "정보 줄의 칸 수가 맞지 않아요. '#이름', '#출처'는 값 하나, '#틀'은 1~8개예요."),
    (.templateInPhrasesMode, "단축어 열이 있는 파일에는 '#틀' 줄을 쓸 수 없어요."),
    // 1-e ③ — 엑셀만 내는 머리글·정보 줄 사유(문구에 xlsx 말이 없어 두 판 공유). 엑셀 컨테이너·XML 사유(`.workbook`)는 `workbookOnlyCopy`
    (.mergedHeaderOrMeta(record: 12, line: 40), "머리글이나 정보 줄에 병합한 칸이 있어요. 병합을 풀어 주세요."),
    (.nonTextHeaderCell(record: 12, line: 40), "머리글이나 정보 줄에 수식, 날짜처럼 글이 아닌 칸이 있어요. 그 칸을 글로 바꿔 주세요.")
]

/// 시안 4-F(CSV판) + 계획서 4-4절 「건너뛴 행」 표 — (사유, 고치는 법)
private let skipTable: [(SkipReason, String, String)] = [
    (.columnCount, "칸 수가 머리글과 달라요", "쉼표가 빠졌거나 더 있어요"),
    (.missingNumber, "번호가 비어 있어요", "번호 칸을 채워 주세요"),
    (.invalidNumber, "번호가 1~9999가 아니에요", "번호 칸을 확인해 주세요"),
    (.numberOutOfRange, "번호가 1~9999가 아니에요", "번호 칸을 확인해 주세요"),
    (.missingTrigger, "단축어가 비어 있어요", "단축어 칸을 채워 주세요"),
    (.tooManyTriggers, "단축어가 너무 많아요", "한 항목에 단축어는 10개까지예요"),
    (.triggerTooLong, "단축어가 너무 길어요", "단축어 하나는 40자까지예요"),
    (.emptyBody, "본문이 비어 있어요", "본문을 채워 주세요"),
    (.titleTooLong, "제목이 너무 길어요", "제목은 60자까지예요"),
    (.bodyTooLong, "본문이 너무 길어요", "본문은 한 칸에 3,000자까지예요"),
    // 1-e ③ — 6-4 사유 5종(엑셀만 낸다, 문구에 xlsx 말이 없다)
    (.formula, "수식이에요", "'값만 붙여넣기'로 바꿔 주세요"),
    (.dateFormat, "날짜 서식이에요", "그 열 서식을 '텍스트'로 바꿔 주세요"),
    (.booleanOrError, "TRUE/FALSE나 오류 값이에요", "그 열 서식을 '텍스트'로 바꿔 주세요"),
    (.numberCell, "숫자로 저장된 칸이에요", "그 열 서식을 '텍스트'로 바꿔 주세요"),
    (.merged, "병합한 칸이 있어요", "병합을 풀어 주세요")
]

private func review(selected: PackEncodingReview.Encoding, utf8Failed: Int, cp949Failed: Int) -> PackEncodingReview {
    PackEncodingReview(selected: selected,
                       utf8: .init(isReadable: utf8Failed == 0, failedLines: utf8Failed, samples: [.init(meta: nil, text: "새해 인사")]),
                       cp949: .init(isReadable: cp949Failed == 0, failedLines: cp949Failed, samples: [.init(meta: nil, text: "새해 인사")]),
                       recordCount: 37, multilineBodyCount: 37)
}

// MARK: - 매핑

@Suite("외부 채움글 1-c 4단계 — 가져오기 문구 매핑 (4-4절·시안 4-F·4-G)")
struct PackImportCopyMappingTests {

    @Test("★ PackImportFailure 사유 전부 → 4-G 제목 아래 문구(시안·계획서 4-4절 글자)")
    func everyFailure() {
        for (failure, expected) in failureTable {
            exhaustive(failure)
            #expect(PackImportCopy.failureMessage(.structural(failure), source: .file) == expected, "\(failure)")
        }
        #expect(PackImportCopy.failureTitle(.file) == "이 파일은 가져올 수 없어요")
    }

    @Test("붙여넣기는 「파일」 대신 붙여 넣은 글·표로 말한다")
    func pasteWording() {
        #expect(PackImportCopy.failureTitle(.paste) == "이 표는 가져올 수 없어요")
        #expect(PackImportCopy.failureMessage(.structural(.fileTooLarge), source: .paste)
                == "붙여 넣은 글이 너무 길어요. 항목을 나눠 여러 팩으로 만들어 주세요.")
        #expect(PackImportCopy.failureMessage(.structural(.emptyFile), source: .paste)
                == "붙여 넣은 글에 내용이 없어요. 머리글을 쓰고 그 아래에 항목을 넣어 주세요.")
        #expect(PackImportCopy.failureMessage(.structural(.templateInPhrasesMode), source: .paste)
                == "단축어 열이 있는 표에는 '#틀' 줄을 쓸 수 없어요.")
        #expect(PackImportCopy.failureMessage(.structural(.headerNotRecognized), source: .paste)
                == PackImportCopy.failureMessage(.structural(.headerNotRecognized), source: .file))
    }

    @Test("상태기계의 거부 둘 — 파일을 열지 못함 · 유효 행 0(4-G 「가져올 수 있는 행이 없어요」)")
    func sessionProblems() throws {
        #expect(PackImportCopy.failureMessage(.fileUnreadable, source: .file)
                == "파일을 열 수 없어요. 파일 앱에서 이 기기에 내려받은 뒤 다시 골라 주세요.")
        let draft = try ImportHelper.draft("번호,제목,본문\n0,a,b")
        #expect(PackImportCopy.failureMessage(.noValidRecords(draft.skipped), source: .file)
                == "가져올 수 있는 행이 없어요. 건너뛴 이유를 확인해 주세요.")
    }

    @Test("머리글 예시는 머리글 사유에만, 「구조가 틀리면 통째로」 풋터는 구조 오류에만")
    func failureSections() throws {
        let header: [PackImportFailure] = [.headerNotRecognized, .duplicateHeader, .duplicateHeaderAlias, .mixedModeHeader,
                                           .missingRequiredColumn, .tooManyColumns, .columnCountMismatch(record: 12, line: 40)]
        for (failure, _) in failureTable {
            #expect(PackImportCopy.showsHeaderExample(.structural(failure)) == header.contains(failure), "\(failure)")
        }
        #expect(PackImportCopy.headerExamples == ["번호, 제목, 본문", "단축어, 제목, 본문"])
        #expect(PackImportCopy.failureFooter(.structural(.headerNotRecognized), source: .file)
                == "파일 내용은 보여 주지 않아요. 한 행이라도 구조가 틀리면 다른 행도 믿을 수 없어 통째로 받지 않아요.")
        #expect(PackImportCopy.failureFooter(.structural(.quote(CSVQuoteError(kind: .unterminated, record: 12, line: 40))), source: .paste)
                == "붙여 넣은 내용은 보여 주지 않아요. 한 행이라도 구조가 틀리면 다른 행도 믿을 수 없어 통째로 받지 않아요.")
        #expect(PackImportCopy.failureFooter(.structural(.fileTooLarge), source: .file) == "파일 내용은 보여 주지 않아요.")
        let draft = try ImportHelper.draft("번호,제목,본문\n0,a,b")
        #expect(PackImportCopy.failureFooter(.noValidRecords(draft.skipped), source: .file)
                == "건너뛴 행은 내용 없이 위치와 이유만 보여요.")
    }

    @Test("★ SkipReason 전부 → 사유 + 고치는 법 한 줄(시안 4-F CSV판·계획서 4-4절) — 상한 숫자는 PackLimits에서")
    func everySkipReason() {
        for (reason, label, fix) in skipTable {
            exhaustive(reason)
            #expect(PackImportCopy.skipReason(reason) == label, "\(reason)")
            #expect(PackImportCopy.skipFix(reason) == fix, "\(reason)")
        }
        #expect(PackImportCopy.skipTitle(SkippedRecord(record: 12, line: 40, reason: .invalidNumber))
                == "12번째 항목(40번째 줄): 번호가 1~9999가 아니에요")
    }

    @Test("4-H 건너뛴 이유 — 같은 문구는 묶고(번호 형식·범위), 많은 것부터, 같으면 먼저 나온 것부터")
    func skipGroups() {
        let skipped: [SkipReason] = [.invalidNumber, .emptyBody, .columnCount, .numberOutOfRange, .columnCount, .invalidNumber,
                                     .columnCount, .columnCount, .columnCount, .missingTrigger]
        let groups = PackImportCopy.skipGroups(skipped.enumerated().map { SkippedRecord(record: $0.offset, line: $0.offset, reason: $0.element) })
        #expect(groups.map(\.label) == ["칸 수가 머리글과 달라요", "번호가 1~9999가 아니에요", "본문이 비어 있어요", "단축어가 비어 있어요"])
        #expect(groups.map(\.count) == [5, 3, 1, 1])
        #expect(PackImportCopy.skipReasonCount(300) == "300행")
    }

    @Test("4-H 건너뜀 비율 — 반올림, 받은 행이 있으면 100%로 보이지 않는다",
          arguments: [(340, 600, 57), (1, 2, 50), (299, 300, 99), (0, 10, 0), (0, 0, 0)])
    func skippedPercent(skipped: Int, total: Int, percent: Int) {
        #expect(PackImportPreview.percent(skipped: skipped, of: total) == percent)
    }

    /// ★ 상태 줄 표 — **고른 쪽이 깨졌을 때만** 문장, 고른 쪽이 읽히면 다른 쪽이 깨졌어도 nil(사장님 실기 2026-10-07 — 양쪽 대칭)
    static let encodingStatusTable: [(PackEncodingReview.Encoding, Int, Int, String?)] = [
        (.utf8, 0, 37, nil),                                                                        // UTF-8 고름 · CP949 깨짐 — 실기 지적
        (.cp949, 37, 0, nil),                                                                       // CP949 고름·읽힘 · UTF-8 깨짐
        (.utf8, 37, 0, "UTF-8로는 읽을 수 없어요(깨진 글자 37행). 다른 쪽을 골라 주세요."),
        (.cp949, 0, 37, "한국어(CP949)로는 읽을 수 없어요(깨진 글자 37행). 다른 쪽을 골라 주세요."),
        (.utf8, 1_234, 0, "UTF-8로는 읽을 수 없어요(깨진 글자 1,234행). 다른 쪽을 골라 주세요."),     // 검증 F-6 ② 천 단위 쉼표(S-4)
        (.cp949, 37, 1_234, "한국어(CP949)로는 읽을 수 없어요(깨진 글자 1,234행). 다른 쪽을 골라 주세요."),  // 둘 다 깨짐 — 고른 쪽 수
        (.utf8, 0, 0, "두 가지로 다 읽혀요. 표본을 보고 맞는 쪽을 골라 주세요."),                           // 4-C
        (.cp949, 0, 0, "두 가지로 다 읽혀요. 표본을 보고 맞는 쪽을 골라 주세요.")
    ]

    @Test("★ 4-B·4-C 글자 확인 상태 줄 — 고른 쪽이 깨졌을 때만 문장, 둘 다 읽히면 4-C", arguments: encodingStatusTable)
    func encodingStatus(selected: PackEncodingReview.Encoding, utf8Failed: Int, cp949Failed: Int, line: String?) {
        #expect(PackImportCopy.encodingStatus(review(selected: selected, utf8Failed: utf8Failed, cp949Failed: cp949Failed)) == line)
    }

    @Test("★ R29 4-B·4-C 글자 확인 — 표 머리 「불러온 글자」·「불러온 개수」·방식 이름")
    func encodingLines() {
        let both = review(selected: .utf8, utf8Failed: 0, cp949Failed: 0)
        #expect(PackImportCopy.samplesHeader(both) == "불러온 글자: UTF-8")
        #expect(PackImportCopy.alternativeHeader(both) == "한국어(CP949)로 고르면")
        #expect(PackImportCopy.samplesHeader(review(selected: .cp949, utf8Failed: 37, cp949Failed: 0)) == "불러온 글자")
        #expect(PackImportCopy.countsHeader == "불러온 개수")
        #expect(PackImportCopy.encodingName(.utf8) == "UTF-8")
        #expect(PackImportCopy.encodingName(.cp949) == "한국어(CP949)")
    }

    @Test("★ R29 — 표본 한 줄: 정보 줄은 「이름 : …」「틀 : …」「출처 : …」, 데이터 칸은 글자 그대로, 못 읽은 자리는 안내")
    func sampleLines() {
        #expect(PackImportCopy.sampleLine(.init(meta: .name, text: "사자성어 넘버스")) == "이름 : 사자성어 넘버스")
        #expect(PackImportCopy.sampleLine(.init(meta: .template, text: "넘버스성어 {n}번")) == "틀 : 넘버스성어 {n}번")
        #expect(PackImportCopy.sampleLine(.init(meta: .license, text: "자체 작성")) == "출처 : 자체 작성")
        #expect(PackImportCopy.sampleLine(.init(meta: nil, text: "#메모,값")) == "#메모,값")
        #expect(PackImportCopy.sampleLine(nil) == "이 방식으로는 읽을 수 없는 칸")
        #expect(PackMetaField.allCases.map(PackImportCopy.metaLabel) == ["이름", "틀", "출처"])
    }

    @Test("★ R29 — 칸 나누기 되돌리기: 제목은 고른 칸 나누기를, 버튼은 직전 구분자(또는 고르기 화면)를 말한다 · 조사 (으)로")
    func delimiterRevertLines() {
        #expect(PackImportCopy.delimiterFailureTitle(.semicolon) == "칸을 세미콜론으로 나누면 읽을 수 없어요")
        #expect(PackImportCopy.delimiterFailureTitle(.comma) == "칸을 쉼표로 나누면 읽을 수 없어요")
        #expect(PackImportCopy.delimiterFailureTitle(.tab) == "칸을 탭으로 나누면 읽을 수 없어요")
        #expect(PackImportCopy.revertDelimiter(.init(failed: .semicolon, previous: .comma)) == "쉼표로 되돌리기")
        #expect(PackImportCopy.revertDelimiter(.init(failed: .comma, previous: .semicolon)) == "세미콜론으로 되돌리기")
        #expect(PackImportCopy.revertDelimiter(.init(failed: .comma, previous: .tab)) == "탭으로 되돌리기")
        #expect(PackImportCopy.revertDelimiter(.init(failed: .semicolon, previous: nil)) == "칸 나누기 다시 고르기")
        #expect(PackImportCopy.revertDelimiterFooter(.file) == "되돌리면 파일을 처음부터 다시 읽어요.")
        #expect(PackImportCopy.revertDelimiterFooter(.paste) == "되돌리면 붙여 넣은 표를 처음부터 다시 읽어요.")
    }

    @Test("★ 실기 피드백 2(2026-10-08) — 머리글 자리를 「첫 줄」로 말하지 않는다: 3-B 1절 제목 · 붙여넣기 풋터")
    func headerPlacementLines() {
        #expect(PackImportCopy.guideHeaderSection == "머리글")
        #expect(PackImportCopy.pasteFooter == "머리글('번호, 제목, 본문'이나 '단축어, 제목, 본문')이 있어야 해요. 머리글 위에는 정보 줄(#...)과 빈 줄만 둘 수 있어요. "
                + "엑셀이나 구글 시트에서 칸을 골라 복사하면 그대로 붙어요.")
    }

    @Test("★ 실기 피드백 2 — 문구가 말하는 규칙 = 판정: 머리글 위의 정보 줄·빈 줄은 붙여넣기·파일 모두 받고, 다른 줄이 있으면 머리글을 찾지 못한다")
    func headerPlacementRuleHolds() throws {
        let table = ["", "#이름\t예시 팩", "", "#출처\t자체 작성", "", "단축어\t본문", "인사\t안녕하세요"]
        let pasted = try ImportHelper.draft(table.joined(separator: "\n"))
        #expect(pasted.entries.count == 1 && pasted.meta.name == "예시 팩" && pasted.meta.license == "자체 작성")
        let file = try ImportHelper.draft(data: Data(table.joined(separator: "\r\n").utf8))
        #expect(PackVerdict(file) == PackVerdict(pasted))
        // 머리글 위에 정보 줄도 빈 줄도 아닌 줄(표 제목 따위)이 있으면 — 4-G 「머리글을 찾지 못했어요」
        for above in ["상용구 모음", "#이름\t예시 팩\n상용구 모음"] {
            #expect(throws: PackImportFailure.headerNotRecognized) { try PackImporter.read(text: above + "\n단축어\t본문\n인사\t안녕하세요") }
        }
    }

    @Test("★ R27 — 만드는 법 시트 그림·정보 줄 안내의 키는 `#출처`")
    func guideUsesSourceKey() {
        #expect(PackImportCopy.guideSheet[2] == ["#출처", "제작자 자체 작성", ""])
        #expect(PackImportCopy.guideMeta == ["머리글 위에 #이름, #틀, #출처 줄을 두면 가져올 때 미리 채워져요.",
                                             "정렬하다 아래로 내려가지 않게 해 주세요."])
    }

    @Test("★ 4-B·4-C CSV 실물 반영(계획서 11절 F-1·F-2) — CP949 안내 줄은 **한국어(CP949)로 읽은 경우에만**, 풋터 둘째 문장")
    func cp949CautionOnlyWhenReadAsCP949() throws {
        let caution = "한국어(CP949)로 저장한 파일은 일부 기호(예: —)가 저장할 때 이미 바뀌었을 수 있어요. 엑셀에서 'CSV UTF-8'로 다시 저장하면 바뀌지 않아요."
        #expect(PackImportCopy.cp949Caution(review(selected: .cp949, utf8Failed: 37, cp949Failed: 0)) == caution)
        #expect(PackImportCopy.cp949Caution(review(selected: .cp949, utf8Failed: 0, cp949Failed: 0)) == caution)   // 4-C 둘 다 읽힘
        #expect(PackImportCopy.cp949Caution(review(selected: .utf8, utf8Failed: 0, cp949Failed: 0)) == nil)
        #expect(PackImportCopy.cp949Caution(review(selected: .utf8, utf8Failed: 0, cp949Failed: 37)) == nil)
        #expect(PackImportCopy.cp949Caution(review(selected: .cp949, utf8Failed: 0, cp949Failed: 37)) == nil, "고른 쪽이 깨지면 상태 줄만")

        // 원본 바이트에서 — CP949 파일(자동 = CP949) · BOM 없는 UTF-8(자동 = UTF-8) · BOM UTF-8(확인 화면 자체가 없다)
        let csv = "trigger,body\n새해인사,새해 복 많이 받으세요\n"
        let cp949Data = try #require(csv.data(using: PackTextDecoder.cp949))
        let cp949File = try #require(PackEncodingReview.probe(cp949Data, choice: .automatic))
        #expect(cp949File.selected == .cp949)
        #expect(PackImportCopy.cp949Caution(cp949File) == caution)
        let utf8File = try #require(PackEncodingReview.probe(Data(csv.utf8), choice: .automatic))
        #expect(utf8File.selected == .utf8)
        #expect(PackImportCopy.cp949Caution(utf8File) == nil)
        #expect(PackEncodingReview.probe(Data([0xEF, 0xBB, 0xBF]) + Data(csv.utf8), choice: .automatic) == nil)

        #expect(PackImportCopy.encodingFooter == "글자가 깨져 보이면 위에서 다른 쪽을 골라 보세요. 고르면 파일을 처음부터 다시 읽어요.\n"
                + "엑셀에서는 'CSV UTF-8'로 저장하면 이 화면이 안 나와요. Numbers, 구글 시트의 CSV는 이 화면이 늘 떠요. 표본이 맞게 보이면 '다음'을 누르세요.")
    }

    @Test("4-E 미리보기 줄 — 파일에 적힌 틀(외 n개)·모르는 열·처음 n개·같은 번호/단축어·정리·따옴표")
    func previewLines() {
        #expect(PackImportCopy.fileTemplate(["사자성어 {n}번", "성어 {n}번"]) == "사자성어 {n}번 외 1개")
        #expect(PackImportCopy.fileTemplate(["사자성어 {n}번"]) == "사자성어 {n}번")
        #expect(PackImportCopy.fileTemplate([]) == nil)
        #expect(PackImportCopy.ignoredColumns(37) == "모르는 열 37개는 가져오지 않아요.")
        #expect(PackImportCopy.firstRowsHeader(count: 37) == "처음 37개")
        #expect(PackImportCopy.duplicates(37, mode: .numbered) == "같은 번호 37개: 뒤에 있는 것을 써요")
        #expect(PackImportCopy.duplicates(37, mode: .phrases) == "같은 단축어 37개: 뒤에 있는 것을 써요")
        #expect(PackImportCopy.skippedHeader(count: 37) == "건너뛴 행 37개")
        #expect(PackImportCopy.importOnly(37) == "그래도 37개만 가져오기")
        #expect(PackImportCopy.partialConfirmTitle(37) == "37개만 가져올까요?")
        #expect(PackImportCopy.partialConfirmMessage(skipped: 41) == "건너뛴 41개는 가져오지 않아요.")
        #expect(PackImportCopy.partialConfirmAction(37) == "37개만 가져오기")
        #expect(PackImportCopy.triggersLine(["새해인사", "새해 인사"]) == "단축어: 새해인사, 새해 인사")
    }

    @Test("3-E 붙여넣기 요약 — 줄 수 · 칸 나누기")
    func pasteSummary() {
        #expect(PackImportCopy.pasteSummary(lines: 42, delimiter: .tab) == "42줄, 칸 나누기: 탭")
        #expect(PackImportCopy.pasteSummary(lines: 42, delimiter: .comma) == "42줄, 칸 나누기: 쉼표")
        #expect(PackImportCopy.pasteSummary(lines: 42, delimiter: nil) == "42줄")
    }

    @Test("★ 4-I 단축어 확인 — 내 채움글(지금은 내 채움글) · 다른 팩(꺼짐·쉬는 중 표시) · 내장 팩(이 팩이 먼저)")
    func overlapLines() {
        let overlap = PackDraftOverlap(
            userSnippets: .init(source: .userSnippets, triggers: ["주소", "새해인사"], showsBeforeDraft: true),
            packs: [.init(source: .pack("a"), triggers: ["추석인사"], showsBeforeDraft: false),
                    .init(source: .pack("b"), triggers: ["회의실"], showsBeforeDraft: true),
                    .init(source: .pack("c"), triggers: ["추석인사", "인사"], showsBeforeDraft: false)],
            builtIn: .init(source: .builtIn, triggers: ["새해인사"], showsBeforeDraft: false))
        let summaries = ["a": PackSummary(id: "a", name: "인사말 예시", mode: .phrases, itemCount: 3, titleFormat: nil, isEnabled: false, status: .off),
                         "b": PackSummary(id: "b", name: "우리 회사 상용구", mode: .phrases, itemCount: 3, titleFormat: nil, isEnabled: true, status: .on),
                         "c": PackSummary(id: "c", name: "상용 영어", mode: .phrases, itemCount: 3, titleFormat: nil, isEnabled: true,
                                          status: .restingOverLimit)]
        let lines = PackImportCopy.overlapLines(overlap, summary: { summaries[$0] })
        #expect(lines == [
            .init(message: "내 채움글과 같은 단축어 2개: 목록에서 위에 있는 쪽이 먼저 떠요",
                  details: ["주소, 새해인사: 새 팩은 맨 아래에 붙어서 지금은 '내 채움글'이 떠요. 이 팩 문구를 먼저 띄우려면 '외부 채움글' 목록에서 길게 눌러 위로 올려요."],
                  isWarning: true),
            .init(message: "다른 팩과 같은 단축어 3개: 위에 있는 팩이 먼저 떠요",
                  details: ["추석인사: '인사말 예시' 팩(꺼짐)", "회의실: '우리 회사 상용구' 팩", "추석인사, 인사: '상용 영어' 팩(쉬는 중)"],
                  isWarning: true),
            .init(message: "내장 팩과 같은 단축어 1개: 이 팩이 먼저 떠요", details: ["새해인사: 내장 팩보다 앞서요"], isWarning: false)
        ])
        #expect(PackImportCopy.overlapLines(PackDraftOverlap(userSnippets: nil, packs: [], builtIn: nil), summary: { _ in nil }).isEmpty)
    }

    @Test("단축어가 여섯 개 이상이면 다섯 개 뒤 「외 n개」")
    func overlapTriggerListCap() {
        let triggers = ["가", "나", "다", "라", "마", "바", "사"]
        let lines = PackImportCopy.overlapLines(
            PackDraftOverlap(userSnippets: nil, packs: [], builtIn: .init(source: .builtIn, triggers: triggers, showsBeforeDraft: false)),
            summary: { _ in nil })
        #expect(lines.first?.details == ["가, 나, 다, 라, 마 외 2개: 내장 팩보다 앞서요"])
    }
}

// MARK: - AC-34 · 문구 검사

/// AC-34 — 오류 문구에 파일 내용·파일 이름이 없다. 표식 글자를 품은 파일을 실제로 거부시켜 본다
private let marker = "비밀표식"

@Suite("외부 채움글 1-c 4단계 — 오류 문구에 파일 내용 0 (AC-34)")
struct PackImportCopyContentLeakTests {

    @Test("★ 거부·건너뜀 문구에 파일 글자가 섞이지 않는다 — 표식이 든 칸을 사유마다 실제로 거부시켜 본다",
          arguments: [
            "번호,제목,본문\n1,\"\(marker)\n",                              // quote 닫히지 않음
            "번호,제목,본문\n1,\"\(marker)\"x,본문\n",                       // 닫는 따옴표 뒤 글자
            "\(marker),본문\n가,나\n",                                    // 머리글 없음(표식이 머리글 칸)
            "번호,본문,\(marker),본문\n1,가,나,다\n",                       // 같은 열 두 번
            "#\(marker),값\n번호,본문\n1,가\n",                            // 모르는 정보 줄
            "번호,본문\n1,가\n#이름,\(marker)\n",                          // 정보 줄이 머리글 뒤
            "번호,제목,본문\n\(marker),가,나\n",                          // 유효 0 — 번호 형식(건너뜀)
            "단축어,본문\n\(marker)\(String(repeating: "길", count: 60)),가\n"  // 유효 0 — 단축어 길이
          ])
    func noContentInMessages(_ text: String) throws {
        for source in [PackImportSource.paste(text), .file(Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8))] {
            var session = PackImportSession()
            let run = try required(session.start(source))
            session.receive(PackImportSession.compute(run, library: nil))
            guard case .failed(let problem) = session.phase else {
                Issue.record("거부여야 한다: \(session.phase)")
                return
            }
            var shown = [PackImportCopy.failureTitle(source.kind), PackImportCopy.failureMessage(problem, source: source.kind),
                         PackImportCopy.failureFooter(problem, source: source.kind)]
            if case .noValidRecords(let skipped) = problem {
                shown += skipped.flatMap { [PackImportCopy.skipTitle($0), PackImportCopy.skipFix($0.reason)] }
                shown += PackImportCopy.skipGroups(skipped).map(\.label)
            }
            for text in shown { #expect(!text.contains(marker), "\(text)") }
        }
    }
}

/// 4단계가 내는 모든 문구 — 문구 검사(숫자 · `allScreenCopy`의 U6·금칙어·xlsx)를 받는다. 개수·위치는 1~3단계와 같은 표시 값(37·41 · 12번째·40번째)으로 만든다.
/// 부를 때마다 지금 판으로 만든다(6단계 — 판을 바꿔 가며 읽는다)
var stage4Copy: [String] {
    var texts = [
        PackImportCopy.heroTitle, PackImportCopy.heroMessage, PackImportCopy.pickFile, PackImportCopy.firstTimeHeader,
        PackImportCopy.guideTitle, PackImportCopy.otherWaysHeader, PackImportCopy.pasteTitle, PackImportCopy.pasteRowDetail,
        PackImportCopy.guideHeaderSection, PackImportCopy.guideMetaSection,
        PackImportCopy.guideCellsSection, PackImportCopy.guideCellsFooter, PackImportCopy.guideSaveSection,
        PackImportCopy.pasteHeader, PackImportCopy.pasteFooter, PackImportCopy.pastePrivacy, PackImportCopy.readButton,
        PackImportCopy.clearButton, PackImportCopy.pasteSummary(lines: 37, delimiter: .tab),
        PackImportCopy.flowTitle, PackImportCopy.readingTitle(.file), PackImportCopy.readingTitle(.paste),
        PackImportCopy.readingMessage(.file), PackImportCopy.readingMessage(.paste),
        PackImportCopy.cancel, PackImportCopy.next, PackImportCopy.close,
        PackImportCopy.encodingTitle, PackImportCopy.encodingQuestion, PackImportCopy.alternativeFooter,
        PackImportCopy.countsHeader, PackImportCopy.rowsLabel, PackImportCopy.multilineLabel, PackImportCopy.failedLabel, PackImportCopy.count(37),
        PackImportCopy.encodingFooter, PackImportCopy.reviewEncodingAgain, PackImportCopy.unreadableSample,
        PackImportCopy.delimiterTitle, PackImportCopy.delimiterQuestion, PackImportCopy.delimiterFooter, PackImportCopy.delimiterLabel,
        PackImportCopy.encodingLabel,
        PackImportCopy.previewTitle, PackImportCopy.importCountLabel, PackImportCopy.skippedLabel, PackImportCopy.skippedLabel(percent: 57),
        PackImportCopy.kindLabel, PackImportCopy.modeName(.numbered), PackImportCopy.modeName(.phrases),
        PackImportCopy.fileTemplateLabel, PackImportCopy.showAll, PackImportCopy.ignoredColumns(37), PackImportCopy.firstRowsHeader(count: 37),
        PackImportCopy.allRowsTitle, PackImportCopy.allSkippedTitle,
        PackImportCopy.skippedHeader(count: 37), PackImportCopy.skippedFooter, PackImportCopy.duplicates(37, mode: .numbered),
        PackImportCopy.duplicates(37, mode: .phrases), PackImportCopy.sanitized(37), PackImportCopy.strayQuotes(37),
        PackImportCopy.manySkippedBanner(.file), PackImportCopy.manySkippedBanner(.paste),
        PackImportCopy.skipReasonsHeader, PackImportCopy.skipReasonCount(37), PackImportCopy.showAllSkipped,
        PackImportCopy.howToFix, PackImportCopy.importOnly(37), PackImportCopy.partialConfirmTitle(37),
        PackImportCopy.partialConfirmMessage(skipped: 41), PackImportCopy.partialConfirmAction(37), PackImportCopy.overlapHeader, PackImportCopy.overlapFooter,
        PackImportCopy.failureTitle(.file), PackImportCopy.failureTitle(.paste), PackImportCopy.headerExampleHeader,
        PackImportCopy.pickAnotherFile, PackImportCopy.backToPaste
    ]
    texts += PackImportCopy.headerExamples
    texts += PackImportCopy.guideColumns + PackImportCopy.guideMeta + PackImportCopy.guideCells.flatMap { $0 } + PackImportCopy.guideSave
    if let footer = PackImportCopy.startFooter { texts.append(footer) }   // 3-A 바닥 — xlsx판만(CSV판은 풋터 없음, 2026-10-07)
    texts += [PackEncodingReview.Encoding.utf8, .cp949].map(PackImportCopy.encodingName)
    texts += CSVDelimiter.allCases.map(PackImportCopy.delimiterName)
    texts += CSVDelimiter.allCases.flatMap {
        [PackImportCopy.delimiterFailureTitle($0), PackImportCopy.revertDelimiter(.init(failed: .comma, previous: $0))]
    }
    texts += [PackImportCopy.revertDelimiter(.init(failed: .comma, previous: nil)),
              PackImportCopy.revertDelimiterFooter(.file), PackImportCopy.revertDelimiterFooter(.paste)]
    texts += PackMetaField.allCases.map { PackImportCopy.sampleLine(.init(meta: $0, text: "예시 값")) }
    for selected in [PackEncodingReview.Encoding.utf8, .cp949] {
        for failed in [(0, 0), (37, 0), (0, 37)] {
            let shown = review(selected: selected, utf8Failed: failed.0, cp949Failed: failed.1)
            texts += [PackImportCopy.samplesHeader(shown), PackImportCopy.alternativeHeader(shown)]
            texts += [PackImportCopy.encodingStatus(shown), PackImportCopy.cp949Caution(shown)].compactMap { $0 }
        }
    }
    for kind in [PackImportSource.Kind.file, .paste] {
        let problems: [PackImportProblem] = failureTable.map { .structural($0.0) } + [.fileUnreadable]
        texts += problems.flatMap { [PackImportCopy.failureMessage($0, source: kind), PackImportCopy.failureFooter($0, source: kind)] }
    }
    texts += skipTable.flatMap { [PackImportCopy.skipReason($0.0), PackImportCopy.skipFix($0.0),
                                  PackImportCopy.skipTitle(SkippedRecord(record: 12, line: 40, reason: $0.0))] }
    let overlap = PackDraftOverlap(
        userSnippets: .init(source: .userSnippets, triggers: ["주소"], showsBeforeDraft: true),
        packs: [.init(source: .pack("a"), triggers: ["추석인사"], showsBeforeDraft: false)],
        builtIn: .init(source: .builtIn, triggers: ["회의실"], showsBeforeDraft: false))
    texts += PackImportCopy.overlapLines(overlap, summary: { _ in
        PackSummary(id: "a", name: "인사말 예시", mode: .phrases, itemCount: 3, titleFormat: nil, isEnabled: false, status: .off)
    }).flatMap { [$0.message] + $0.details }
    return texts
}

/// xlsx 중심판에서만 나오는 문구(1-e ③) — 엑셀 컨테이너·XML 거부(4-G 엑셀 행) · 4-D 시트 고르기 · 「n번째 행」 · 숨김 줄.
/// CSV 전용판은 xlsx를 받지 않으므로 이 문구에 닿지 않는다(AC-35 — `PackImportSession.acceptsWorkbookFiles`). `allScreenCopy`가 판을 보고 넣는다
var workbookOnlyCopy: [String] {
    let failures: [XLSXWorkbookFailure] = [
        .archive(.legacyOrProtectedWorkbook), .macroEnabled, .archive(.fileTooLarge), .archive(.partTooLarge), .tooManyRows, .noVisibleSheet,
        .textTooLong, .malformedXML, .archive(.notZip)
    ]
    var texts = failures.flatMap { failure -> [String] in
        let problem = PackImportProblem.structural(.workbook(failure))
        return [PackImportCopy.failureMessage(problem, source: .file), PackImportCopy.failureFooter(problem, source: .file)]
    }
    texts += [PackImportCopy.sheetTitle, PackImportCopy.sheetHeader, PackImportCopy.sheetFooter, PackImportCopy.reviewSheetAgain,
              PackImportCopy.chooseAnotherSheet, PackImportCopy.hiddenRows(37), PackImportCopy.hiddenColumns(37)]
    texts += [PackImportCopy.sheetRowCount(37), PackImportCopy.sheetRowCount(0)].compactMap { $0 }
    texts += [PackImportCopy.untitledSheetName(37), PackImportCopy.duplicateSheetName("인사", 37)]   // 4-D 목록 이름(게이트 준비 ⓐⓑ)
    texts += skipTable.flatMap { [PackImportCopy.skipTitle(SkippedRecord(row: 12, reason: $0.0)), PackImportCopy.skipFix(SkippedRecord(row: 12, reason: $0.0))] }
    return texts
}

/// 숫자 검사가 지우는 것 — 글자 방식 이름 · 시안 예시(007 · 1-2 · 1/2 → 1월 2일) · 표시 위치·개수(12번째·40번째·37·41·57%) ·
/// 편집기·파일 형식이 이미 사용자에게 보이는 **필드 상한**(단축어 10개·40자, 제목 60자, 본문 3,000자 — P-8 잠정, 번호 1~9999, #틀 1~8개).
/// 예산 한도(R2) 숫자는 여기에 없다 — 들어가면 검사에 걸린다.
/// 「1/2 → 1월 2일」은 xlsx 중심판 3-B 3절의 날짜 칸 예시다 — CSV판의 `007`·`1-2`와 같은 이유(숫자·날짜로 **바뀌는 모양**을 보여 주는 예시이지
/// 한도가 아니다). 두 판을 돌게 된 뒤(검증 G2) 허용했다 — 사장님 결정 2026-10-08. 예시를 통째로 두어 다른 자리의 `1/2`는 걸린다.
/// 「시트 37」·「인사 (37)」은 4-D 목록 이름의 **표시 위치**(목록 자리·구별 번호 — 「12번째」와 같은 종류)다.
/// 「사자성어 12번」(3-A 머리 설명 둘째 줄)은 그 줄을 지우면서 뺐다(사장님 실기 2026-10-08) — 다시 나오면 검사에 걸린다
private let stage4AllowedNumbers = ["UTF-8", "UTF-16", "CP949", "007", "1-2", "1/2 → 1월 2일", "12번째", "40번째", "37개", "37행",
                                    "37줄", "41개", "57%", "10개까지", "40자까지", "60자까지", "3,000자까지", "1~9999", "1~8개",
                                    "시트 37", "인사 (37)"]

/// 표시 개수 — 「외 n개」와 4-I 「같은 단축어 n개」
private let countPatterns = [#"외 \d+개"#, #"같은 단축어 \d+개"#]

@Suite("외부 채움글 1-c 4단계 — 문구 검사 (숫자)")
struct PackImportCopyLintTests {

    @Test("★ 숫자는 허용 목록뿐 — 예산 한도 숫자 0(8절 #3) — 두 판 모두(검증 G2)", arguments: PackCopySet.allCases)
    func onlyAllowedNumbers(_ set: PackCopySet) {
        for text in PackCopySet.$previewing.withValue(set, operation: { stage4Copy }) {
            var rest = countPatterns.reduce(text) { $0.replacingOccurrences(of: $1, with: "", options: .regularExpression) }
            for allowed in stage4AllowedNumbers { rest = rest.replacingOccurrences(of: allowed, with: "") }
            #expect(!rest.contains { $0.isNumber }, "\(text)")
        }
    }

    @Test("★ 1-e ③ — xlsx 중심판에서만 나오는 문구도 숫자는 허용 목록뿐")
    func workbookCopyOnlyAllowedNumbers() {
        #expect(workbookOnlyCopy.count > 30)
        for text in workbookOnlyCopy {
            var rest = text
            for allowed in stage4AllowedNumbers { rest = rest.replacingOccurrences(of: allowed, with: "") }
            #expect(!rest.contains { $0.isNumber }, "\(text)")
        }
    }

    @Test("필드 상한 문구는 PackLimits와 같은 값이다(상한을 바꾸면 문구도 따라온다)")
    func limitsFollowConstants() {
        #expect(PackImportCopy.skipFix(.tooManyTriggers).contains("\(PackLimits.triggersPerEntry)개"))
        #expect(PackImportCopy.skipFix(.triggerTooLong).contains("\(PackLimits.trigger.characters)자"))
        #expect(PackImportCopy.skipFix(.titleTooLong).contains("\(PackLimits.title.characters)자"))
        #expect(PackImportCopy.skipReason(.invalidNumber).contains("\(PackLimits.numberRange.upperBound)"))
        #expect(PackImportCopy.failureMessage(.structural(.metaValueCount(record: 1, line: 1)), source: .file)
                    .contains("1~\(PackLimits.templatePatterns)개"))
    }
}
