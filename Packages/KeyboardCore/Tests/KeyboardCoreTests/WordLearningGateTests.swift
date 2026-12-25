import Testing
@testable import KeyboardCore

/// 낱말이 확정될 때 할 일 — 건너뜀 / 엔진을 다시 만들고 이번 낱말은 버림 / 배움(v1.6.0, 사장님 결정 2026-12-21).
///
/// 추천단어를 끈 채 뜬 키보드는 엔진도, 맞춘 학습 초기화 표시도 없다(nil). 예전에는 한글 학습 콜백이 '추천단어 켜짐'을 보지 않고
/// 표시만 견줘 '다르다'며 엔진을 만들었다 — 첫 낱말 뒤 띄어쓰기부터 추천단어가 뜨고 둘째 낱말부터 배웠다
/// (조사 `docs/v1.6.0/release/investigate-suggestions-toggle-revert.md`, SE2 재현 `verify-se2-suggestions-toggle-revert.md`).
@Suite("낱말 확정 때 학습 판정 — 추천단어 꺼짐이면 엔진을 만들지도 배우지도 않는다")
struct WordLearningGateTests {

    private static func step(on: Bool = true, latestOn: Bool = true, applied: Int?, latest: Int) -> WordLearningGate.Step {
        WordLearningGate.step(suggestionsEnabled: on, latestSuggestionsEnabled: latestOn,
                              appliedResetToken: applied, latestResetToken: latest)
    }

    @Test("★ 꺼진 채 뜬 키보드(맞춘 표시 없음)의 첫 낱말은 건너뛴다 — 엔진을 만들면 추천단어가 되살아난다(이번 버그)")
    func offWithoutEngineSkips() {
        #expect(Self.step(on: false, latestOn: false, applied: nil, latest: 0) == .skip)
        #expect(Self.step(on: false, latestOn: false, applied: nil, latest: 7) == .skip)
    }

    @Test("★ 꺼져 있으면 표시가 달라도 건너뛴다 — 켰다 끈 키보드에 옛 표시가 남은 경우")
    func offWithStaleTokenSkips() {
        #expect(Self.step(on: false, latestOn: false, applied: 0, latest: 1) == .skip)
    }

    @Test("꺼져 있으면 표시가 같아도 배우지 않는다")
    func offWithCurrentTokenSkips() {
        #expect(Self.step(on: false, latestOn: false, applied: 3, latest: 3) == .skip)
    }

    @Test("★ 키보드가 떠 있는 채로 설정 앱이 끈 경우(아이패드 화면 나누기) — 새로 읽은 설정이 꺼짐이면 건너뛴다")
    func turnedOffWhileShownSkips() {
        #expect(Self.step(on: true, latestOn: false, applied: 3, latest: 3) == .skip)
        #expect(Self.step(on: true, latestOn: false, applied: 3, latest: 4) == .skip, "끄면서 초기화까지 했어도 엔진을 만들지 않는다")
    }

    @Test("떠 있는 채로 켠 경우 — 키보드가 설정을 다시 걸기 전(120ms)에는 건너뛴다. 다시 걸 때 엔진이 생긴다")
    func turnedOnWhileShownSkipsUntilReload() {
        #expect(Self.step(on: false, latestOn: true, applied: nil, latest: 0) == .skip)
    }

    @Test("★ 켜 둔 채 설정 앱이 학습을 초기화했으면 엔진을 다시 만들고 이번 낱말은 버린다(지금 동작 그대로)")
    func onWithChangedTokenRebuilds() {
        #expect(Self.step(applied: 0, latest: 1) == .rebuildEngineDroppingWord(token: 1))
    }

    @Test("★ 켜 두고 표시가 같으면 배운다(지금 동작 그대로)")
    func onWithCurrentTokenLearns() {
        #expect(Self.step(applied: 1, latest: 1) == .learn)
        #expect(Self.step(applied: 0, latest: 0) == .learn)
    }

    @Test("켜 두었는데 맞춘 표시가 없으면 엔진을 만들고 이번 낱말은 버린다(켜진 키보드는 뜰 때 엔진을 만들므로 드물다)")
    func onWithoutAppliedTokenRebuilds() {
        #expect(Self.step(applied: nil, latest: 0) == .rebuildEngineDroppingWord(token: 0))
    }
}
