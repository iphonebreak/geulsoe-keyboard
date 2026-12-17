import SwiftUI

/// 채움글 칩 안의 한 줄 — 어떤 제목이어도 칩을 **주어진 폭 안**에 둔다(v1.6.0).
///
/// 전에는 제목이 `fixedSize`라 절대 줄지 않아, 20~30글자 제목이면 칩이 화면 밖으로 나가고 ✕가 밀렸다
/// (`docs/v1.6.0/release/research-pack-search-inside.md`). 자리가 모자라는 순서는 **본문 미리보기 → 제목 말줄임**이고 「+n」은 잘리지 않는다.
///
/// 자식은 언제나 셋이고 순서가 고정이다 — ① 제목 + 「 +n」이 **한 노드**인 글자(`SnippetChipTitle.text`, v1.5.0과 같은 것) ② 「 +n」만
/// ③ 본문 미리보기.
/// - 제목이 다 들어가면 ①③만 쓰고 ②의 폭은 0이다 — v1.5.0의 `HStack(spacing: 6)`과 **같은 그림·같은 폭**이다(`SnippetChipWidthRenderTests`).
/// - 안 들어가면 ②의 몫을 먼저 떼고 ①을 남은 폭에 놓는다. ①은 자기 끝의 「+n」째 잘려 「[긴 제목…」이 되고 그 뒤에 온전한 ②가 선다.
///   ①의 제안 폭은 늘 「제목 전체 폭 − 「+n」 폭」보다 작아, 잘린 ①에 「+n」 조각이 남아 두 번 보이는 일이 없다.
///
/// ★ **누르는 도중 서브트리를 바꾸지 않는다** — 노드를 넣고 빼지 않고 프레임만 정한다(`EnglishCandidateRowLayout` 선례).
///   「+n」을 ①에서 떼어 두 노드로 나누지 않은 까닭: 노드마다 폭이 픽셀로 올림돼 들어가던 칩의 폭이 1px 달라질 수 있다.
struct SnippetChipRowLayout: Layout {

    /// 제목과 본문 사이(v1.5.0 `HStack` 간격 그대로)
    static let spacing: CGFloat = 6
    /// 부모가 여백을 더하고 빼며 생기는 소수 오차 — 이만큼 모자란 것은 들어간 것으로 본다
    private static let tolerance: CGFloat = 0.01

    struct Plan: Equatable {
        enum Preview: Equatable {
            /// 폭 제한 없음 — 본문 첫 줄 전체
            case ideal
            case width(CGFloat)
            /// 자리 없음 — 앞 간격도 없다
            case hidden
        }
        /// ①에 제안할 폭
        let title: CGFloat
        /// ②의 폭 — 0이면 안 보인다(제목이 다 들어가 ① 안의 「+n」이 보인다)
        let badge: CGFloat
        let preview: Preview
    }

    /// 자식에게 나눌 폭 — 순수 식이라 시험이 숫자로 고정한다.
    /// - Parameters:
    ///   - available: 칩 안쪽에 주어진 폭(nil·무한대 = 제한 없음)
    ///   - titleWidth: ① 전체 폭(「+n」 포함)
    ///   - badgeWidth: ② 전체 폭(다른 후보가 없으면 0)
    static func plan(available: CGFloat?, titleWidth: CGFloat, badgeWidth: CGFloat) -> Plan {
        guard let available, available.isFinite else { return Plan(title: titleWidth, badge: 0, preview: .ideal) }
        let previewWidth = available - titleWidth - spacing
        // 오차로 본문 앞 간격까지 없애거나(빈 본문 칩이 3배 화면에서 6pt 좁아졌다) 딱 맞는 제목을 자르지 않는다
        if previewWidth >= -tolerance { return Plan(title: titleWidth, badge: 0, preview: .width(max(0, previewWidth))) }
        if available >= titleWidth - tolerance { return Plan(title: titleWidth, badge: 0, preview: .hidden) }
        return Plan(title: max(0, available - badgeWidth), badge: badgeWidth, preview: .hidden)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let row = Row(subviews) else { return .zero }
        let frames = frames(for: row, proposal: proposal)
        let height = [frames.title, frames.badge, frames.preview].map(\.height).max() ?? 0
        return CGSize(width: frames.previewX + frames.preview.width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let row = Row(subviews) else { return }
        // 크기를 낼 때와 **같은 제안**으로 다시 나눈다 — 줄어든 `bounds`로 나누면 올림 차이로 본문이 한 번 더 잘릴 수 있다
        let frames = frames(for: row, proposal: proposal)
        let titleProposal = ProposedViewSize(width: frames.plan.title, height: nil)
        row.title.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: titleProposal)

        // 「+n」은 제목과 글자 밑줄(baseline)을 맞춘다 — ① 안에 이어 붙었을 때와 같은 높이
        let badgeProposal = ProposedViewSize(width: frames.plan.badge, height: nil)
        let titleBaseline = row.title.dimensions(in: titleProposal)[VerticalAlignment.firstTextBaseline]
        let badgeBaseline = row.badge.dimensions(in: badgeProposal)[VerticalAlignment.firstTextBaseline]
        row.badge.place(
            at: CGPoint(x: bounds.minX + frames.title.width,
                        y: bounds.midY - frames.title.height / 2 + titleBaseline - badgeBaseline),
            anchor: .topLeading, proposal: badgeProposal)

        row.preview.place(at: CGPoint(x: bounds.minX + frames.previewX, y: bounds.midY), anchor: .leading,
                          proposal: frames.previewProposal)
    }

    private struct Row {
        let title: LayoutSubview
        let badge: LayoutSubview
        let preview: LayoutSubview

        init?(_ subviews: Subviews) {
            guard subviews.count == 3 else { return nil }
            title = subviews[0]
            badge = subviews[1]
            preview = subviews[2]
        }
    }

    private struct Frames {
        let plan: Plan
        let title: CGSize
        let badge: CGSize
        let preview: CGSize
        let previewX: CGFloat
        let previewProposal: ProposedViewSize
    }

    private func frames(for row: Row, proposal: ProposedViewSize) -> Frames {
        let plan = Self.plan(
            available: proposal.width,
            titleWidth: row.title.sizeThatFits(.unspecified).width,
            badgeWidth: row.badge.sizeThatFits(.unspecified).width)
        let title = row.title.sizeThatFits(ProposedViewSize(width: plan.title, height: nil))
        let badge = row.badge.sizeThatFits(ProposedViewSize(width: plan.badge, height: nil))
        let (previewProposal, gap): (ProposedViewSize, CGFloat) = switch plan.preview {
        case .ideal: (.unspecified, Self.spacing)
        case .width(let width): (ProposedViewSize(width: width, height: nil), Self.spacing)
        case .hidden: (ProposedViewSize(width: 0, height: nil), 0)
        }
        return Frames(
            plan: plan, title: title, badge: badge, preview: row.preview.sizeThatFits(previewProposal),
            previewX: title.width + badge.width + gap, previewProposal: previewProposal)
    }
}
