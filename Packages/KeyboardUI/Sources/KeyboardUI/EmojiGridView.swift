import SwiftUI

/// 이모지 그리드 — 자판 영역을 대체한다 (툴바 이모지 도구, PDR toolbar-tools).
///
/// 상단 카테고리 바는 **탭 전환**이다 — 선택한 카테고리의 그리드만 그린다.
/// (이전의 한 스크롤 안 섹션 점프(`scrollTo`)는 LazyVStack에 아직 실체화되지 않은 섹션 id를
/// 찾지 못해 실기에서 반응이 없었다 — 2026-09-02 사용자 피드백. 탭 방식은 결정적이고
/// 한 번에 그리는 셀도 한 카테고리(≤300)로 줄어 메모리에도 유리하다.)
/// 순서: (추천) → 최근 사용 → 자주 쓰는 → 유니코드 블록별 카테고리(`EmojiCatalog`).
/// 추천은 도구 줄 이모지 배지로 열었을 때만 맨 앞에 있고 처음부터 고른 채다(v1.5.0, PDR `emoji-tool-badge.md`).
/// 최근 사용은 조립 지점이 **키보드 전용 컨테이너**에서 읽어 넣는다(v1.2.0 ⑤, PDR `emoji-recent-persist.md`).
///
/// ★ 「최근 사용」 탭은 **비어 있어도 보인다**(PDR 5-1절, 반론자2) — 예전에는 비면 탭 자체가 사라져
/// 「버그로 사라졌나」와 「원래 비었다」를 구분할 수 없었다. 첫 표시는 그대로 **비어 있으면 자주 쓰는**이다
/// (빈 화면으로 열지 않는다). 사용자가 빈 최근 탭을 누르면 이유를 한 줄로 말한다.
struct EmojiGridView: View {

    /// 도구 줄 이모지 배지로 열었을 때의 추천(v1.5.0, PDR `emoji-tool-badge.md`) — 조립 지점이 **열 때 한 번** 넣는다.
    /// 비어 있으면 '추천' 탭이 없다(평소 이모지 도구로 연 판). 판이 열린 동안 바뀌지 않는다
    let recommendedEmojis: [String]
    let recentEmojis: [String]
    /// 설정 「최근 사용 이모지 기억」 — 꺼져 있으면 빈 이유가 다르다
    let recentEmojisEnabled: Bool
    let theme: ResolvedTheme
    let onEmojiTap: (String) -> Void
    let onBackspace: () -> Void
    let onClose: () -> Void

    nonisolated static let recommendedID = "recommended"
    nonisolated static let recentID = "recent"
    nonisolated static let frequentID = "frequent"
    /// 추천 탭 아이콘 — 분류 아이콘(`EmojiCatalog`)·최근·자주 쓰는과 겹치지 않는다
    nonisolated static let recommendedSymbol = "sparkles"

    /// 분류 탭 앞부분 — 추천이 있으면 맨 앞이다. 최근 사용은 비어 있어도 있다(아래 ★).
    /// 탭 바(`categoryBar`)가 이 순서 그대로 그린다 — 시험이 지키는 식과 화면이 갈리지 않게
    nonisolated static func leadingTabIDs(hasRecommended: Bool) -> [String] {
        hasRecommended ? [recommendedID, recentID, frequentID] : [recentID, frequentID]
    }

    /// 앞부분 탭의 아이콘과 이름(VoiceOver) — 유니코드 분류 탭은 `EmojiCatalog`가 정한다
    nonisolated static func leadingTab(_ id: String) -> (symbol: String, label: String) {
        switch id {
        case recommendedID: (recommendedSymbol, "추천")
        case recentID: ("clock", "최근 사용")
        default: ("star", "자주 쓰는")
        }
    }

    /// 처음 고른 탭 — 배지로 열었으면 추천, 아니면 최근 사용(있을 때) 또는 자주 쓰는
    nonisolated static func initialTabID(hasRecommended: Bool, hasRecent: Bool) -> String {
        if hasRecommended { return recommendedID }
        return hasRecent ? recentID : frequentID
    }

    /// 지금 보일 탭 — 사용자가 고른 탭이 우선이다(비어 있어도 그대로, 빈 이유를 안내한다).
    /// 다만 추천 탭은 판이 열린 채 게이트가 닫혀 목록을 거두면 탭 자체가 사라지므로, 그때는 고른 것을 무시하고 처음 규칙으로 간다
    nonisolated static func effectiveTabID(selected: String?, hasRecommended: Bool, hasRecent: Bool) -> String {
        if let selected, selected != recommendedID || hasRecommended { return selected }
        return initialTabID(hasRecommended: hasRecommended, hasRecent: hasRecent)
    }

    // MARK: - 적응형 열 수 (PDR ipad-support)

    /// 셀 하나의 목표 폭. 이보다 넓어지면 열을 늘린다 — 아이패드에서 8열 고정이면 셀이 104pt까지
    /// 벌어져 27pt 이모지가 점점이 흩어졌다 (QA BLOCK-1).
    private static let targetCellWidth: CGFloat = 64
    /// 열 수 하한. 아이폰 폭 범위(320~440pt)는 전부 이 하한에 걸려 **8열 그대로**다 — 회귀 없음.
    private static let minimumColumns = 8
    /// 이모지 글리프는 셀 폭에 비례하되 아이폰의 27pt를 하한으로 둔다.
    private static let glyphRange: ClosedRange<CGFloat> = 27...40
    private static let glyphRatio: CGFloat = 0.55
    static let cellSpacing: CGFloat = 2

    static func columnCount(forWidth width: CGFloat) -> Int {
        max(minimumColumns, Int(width / targetCellWidth))
    }

    static func cellWidth(forWidth width: CGFloat, columns: Int) -> CGFloat {
        guard columns > 0 else { return 0 }
        // 등장 첫 패스의 폭 0에서 음수가 나오지 않게 (KeyboardLayoutView.rowView 주석 참조)
        return max(0, width - cellSpacing * CGFloat(columns - 1)) / CGFloat(columns)
    }

    static func glyphSize(forWidth width: CGFloat, columns: Int) -> CGFloat {
        let cell = cellWidth(forWidth: width, columns: columns)
        return min(max(cell * glyphRatio, glyphRange.lowerBound), glyphRange.upperBound)
    }

    // MARK: - 카테고리 탭 (REQ-6)

    /// **아이폰 이모지 셀 폭의 천장.** 아이폰은 항상 8열이고 가장 넓은 기기(440pt)에서도
    /// 셀이 52.5pt다. 아이패드는 12열에서 65.5pt다 — 56pt가 둘을 가른다.
    /// 이 값을 넘을 때만 카테고리 탭을 셀에 비례시킨다 → **아이폰은 38 × 28 · 아이콘 14pt 그대로다.**
    private static let phoneCellWidthCeiling: CGFloat = 56

    /// 카테고리 탭 치수 — 셀 폭에서 낸다.
    ///
    /// 상수(38 × 28 · 아이콘 14)일 때 아이패드에서는 66.5pt 이모지 위에 28pt짜리 아이콘이 놓여
    /// **카테고리만 아이폰 크기 그대로**였고, 터치 영역도 HIG 44pt에 못 미쳤다
    /// (검증자 실측 REQ-6). 가로에서는 10개가 화면 폭의 33%에만 몰려 있었다.
    static func categoryMetrics(cellWidth cell: CGFloat) -> (width: CGFloat, height: CGFloat, icon: CGFloat) {
        guard cell > phoneCellWidthCeiling else { return (38, 28, 14) }
        return (cell * 0.85, cell * 0.70, cell * 0.30)
    }

    /// 선택 카테고리 id. 첫 표시는 최근 사용(있으면) 또는 자주 쓰는.
    @State private var selectedID: String?

    private var effectiveID: String {
        // 사용자가 고른 탭은 비어 있어도 그대로 — 빈 이유를 안내한다. 처음 열 때만 비었으면 자주 쓰는
        Self.effectiveTabID(
            selected: selectedID, hasRecommended: !recommendedEmojis.isEmpty, hasRecent: !recentEmojis.isEmpty)
    }

    /// 빈 최근 탭의 안내 — 꺼져 있을 때와 아직 없을 때를 가른다.
    /// 저장이 전체 접근과 무관하므로(전용 컨테이너) 권한 문구는 없다 — 실기 확인에서 후퇴안으로 가면
    /// 그때 「전체 접근이 꺼져 있어 일시적으로만 유지돼요」 갈래를 더한다(PDR 5-1절).
    private var emptyRecentMessage: String {
        recentEmojisEnabled
            ? "아직 최근 사용 이모지가 없어요.\n이모지를 누르면 여기에 모여요."
            : "최근 사용 이모지 기억이 꺼져 있어요.\n글쇠 앱 > 툴바에서 켤 수 있어요."
    }

    private var currentEmojis: [String] {
        switch effectiveID {
        case Self.recommendedID: recommendedEmojis
        case Self.recentID: recentEmojis
        case Self.frequentID: EmojiCatalog.frequent
        default: EmojiCatalog.categories.first { $0.id == effectiveID }?.emojis ?? EmojiCatalog.frequent
        }
    }

    var body: some View {
        // 카테고리 탭 크기도 폭에서 나오므로 그리드 GeometryReader보다 **바깥에서** 폭을 한 번 읽는다
        // (카테고리 바는 그리드의 형제라 안쪽 GeometryReader의 값을 볼 수 없다)
        GeometryReader { outer in
            let outerColumns = Self.columnCount(forWidth: outer.size.width)
            let outerCell = Self.cellWidth(forWidth: outer.size.width, columns: outerColumns)
            body(cellWidth: outerCell)
        }
    }

    private func body(cellWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            categoryBar(cellWidth: cellWidth)
            // 열 수·글리프 크기는 **실제 폭에서** 나온다 — idiom 분기 없이 아이패드·Split View·
            // 회전에 그대로 따라간다 (KeyboardUI는 UIKit idiom을 모른다, 의존성 규칙)
            GeometryReader { geometry in
                let columns = Self.columnCount(forWidth: geometry.size.width)
                let glyph = Self.glyphSize(forWidth: geometry.size.width, columns: columns)
                if effectiveID == Self.recentID, recentEmojis.isEmpty {
                    Text(emptyRecentMessage)
                        .font(.system(size: 14))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.backdropText(.notice))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: Self.cellSpacing),
                                           count: columns),
                            spacing: Self.cellSpacing
                        ) {
                            ForEach(currentEmojis, id: \.self) { emoji in
                                Button {
                                    onEmojiTap(emoji)
                                } label: {
                                    Text(emoji)
                                        .font(.system(size: glyph))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 2)
                        .optsOutOfScrollToTop()
                    }
                    // 카테고리를 바꾸면 스크롤을 맨 위로 — 새 ScrollView 인스턴스
                    .id(effectiveID)
                }
            }

            HStack(spacing: 8) {
                PanelBarButton(theme: theme, label: "자판으로 돌아가기", action: onClose) {
                    Text("돌아가기")
                        .font(.system(size: 14, weight: .medium))
                }
                PanelBarButton(theme: theme, label: "지우기", width: .fixed(72), action: onBackspace) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 15))
                }
            }
        }
        .padding(.horizontal, 4)
    }

    /// 카테고리 탭 바 — 배경 없이 아이콘만, 선택은 진하게 + 밑줄 (사용자 요청: 버튼 뒷배경 제거).
    /// 크기는 이모지 셀 폭에서 나온다 (REQ-6) — 아이폰은 하한에 걸려 그대로다.
    private func categoryBar(cellWidth: CGFloat) -> some View {
        let metrics = Self.categoryMetrics(cellWidth: cellWidth)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                // 추천은 배지로 열었을 때만 맨 앞 — 판이 열린 동안 값이 바뀌지 않아 탭이 생겼다 사라지지 않는다.
                // 최근 사용은 비어 있어도 보인다 — 위 타입 주석 ★
                ForEach(Self.leadingTabIDs(hasRecommended: !recommendedEmojis.isEmpty), id: \.self) { id in
                    let tab = Self.leadingTab(id)
                    categoryButton(id: id, symbol: tab.symbol, label: tab.label, metrics: metrics)
                }
                ForEach(EmojiCatalog.categories) { category in
                    categoryButton(id: category.id, symbol: category.symbol,
                                   label: category.name, metrics: metrics)
                }
            }
            .padding(.horizontal, 2)
            .optsOutOfScrollToTop()
        }
        .frame(height: metrics.height + 2)
    }

    private func categoryButton(
        id: String, symbol: String, label: String,
        metrics: (width: CGFloat, height: CGFloat, icon: CGFloat)
    ) -> some View {
        let selected = effectiveID == id
        return Button {
            selectedID = id
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: metrics.icon, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? theme.backdropText : theme.backdropText(.unselectedCategory))
                // 배경을 안 칠하면 강조색이 iOS 판에 묻힌다(미드나이트가 밝은 판에서 2.3) — 아이콘과 같은 색으로 긋는다
                Capsule()
                    .fill(selected ? (theme.paintsBackground ? theme.accent : theme.backdropText) : .clear)
                    .frame(width: metrics.icon + 2, height: 2)
            }
            .frame(width: metrics.width, height: metrics.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// 패널 하단 바 버튼(돌아가기·지우기·모두 지우기) — **버튼 표면 전체가 터치 영역**이다.
/// `.plain` 스타일은 라벨의 불투명 픽셀만 히트 테스트해 글자만 눌리는 문제가 있었다
/// (2026-09-02 사용자 피드백) — `contentShape`로 표면 전체를 잡는다.
struct PanelBarButton<Label: View>: View {

    enum Width {
        /// 남은 폭을 채운다
        case fill
        /// 고정 폭
        case fixed(CGFloat)
        /// 내용 폭 + 여백
        case hug
    }

    let theme: ResolvedTheme
    let label: String
    var width: Width = .fill
    let action: () -> Void
    @ViewBuilder let content: () -> Label

    var body: some View {
        Button(action: action) {
            sized(content().foregroundStyle(theme.keyText))
                .padding(.vertical, 9)
                .frame(minHeight: 36)
                .background(theme.functionKey, in: RoundedRectangle(cornerRadius: theme.keyCornerRadius))
                .contentShape(RoundedRectangle(cornerRadius: theme.keyCornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func sized(_ view: some View) -> some View {
        switch width {
        case .fill: view.frame(maxWidth: .infinity)
        case .fixed(let value): view.frame(width: value)
        case .hug: view.padding(.horizontal, 14)
        }
    }
}
