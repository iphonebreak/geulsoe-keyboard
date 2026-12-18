/// 겹치는 앞부분 남기기(v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md` 3절 「겹치는 앞부분 남기기」).
///
/// 커서 앞의 `deleted`를 `inserted`로 바꿀 때, 둘이 **앞에서부터 같은 글자(`Character`)**는 지우지 않고 남긴다 —
/// '자동차'를 '자동차를'로 바꾸면 '를'만 넣고, '안녕핫'을 '안녕하세요'로 바꾸면 한 글자 지우고 '하세요'를 넣는다.
/// 사파리가 선택이나 칸 옮김을 알려 주지 않을 때 지우는 글자가 적을수록 남의 글을 덜 지운다.
///
/// 글자 단위라 이모지·결합 글자는 통째로 같을 때만 남는다('👍'과 '👍🏽'는 다른 글자). 순수 함수 — 글은 메모리에서 견주기만 한다.
public enum ReplacementTrim {

    /// 실제로 할 일 — 지울 글자 수, 그 지울 글(원래 `deleted`의 뒷부분), 넣을 글(원래 `inserted`의 뒷부분)
    public struct Plan: Equatable, Sendable {
        public let deleteCount: Int
        public let deletedSuffix: String
        public let insertion: String
    }

    public static func plan(deleting deleted: String, inserting inserted: String) -> Plan {
        let kept = commonPrefixCount(deleted, inserted)
        let deletedSuffix = String(deleted.dropFirst(kept))
        return Plan(deleteCount: deletedSuffix.count, deletedSuffix: deletedSuffix,
                    insertion: String(inserted.dropFirst(kept)))
    }

    /// 앞에서부터 같은 글자 수
    static func commonPrefixCount(_ lhs: String, _ rhs: String) -> Int {
        var count = 0
        for (left, right) in zip(lhs, rhs) {
            guard left == right else { break }
            count += 1
        }
        return count
    }
}

/// 지우고 넣는 치환 하나(v1.6.0 칩 확인) — `InputController.plannedDeletion(for:)`이 이것으로 지울 글을 미리 낸다.
/// 채움글(칩·겹치는 후보 줄·구절 찾기 줄·찾은 말이 있는 채움글 찾기 줄)은 `snippet`, 추천단어는 `word`, 영어 추천은 `latinWord`,
/// 이모지 칩과 이모지 고르는 판은 `emoji`다. 지우지 않는 넣기(붙여넣기·클립보드·이모지 판·채움글 훑어보기)는 여기 없다
public enum ReplacementRequest: Equatable, Sendable {
    case snippet(SnippetSuggestion)
    /// 한글 추천단어 — `typedRun`은 표시 때의 낱말(`WordSuggestionCandidate.hangulRun`). 지금 낱말과 다르면 거절될 치환이다
    case word(String, typedRun: String)
    case latinWord(String, typedRun: String)
    case emoji(sourceWord: String, text: String)
}
