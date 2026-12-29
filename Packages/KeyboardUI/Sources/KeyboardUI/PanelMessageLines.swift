import SwiftUI

/// 판 가운데 안내 줄 — 구절 찾기 안내 판(단어 없음·꺼짐)과 클립보드 안내 판이 같이 쓴다.
///
/// 모양은 클립보드 판의 빈 상태와 같다(14pt, 가운데 정렬, 글자 색 `BackdropTextRole.notice`). 위아래 `Spacer`는 부르는 쪽이 둔다 —
/// 판 `VStack` 안에서 지금 간격을 그대로 지키려고(이 뷰 안에 넣으면 판 간격이 한 단계 줄어든다).
/// 줄마다 `Text` 하나, 줄 사이 4pt. 줄을 `\n`으로 이은 `Text` 하나로 두지 않는 이유: 좁은 화면에서 긴 둘째 줄이 접혀도
/// 「첫 줄 = 무엇이 안 되나, 둘째 줄 = 어디서 하나」의 경계가 흐려지지 않게. 두 줄은 한 접근성 요소로 묶어 이어 읽힌다
/// (판이 열릴 때 조립 지점이 같은 문장을 알림으로 한 번 읽어 주고, 그 뒤에도 짚어 다시 들을 수 있다).
struct PanelMessageLines: View {

    let lines: [String]
    let theme: ResolvedTheme

    var body: some View {
        VStack(spacing: 4) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 14))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme.backdropText(.notice))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
