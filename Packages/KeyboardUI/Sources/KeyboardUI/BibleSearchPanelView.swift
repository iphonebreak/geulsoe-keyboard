import SwiftUI
import KeyboardCore
import TadakDomain

/// 성경 검색 패널(화면 2) — 자판 영역을 대체한다.
///
/// 설계: `docs/v1.1.0/design-reviews/v1.1.0-plan-v5.md` 2-3~2-7절
/// (원문은 4차 2-2~2-6절, 미리보기 창 근거는 `v1.1.0-round2-findings.md` C-3).
///
/// ```
/// [전체(137)] [창세기(13)] [출애굽기(30)] …        ← 책 필터만, 가로 스크롤
/// ────────────────────────────────────────────
/// 창 13:30  …그가 우리를 ⟦믿음⟧에서…              ← 맞은 자리 창 + 형광펜
/// 창 14:2   …⟦믿음⟧과 순종으로…
/// ```
///
/// ## ★ 검색어 칩이 없다 (사용자 지시 2026-09-21)
///
/// 원래 패널 맨 위에 `[믿음 ✕]` 칩이 있었다. 두 번에 걸쳐 없앴다.
///
/// 1. 칩이 **제 줄 하나를 통째로** 썼는데 그 줄에는 칩이 언제나 하나뿐이었다 → 필터 줄로 합쳤다
/// 2. 형광펜이 들어오자 칩 자체가 필요 없어졌다 → **없앴다**
///
/// > 「형광펜 기능 때문에 패널 안에서 칩은 안나와도 될거 같다 없애라」
///
/// 칩이 하던 *지금 무엇으로 찾고 있나*를 **형광펜이 구절 안에서 직접 보여 준다.**
/// 칩 본체 탭은 아래 「돌아가기」와 **같은 `onClose`**였으므로 중복이었고, 고유 기능인
/// ✕(친 글자 지우기)는 함께 없앴다 — 근거는
/// `docs/v1.1.0/design-reviews/bible-panel-query-chip-removal.md`.
///
/// **`query` 프로퍼티는 남는다** — 형광펜이 칠할 자리를 찾는 데 쓴다. 지우면 형광펜이 죽는다.
///
/// 세로 예산: 칩 줄 40pt를 없애 구절 목록이 **93 → 133pt**가 됐고, 칩이 빠지며 줄 높이를
/// 36 → 34pt로 되돌려 **135pt(2.5줄 → 3.75줄)** 가 됐다.
///
/// 클립보드·이모지 패널과 **같은 구조**다(`ClipboardPanelView` 선례) — 자판 자리를 차지하고
/// 아래에 「돌아가기」 막대가 있다. 총 높이 계약(`totalKeyboardHeight`)은 건드리지 않는다.
struct BibleSearchPanelView: View {

    let query: String
    let rows: [BibleSearchRow]
    /// 무엇을 그리나(`BibleSearchPanelContent`). 안내 판(단어 없음 2026-12-07·꺼짐 2026-12-08)이면 책 필터·결과 목록 없이
    /// 가운데에 안내 줄(`messageLines` — 단어 없음 한 줄, 꺼짐 두 줄)만 그린다 —
    /// 모양은 클립보드 판의 빈 상태와 같다(`ClipboardPanelView` 빈 상태: 위아래 Spacer, 14pt, 가운데 정렬, 글자 색 0.6).
    /// 아래 '돌아가기' 막대는 결과 판과 같다(같은 `onClose` — 도구 토글).
    var content: BibleSearchPanelContent = .results
    /// 판 위 줄 앞의 「처음 찾은 말 + 낱말들」(v1.6.0, PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md`).
    /// nil이면 책 칩만 — 낱말 칩 전의 판과 같다. 고르면 조립 지점이 `query`·`rows`를 그 낱말의 것으로 바꿔 끼운다
    var wordChips: BibleSearchWordChoices? = nil
    let theme: ResolvedTheme
    /// 구절 탭 — 조립 지점이 기존 `insertSnippet` 경로로 넣는다(꼬리 정합·학습 차단이 딸려 온다).
    let onRowTap: (BibleSearchRow) -> Void
    /// 낱말 칩 일(펼치기·접기, 고르기, VoiceOver 쓸기) — 판정(0.4초 거르기 포함)은 조립 지점이 한다(PDR 11절).
    /// 낱말이 바뀌면 책 고르기는 '전체'로 돌아간다(`BibleBookPick`)
    var onWordAction: (SearchWordAction) -> Void = { _ in }
    /// 「돌아가기」 — 패널만 닫고 **검색어는 남긴다**(왕복 설계 UX-1).
    /// 칩이 사라진 뒤로 패널을 닫는 **유일한 길**이다.
    let onClose: () -> Void

    /// 선택한 책. nil이면 「전체」. **패널이 스스로 들고 있는다** — 책을 바꾸는 것은
    /// 다시 스캔하는 일이 아니라 이미 받은 결과를 거르는 일이라 조립 지점까지 갈 이유가 없다
    /// (`EmojiGridView`의 카테고리 탭과 같은 선례).
    /// 고른 책과 그때의 낱말 번호를 함께 든다(`BibleBookPick`) — 낱말이 **실제로 바뀔 때만** '전체'로 돌아간다
    @State private var bookPick = BibleBookPick()

    private var filters: [BibleBookFilter] {
        BibleBookFilter.filters(for: rows.map(\.match))
    }

    /// 지금 탭에서 보일 행들. 「전체」면 그대로.
    private var visibleRows: [BibleSearchRow] {
        guard let book = effectiveBook else { return rows }
        return rows.filter { $0.match.book == book }
    }

    /// 고른 책이 결과에서 사라졌으면(검색어가 바뀌었다) 「전체」로 되돌린다.
    private var effectiveBook: Int? {
        guard let book = bookPick.shown(word: wordChips?.selectedIndex),
              rows.contains(where: { $0.match.book == book }) else { return nil }
        return book
    }

    var body: some View {
        GeometryReader { geometry in
            body(
                rowMinHeight: KeyboardMetrics.listRowMinHeight(panelWidth: geometry.size.width),
                // 백로그 21 — 창 길이를 패널 폭에서 낸다(넓은 아이패드에서 28자에서 끊기지 않게)
                previewFit: BibleVersePreview.Fit(panelWidth: Double(geometry.size.width))
            )
        }
    }

    private func body(rowMinHeight: CGFloat, previewFit: BibleVersePreview.Fit) -> some View {
        VStack(spacing: 4) {
            if let lines = content.messageLines {
                message(lines)
            } else {
                // 위 칸에는 목록 한 줄이 온전히 남는 높이까지만 준다(높이를 낮춘 키보드에서 펼쳐도 목록이 보인다)
                SearchPanelColumn(listReserve: LongRowWindow.topPadding + rowMinHeight) {
                    if let wordChips, wordChips.fold.isExpanded {
                        // 펼친 동안 구분선·책 칩은 숨고 낱말 칩이 여러 줄로 놓인다 — 판 높이는 그대로, 목록이 준다(PDR 11-2)
                        SearchWordExpandedChips(items: BibleSearchChipRow.items(wordChips), theme: theme, onAction: onWordAction)
                            .padding(.top, 4)
                    } else {
                        bookFilterBar
                    }
                    Divider().overlay(theme.backdropText.opacity(0.15))
                    VStack(spacing: 4) {
                        resultList(rowMinHeight: rowMinHeight, previewFit: previewFit)
                    }
                }
            }
            PanelBarButton(theme: theme, label: BibleSearchText.backToKeyboardLabel, action: onClose) {
                Text("돌아가기")
                    .font(.system(size: 14, weight: .medium))
            }
        }
        .padding(.horizontal, 4)
        .searchWordFoldAnimation(isExpanded: wordChips?.fold.isExpanded ?? false)
        // 낱말이 실제로 바뀌면(손가락 고르기·VoiceOver 쓸기) 고른 책을 지운다. 칩이 처음 끼어드는 것은 바뀐 것이 아니다
        .onChange(of: wordChips?.selectedIndex) { old, new in
            bookPick = bookPick.following(from: old, to: new)
        }
    }

    // MARK: - 안내 판 — 단어 없음 (2026-12-07)·꺼짐 (2026-12-08)

    /// 판 가운데 안내 — 클립보드 판의 빈 상태와 같은 모양이다(`ClipboardPanelView`). 줄 그리기는 클립보드 안내 판과 공용(`PanelMessageLines`, 2026-12-09).
    /// 판이 열릴 때 조립 지점이 같은 문장을 알림으로 읽어 준다(`BibleSearchPanelContent.announcement`).
    @ViewBuilder
    private func message(_ lines: [String]) -> some View {
        Spacer()
        PanelMessageLines(lines: lines, theme: theme)
        Spacer()
    }

    // MARK: - 책 필터 (가로 스크롤 — EmojiGridView 카테고리 바 선례)

    /// 줄 높이 **34pt**.
    ///
    /// 검색어 칩이 있던 동안은 36pt였다 — ✕ 탭 영역 32pt와 칩 캡슐이 34pt에서 빠듯해서
    /// 2pt를 더 줬었다. **칩이 사라져 그 이유가 없어졌으므로 되돌린다.**
    /// 책 칩은 13pt 글자 + 위아래 6pt = 약 27.5pt라 34pt 안에서 넉넉하다
    /// (칩이 오기 전에도 이 줄은 34pt였고 그때 잘리지 않았다).
    /// 되돌린 2pt는 그대로 구절 목록 몫이 된다.
    ///
    /// ## ★ VoiceOver — 줄 전체가 **하나의 조절 가능한 요소**다 (2026-09-21)
    ///
    /// 계획서(`v1.1.0-plan-v5.md:524`)가 *"한 칩씩 스와이프가 유일하면 **실패**"* 라고
    /// 못박은 항목이다. 고치기 전에는 대안 탐색이 **0건**이었다 — 가로 `ScrollView` 하나뿐이라
    /// VoiceOver 사용자가 구절 목록에 닿으려면 **책 칩을 전부 지나쳐야** 했다.
    /// 결과가 1,000건이면 책이 40~60개까지 생기므로, 목록에 닿는 데만 스와이프 수십 번이다.
    ///
    /// **셋 중 이것을 고른 이유.** 반론자2가 제시한 갈래는 로터 · 조절 가능한 요소 ·
    /// 칩마다 커스텀 동작 셋이었다. 로터와 커스텀 동작은 *옮겨 다니는 길*을 하나 더 얹을 뿐
    /// **칩 60개가 초점을 먹는 문제 자체는 그대로 둔다.** 조절 가능한 요소는 그 줄을
    /// **초점 하나로 줄인다** — 실제 해악이 그것이므로 이쪽을 골랐다.
    /// 덤으로 `UISegmentedControl`이 쓰는 것과 **같은 관례**라 사용자가 이미 아는 제스처다.
    ///
    /// **맞바꾼 것을 밝혀 둔다:** 칩 하나하나가 더는 초점을 받지 않으므로 **먼 책을 곧바로
    /// 고를 수 없다.** 그래서 「전체 보기」를 커스텀 동작으로 따로 둬 되돌아가는 길은 한 번에
    /// 끝나게 했다. 칩 라벨이 읽어 주던 내용(책 이름 + 건수)은 **값 문자열로 그대로 옮겼고**,
    /// 개수 표기는 배지·칩과 같은 `BibleCountText` 규칙을 쓴다.
    ///
    /// ★ **실제 낭독·이동은 확인하지 못했다** — 실기·시뮬레이터가 금지된 작업이었다.
    /// 이동 규칙과 값 문자열만 순수 함수로 내려(`BibleBookFilter.neighbor`·`spokenValue`)
    /// 테스트로 잠갔다.
    ///
    /// ★ v1.6.0 — 줄 내용과 이 VoiceOver 수식은 `BibleSearchChipRow`로 옮겼다(낱말 칩 묶음 '찾을 말'이 앞에 붙는다).
    /// 낱말 칩이 없으면 책 칩만 그리는 같은 그림이다(`BibleSearchChipRowTests`).
    private var bookFilterBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                BibleSearchChipRow(
                    wordChips: wordChips, filters: filters, selectedBook: effectiveBook, theme: theme,
                    onWordAction: onWordAction,
                    onSelectBook: { book, input in
                        // 펼침·접힘이 바뀐 뒤 0.4초 안의 손가락 누름은 버린다(PDR 11-5). VoiceOver 동작은 거르지 않는다
                        guard SearchWordFold.accepts(input, fold: wordChips?.fold, at: ProcessInfo.processInfo.systemUptime) else { return }
                        bookPick = BibleBookPick(book: book, word: wordChips?.selectedIndex)
                    }
                )
                .padding(.horizontal, 2)
                .optsOutOfScrollToTop()
            }
            // 고른 책이 화면 밖에 있으면 보이지 않는다 — 위/아래 스와이프로 바뀔 때 특히.
            // (`filter.id`는 `book ?? 0`이고 실제 책 번호는 1~66이라 0이 「전체」다.)
            // 낱말을 바꿨으면(접힌 채 VoiceOver로 쓸었을 때) 줄 맨 앞의 접힌 칩을 보인다 — '전체' 칩 쪽으로 밀지 않는다(PDR 11-6)
            .onChange(of: scrollKey) { old, new in
                withAnimation(.easeOut(duration: 0.2)) {
                    if old.word != new.word {
                        proxy.scrollTo(SearchWordFoldedChip.scrollID, anchor: .leading)
                    } else {
                        proxy.scrollTo(new.book ?? 0, anchor: .center)
                    }
                }
            }
            // 펼친 칸을 접으면 이 줄이 새로 만들어져 맨 앞에서 시작한다 — 책이 골라져 있으면 움직임 없이 그 책을 보인다(PDR 11-6)
            .onAppear {
                if let book = effectiveBook { proxy.scrollTo(book, anchor: .center) }
            }
        }
        .frame(height: 34)
        .padding(.top, 4)
    }

    /// 위 줄을 어디로 스크롤하나 — 고른 낱말(칩이 없으면 nil)과 고른 책
    private struct ScrollKey: Equatable {
        let word: Int?
        let book: Int?
    }

    private var scrollKey: ScrollKey { ScrollKey(word: wordChips?.selectedIndex, book: effectiveBook) }

    /// 목록 id — 책이나 낱말을 바꾸면 목록을 새로 만들어 맨 위부터 보인다. 낱말 칩이 없으면 책만 본다(낱말 칩 전과 같은 값)
    static func listID(word: Int?, book: Int?) -> String {
        guard let word else { return "\(book ?? -1)" }
        return "\(word)-\(book ?? -1)"
    }

    /// 필터 칩의 글자.
    ///
    /// ## ★ 상한에 걸리면 괄호를 벗긴다 (2026-09-21)
    ///
    /// 「사람」은 실제 4,253건인데 검색이 1,000개까지만 들고 온다. 그때 `전체(1000)`이라고 쓰면
    /// **「전체」라고 하면서 3,253건을 조용히 빼는** 말이 된다. 배지는 같은 상황에서 이미
    /// `999+`를 그리고 있었다 — 둘이 다른 말을 하고 있었다.
    ///
    /// 괄호는 **정확한 수**를 뜻하게 두고, 상한에 걸리면 `전체 999+`처럼 괄호를 벗긴다.
    /// 모양이 달라지는 것 자체가 「이 수는 정확하지 않다」는 신호다.
    ///
    /// 책 칩(「아가(54)」)은 그대로다 — 상한 안에서 센 수이지만 「전체 999+」가 곁에서
    /// **이 목록은 잘렸다**고 말해 주므로 오해를 부르지 않는다.
    static func chipLabel(_ filter: BibleBookFilter) -> String {
        BibleCountText.isCapped(filter.count)
            ? "\(filter.name) \(BibleCountText.label(filter.count))"
            : "\(filter.name)(\(filter.count))"
    }

    // MARK: - 형광펜 (사용자 지시 2026-09-21)

    /// 검색어가 **행 배경 위에 얹히는** 불투명도.
    ///
    /// ## 8개 팔레트를 계산했다 — **CIEDE2000으로** (2026-09-21 정정)
    ///
    /// 형광펜은 `accent`를 행 배경(`characterKey`) 위에 얹은 것이고, 글자는 `keyText` 그대로다.
    /// `Themes.json`의 hex를 직접 읽어 잰다(앱 미실행).
    ///
    /// **★ 처음에는 CIE76으로 재고 「8개 전부 뚜렷(10 이상)」이라고 적었다. CIEDE2000에서는 거짓이었다** —
    /// 미드나이트/라이트가 **ΔE76 12.5 인데 ΔE2000 8.7**로 문턱 아래였다(반론자1 A-3).
    /// CIE76은 청록~파랑에서 색차를 **과대평가**하는 옛 식이고 미드나이트 accent가 정확히 그 영역이다.
    /// 사장님과 내가 **같은 옛 식**을 써서 둘이 일치했던 것이다.
    ///
    /// 그래서 라이트를 **0.30 → 0.38**로 올렸다. 두 지표를 **함께** 만족하는 값이다.
    ///
    /// 아래 표는 **실기 실측**이다(2026-09-27 갱신, v1.2.0 ⑩-2) — iPhone 15 Pro에서
    /// `testHighlightAcrossThemes` 캡처 8장의 픽셀을 직접 읽었다(`docs/v1.1.0/release/verify-v110-8combo-final.md` 2절).
    /// 설계 때 계산한 표와는 최대 대비 0.05 · ΔE2000 0.14 차이였다(괄호가 그때 계산값).
    ///
    /// | 테마 | 모드 | 글자 대비 | ΔE2000 |
    /// |---|---|---:|---:|
    /// | 시스템 | light | 12.53:1 (12.58) | 21.65 (21.6) |
    /// | 시스템 | dark | **4.74:1** (4.74) | 19.91 (19.9) |
    /// | 퓨어 라이트 | light | 10.16:1 (10.19) | 21.65 (21.6) |
    /// | 퓨어 라이트 | dark | 8.84:1 (8.86) | 23.75 (23.7) |
    /// | 퓨어 다크 | light | 5.75:1 (5.74) | 18.83 (18.7) |
    /// | 퓨어 다크 | dark | 5.80:1 (5.76) | 21.50 (21.4) |
    /// | 미드나이트 | light | 4.86:1 (4.84) | **10.96** (11.1) |
    /// | 미드나이트 | dark | 5.04:1 (5.05) | 15.71 (15.6) |
    ///
    /// **최저 글자 대비 4.74:1**(WCAG AA 본문 4.5 통과) · **최저 ΔE2000 10.96**(문턱 10 통과, 여유 +0.96).
    /// 미드나이트/라이트가 계산값보다 0.14 낮은 것은 G채널 합성이 정확히 93.5라 iOS가 93으로 내렸기 때문이다
    /// (계산은 94로 올렸다). 더 올리면 글자 대비가 먼저 깨진다 — 0.42에서 4.62, 0.46에서 **4.41로 AA 미달**이다.
    ///
    /// ## 합성 공간 — 확인함 (sRGB)
    ///
    /// SwiftUI의 `opacity`가 **sRGB(감마) 공간**에서 섞이는지 **선형 공간**에서 섞이는지에 따라
    /// 숫자가 달라진다 — 설계 때는 sRGB를 **가정**만 했고 픽셀로 확인한 사람이 없었다(반론자1 A-3).
    /// 위 실측 캡처 8장에서 **sRGB 단순 알파 합성값이 실측과 최대 1/255 오차로 일치했다**(8조합 전부).
    /// 선형 공간이었다면 형광펜이 뚜렷이 더 밝게 나와 일부 조합이 AA를 못 넘었을 것이다 — 그런 조합은 없다.
    ///
    /// ★ **고정 노란색은 쓰지 않았다.** 어두운 팔레트(미드나이트 `characterKey` #303462) 위의
    /// 노랑은 글자색 `keyText`와 대비가 무너진다. 테마의 `accent`를 쓰면 팔레트가 스스로 보증한다.
    ///
    /// 채움글 찾기 판의 줄도 이 색을 쓴다(v1.6.0).
    static func highlightColor(_ theme: ResolvedTheme) -> Color { theme.accent.opacity(theme.isDark ? 0.45 : 0.38) }

    /// 미리보기 줄에서 검색어 글자에만 배경을 깐다.
    ///
    /// **탐색은 `KeyboardCore.BibleVersePreview.highlightRanges`가 한다** — 뷰에 탐색 로직을 두면
    /// 테스트가 뷰에 묶인다. 여기서는 받은 구간에 색만 입힌다.
    ///
    /// 검색어가 창에 없으면 구간이 비어 **아무 것도 칠하지 않는다**(방어).
    /// 참조(「고전 13:4」)는 별도 `Text`라 애초에 대상이 아니다.
    private func highlighted(_ preview: String) -> AttributedString {
        var attributed = AttributedString(preview)
        for range in BibleVersePreview.highlightRanges(of: query, in: preview) {
            guard let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed)
            else { continue }
            attributed[lower..<upper].backgroundColor = Self.highlightColor(theme)
        }
        return attributed
    }

    // MARK: - 결과

    @ViewBuilder
    private func resultList(rowMinHeight: CGFloat, previewFit: BibleVersePreview.Fit) -> some View {
        if visibleRows.isEmpty {
            Spacer()
            Text("결과가 없어요.")
                .font(.system(size: 14))
                .foregroundStyle(theme.backdropText(.notice))
            Spacer()
        } else {
            // 줄을 지나가도 쌓이지 않게 화면 근처의 줄만 살려 둔다
            LongRowList(items: visibleRows, id: \.id) { row in
                resultRow(row, minHeight: rowMinHeight, previewFit: previewFit)
            }
            // 책을 바꾸면 스크롤을 맨 위로 — 목록을 새로 만든다 (EmojiGridView와 같은 수법)
            .id(Self.listID(word: wordChips?.selectedIndex, book: effectiveBook))
        }
    }

    private func resultRow(_ row: BibleSearchRow, minHeight: CGFloat, previewFit: BibleVersePreview.Fit) -> some View {
        // 「전체」 탭에서만 책 이름을 붙인다 (UX-2)
        let reference = row.reference(includingBook: effectiveBook == nil)
        // ★ 머리부터 자르지 않는다 — 「사랑」 결과의 68%는 앞 12자 안에 검색어가 없다(findings C-3)
        let preview = BibleVersePreview.window(of: row.text, matching: query, fit: previewFit)
        return Button {
            onRowTap(row)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(reference)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.keyText.opacity(0.7))
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(highlighted(preview))
                    .font(.system(size: 14))
                    .foregroundStyle(theme.keyText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(row.reference(includingBook: true)), \(preview)")
        .background(theme.characterKey, in: RoundedRectangle(cornerRadius: theme.keyCornerRadius))
    }
}

/// 구절 판에서 고른 책과 **고를 때의 낱말 번호**(낱말 칩 접기 고치기, 2026-12-22).
///
/// - 낱말이 실제로 바뀌면(번호가 있다가 다른 번호로) 고른 책을 지운다 — 처음 낱말로 돌아와도 예전 책이 되살아나지 않는다.
/// - 칩이 처음 끼어들거나(nil → 번호) 빠지는 것(번호 → nil)은 바뀐 것이 아니다 — 칩이 늦게 와도 먼저 고른 책을 지킨다(채움글 판의 종류와 같다).
/// - 0.4초에 걸러진 누름은 번호를 바꾸지 않으므로 책을 지우지 않는다.
/// - 번호가 바뀐 그 그림(지우기 전)에서는 고를 때의 번호와 달라 책을 보이지 않는다 — 새 목록이 옛 책으로 한 순간 걸러지지 않는다.
struct BibleBookPick: Equatable {

    /// 고른 책. nil이면 '전체'
    var book: Int?
    /// 고를 때의 낱말 번호. 낱말 칩이 오기 전에 골랐으면 nil — 칩이 끼면 그 번호를 받는다
    var word: Int?

    /// 지금 낱말 번호에서 보일 책
    func shown(word current: Int?) -> Int? {
        guard word == nil || word == current else { return nil }
        return book
    }

    /// 낱말 번호가 `old`에서 `new`로 갔을 때
    func following(from old: Int?, to new: Int?) -> BibleBookPick {
        guard let old, let new else { return BibleBookPick(book: book, word: new) }
        return old == new ? self : BibleBookPick(book: nil, word: new)
    }
}
