import Accessibility
import SwiftUI
import KeyboardCore
import TadakDomain

/// 이모지 고르는 패널(v1.5.0, PDR `docs/v1.5.0/design-reviews/emoji-chip-alternatives.md`) — 이모지 칩을 길게(450ms) 눌러
/// **무장하는 순간** 자판 자리를 대신한다(채움글 후보 패널 U7과 같은 손동작·같은 자리).
///
/// ```
/// '자동차' 이모지 5개                       ← 머리줄 — 치던 단어
/// 🚗 🚕 🚘 🛻 🛞                            ← 격자(이모지 자판과 같은 칸·같은 열 수 식), 첫 칸 = 칩에 보이던 이모지
/// [            돌아가기            ]       ← 접근성 「자판으로 돌아가기」(다른 패널과 같은 이름)
/// ```
///
/// - 칸 탭은 조립 지점으로 보낼 뿐이다 — 꼬리 정합·넣기·패널 닫기는 조립 지점이 칩 탭과 같은 `replaceCurrentWord`로 한다.
/// - 칸 VoiceOver 이름은 이모지 자판 칸과 같다(따로 달지 않는다 — 시스템이 이모지 이름을 읽는다).
/// - VoiceOver: 열리면 화면 변경을 알리고 첫 칸으로 포커스를 옮긴다. 두 손가락 문지르기(escape)로도 닫힌다(U7 선례).
struct EmojiAlternativesPanelView: View {

    let panel: EmojiAlternativesPanel
    let theme: ResolvedTheme
    let onCellTap: (String) -> Void
    /// 「돌아가기」 — 패널만 닫는다(칩은 그대로)
    let onClose: () -> Void

    @AccessibilityFocusState private var focusedCell: Int?

    nonisolated static func header(for panel: EmojiAlternativesPanel) -> String {
        EmojiAlternativesText.panelHeader(word: panel.sourceWord, count: panel.emojis.count)
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(Self.header(for: panel))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.backdropText(.panelHeader))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                .padding(.horizontal, 2)
                .padding(.top, 2)
                .accessibilityAddTraits(.isHeader)
            // 열 수·글리프 크기는 이모지 자판과 같은 식 — 실제 폭에서 낸다(아이폰 8열, idiom 분기 없음)
            GeometryReader { geometry in
                let columns = EmojiGridView.columnCount(forWidth: geometry.size.width)
                let glyph = EmojiGridView.glyphSize(forWidth: geometry.size.width, columns: columns)
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: EmojiGridView.cellSpacing), count: columns),
                        spacing: EmojiGridView.cellSpacing
                    ) {
                        // 묶음은 중복이 없지만(`EmojiCuration.candidates`) 칸 정체성은 자리로 둔다 — 같은 글자가 와도 겹치지 않게
                        ForEach(Array(panel.emojis.enumerated()), id: \.offset) { index, emoji in
                            Button {
                                onCellTap(emoji)
                            } label: {
                                Text(emoji)
                                    .font(.system(size: glyph))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 3)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityFocused($focusedCell, equals: index)
                        }
                    }
                    .padding(.top, 2)
                    .optsOutOfScrollToTop()
                }
            }
            PanelBarButton(theme: theme, label: BibleSearchText.backToKeyboardLabel, action: onClose) {
                Text("돌아가기")
                    .font(.system(size: 14, weight: .medium))
            }
        }
        .padding(.horizontal, 4)
        .accessibilityAction(.escape, onClose)
        .onAppear {
            // 자판 → 패널: 화면 변경 알림 뒤 한 차례 미뤄 첫 칸으로 — 나타나는 그 순간엔 칸이 아직 접근성 트리에 없다(U7 선례)
            AccessibilityNotification.ScreenChanged().post()
            Task { @MainActor in focusedCell = 0 }
        }
    }
}

/// 이모지 칩 표면(v1.5.0) — 단어 칩 `Button`과 같은 글자·여백에 「+n」(이모지만 있는 칩, 결정 1)과 눌림·무장 표시를 더한다.
///
/// ★ 누르는 도중 구조 불변 — 「+n」은 글자 `Text` **한 노드의 내용**이고(0이면 빈 글자), 눌림은 글자 투명도,
///   무장은 **늘 붙어 있는** 점선 오버레이의 투명도만 바꾼다(채움글 칩 `SnippetChipFace`와 같은 규칙).
struct EmojiWordChipFace: View {

    let candidate: WordSuggestionCandidate
    let theme: ResolvedTheme
    let padding: CGFloat
    var isPressed = false
    var isArmed = false

    /// 칩 글자 뒤 「+n」 — 이모지만 있는 칩이고 다른 후보가 있을 때만. 혼합 칩은 이미 길어 붙이지 않는다(결정 1)
    nonisolated static func badge(for candidate: WordSuggestionCandidate) -> String {
        guard candidate.isEmojiOnly else { return "" }
        let badge = EmojiAlternativesText.badge(alternativeCount: candidate.alternativeCount)
        return badge.isEmpty ? "" : " " + badge
    }

    /// 글자 `Text` 한 노드 — 넣을 글자 17pt + 「 +n」 12pt 굵게·보조색(채움글 칩 「+n」과 같은 꼴)
    static func title(_ candidate: WordSuggestionCandidate, theme: ResolvedTheme) -> Text {
        let badgeText = Text(badge(for: candidate))
            .font(.system(size: 12, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(theme.backdropText(.moreCount))
        return Text("\(candidate.insertionText)\(badgeText)")
    }

    var body: some View {
        Self.title(candidate, theme: theme)
            .font(.system(size: 17))
            .foregroundStyle(theme.backdropText)
            .lineLimit(1)
            .minimumScaleFactor(KeyboardMetrics.wordChipMinimumScale)
            .padding(.horizontal, padding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            // 눌림 — `.plain` 버튼이 누를 때 흐려지는 것과 같은 뜻
            .opacity(isPressed ? 0.6 : 1)
            // 무장 — 칩 안쪽 점선. **항상 붙어 있고 투명도만** 바뀐다(넣고 빼면 진행 중인 터치가 끊긴다). 색은 배경 위 글자색
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(theme.backdropText.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    .padding(2)
                    .opacity(isArmed ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }
}
