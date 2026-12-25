import SwiftUI

/// 클립보드 기록 패널 — 자판 영역을 대체한다 (툴바 클립보드 도구, PDR clipboard-history).
///
/// 항목은 최근순. 내용은 여기 표시·탭 삽입 외에 어디로도 나가지 않는다 (조립 지점이 App Group에만
/// 저장). 백그라운드 감시는 불가능하므로 "키보드가 열려 있을 때 읽은 것"만 쌓인다 — 빈 상태 안내.
///
/// `kind`가 `.fullAccessRequired`면 **안내 판**이다(2026-12-09) — 항목·'모두 지우기' 없이 가운데 두 줄과 '돌아가기'만 그린다.
/// 이때 조립 지점은 클립보드를 읽지 않아 `entries`가 무엇이든 그리지 않는다.
struct ClipboardPanelView: View {

    var kind: ClipboardPanelKind = .history
    let entries: [String]
    let historyEnabled: Bool
    let theme: ResolvedTheme
    let onEntryTap: (String) -> Void
    let onEntryDelete: (String) -> Void
    let onClearAll: () -> Void
    let onClose: () -> Void

    private var emptyMessage: String {
        historyEnabled
            ? "복사한 내용이 여기에 쌓여요.\n복사한 뒤 키보드를 열면 기록돼요."
            // 꺼져 있으면 클립보드를 읽지 않으므로 「비어 있어요」는 거짓이다 (2026-09-27).
            // 경로는 설정 앱 탭 이름 그대로 — `RootView`의 「툴바」 탭 · `ToolbarTab`의 「클립보드 기록」 토글
            : "클립보드 기록이 꺼져 있어요.\n글쇠 앱 > 툴바에서 켜면 복사한 내용이 쌓여요."
    }

    var body: some View {
        // 항목 행 최소 높이도 폭에서 나온다 (UX-10) — 아이폰은 천장 아래라 36pt 그대로다
        GeometryReader { geometry in
            body(rowMinHeight: KeyboardMetrics.listRowMinHeight(panelWidth: geometry.size.width))
        }
    }

    private func body(rowMinHeight: CGFloat) -> some View {
        VStack(spacing: 4) {
            if let lines = kind.messageLines {
                Spacer()
                PanelMessageLines(lines: lines, theme: theme)
                Spacer()
            } else if entries.isEmpty {
                Spacer()
                Text(emptyMessage)
                    .font(.system(size: 14))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme.backdropText(.notice))
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(entries, id: \.self) { entry in
                            row(entry, minHeight: rowMinHeight)
                        }
                    }
                    .padding(.top, 4)
                    .optsOutOfScrollToTop()
                }
            }

            HStack(spacing: 8) {
                PanelBarButton(theme: theme, label: "자판으로 돌아가기", action: onClose) {
                    Text("돌아가기")
                        .font(.system(size: 14, weight: .medium))
                }
                if kind == .history, !entries.isEmpty {
                    PanelBarButton(theme: theme, label: "모두 지우기", width: .hug, action: onClearAll) {
                        Text("모두 지우기")
                            .font(.system(size: 14, weight: .medium))
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func row(_ entry: String, minHeight: CGFloat) -> some View {
        HStack(spacing: 6) {
            Button {
                onEntryTap(entry)
            } label: {
                Text(entry)
                    .font(.system(size: 15))
                    .foregroundStyle(theme.keyText)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(minHeight: minHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("붙여넣기: \(entry.prefix(40))")

            Button {
                onEntryDelete(entry)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.keyText.opacity(0.6))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("기록에서 삭제")
        }
        .background(theme.characterKey, in: RoundedRectangle(cornerRadius: theme.keyCornerRadius))
    }
}
