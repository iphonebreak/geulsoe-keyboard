import SwiftUI

/// 판 위 줄의 칩 하나 — 구절 찾기 판(낱말·책)과 채움글 찾기 판(낱말·종류·묶음)이 **같이 쓰는** 모양(v1.6.0, 2026-12-22).
///
/// 전에는 같은 모양을 두 벌(`BibleSearchChipRow.bookButton`·`SnippetSearchFilterChips.chip`, 낱말 칩은 셋째) 썼다.
/// 그림은 그때와 같다 — `BibleSearchChipRowTests`·`SnippetSearchChipRowTests`가 옛 코드를 옮긴 그림과 픽셀로 견준다.
/// 접근성 이름·특성은 부르는 쪽이 붙인다(칩마다 다르고, 묶음이면 묶음이 읽는다).
struct SearchChip: View {

    enum Label {
        /// 글 그대로(책·종류·묶음 칩)
        case text(String)
        /// 이름 + 수(낱말 칩) — 칩 전체가 `maxWidth`를 넘으면 이름 끝을 줄이고 수는 자르지 않는다
        case named(name: String, count: String, maxWidth: CGFloat)
    }

    /// 칩 안쪽 좌우 여백 — `named`의 최대 폭에서 뺀다
    static let horizontalPadding: CGFloat = 10

    let label: Label
    let isSelected: Bool
    let theme: ResolvedTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            content
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? theme.keyboardBackground : theme.keyText)
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, 6)
                .background(isSelected ? theme.accent : theme.functionKey, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var content: some View {
        switch label {
        case .text(let text):
            Text(text)
                .lineLimit(1)
        case .named(let name, let count, let maxWidth):
            WidthCap(maxWidth: maxWidth - Self.horizontalPadding * 2) {
                HStack(spacing: 0) {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(count)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }
}

/// 판 위 줄에서 낱말 칩 묶음과 고르기 칩 묶음 사이의 세로 줄 — 두 판이 같이 쓴다
struct SearchChipSeparator: View {

    let theme: ResolvedTheme

    var body: some View {
        Rectangle()
            .fill(theme.backdropText.opacity(0.2))
            .frame(width: 1, height: 16)
    }
}
