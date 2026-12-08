import XCTest
@testable import LotteryCore

/// 对应 android/app/src/test/java/com/lottery/analyzer/data/model/ 下的单测。
final class ModelTests: XCTestCase {

    // MARK: - NextIssuePolicyTest

    func testIncrementPreservesWidth() {
        XCTAssertEqual("0000124", NextIssuePolicy.increment("0000123"))
    }

    func testMalformedAndBlankIssuesHaveNoSuggestion() {
        XCTAssertEqual("", NextIssuePolicy.increment("x"))
        XCTAssertEqual("", NextIssuePolicy.increment(""))
    }

    func testYearBoundaryAndStaleDataRequireOfficialConfirmation() {
        let draw = LotteryRecord(issue: "2025153", drawDate: "2025-12-30", redBalls: [1])
        XCTAssertEqual("", NextIssuePolicy.suggest(draw, today: LocalDate(year: 2026, month: 1, day: 1)))
        XCTAssertEqual("", NextIssuePolicy.suggest(draw, today: LocalDate(year: 2025, month: 12, day: 31)))
        let staleDraw = LotteryRecord(issue: "2025153", drawDate: "2025-01-01", redBalls: [1])
        XCTAssertEqual("", NextIssuePolicy.suggest(staleDraw, today: LocalDate(year: 2025, month: 11, day: 1)))
    }

    func testRecentNonBoundaryDrawOffersProvisionalIncrement() {
        let draw = LotteryRecord(issue: "2026123", drawDate: "2026-11-01", redBalls: [1])
        XCTAssertEqual("2026124", NextIssuePolicy.suggest(draw, today: LocalDate(year: 2026, month: 11, day: 2)))
    }

    // MARK: - PredictionRulesTest

    private func draft(
        kind: PredictionKind,
        reds: [Int],
        blues: [Int],
        type: LotteryType = .SSQ,
        play: Kl8PlayType? = nil
    ) -> PredictionDraft {
        PredictionDraft(
            lotteryType: type,
            redBalls: reds,
            blueBalls: blues,
            strategy: "test",
            kind: kind,
            kl8PlayType: play,
            blueSource: .PROVIDED
        )
    }

    func testDuplicateOutOfRangeAndWrongSingleCountAreRejected() {
        let drafts = [
            draft(kind: .SINGLE, reds: [1, 1, 2, 3, 4, 5], blues: [1]),
            draft(kind: .SINGLE, reds: Array(1...6), blues: [17]),
            draft(kind: .SINGLE, reds: Array(1...7), blues: [1])
        ]
        for item in drafts {
            XCTAssertThrowsError(try PredictionRules.validate(item))
        }
    }

    func testKl8SingleRequiresExplicitMatchingPlay() {
        XCTAssertThrowsError(
            try PredictionRules.validate(
                draft(kind: .SINGLE, reds: [1, 2, 3], blues: [], type: .KL8, play: .XUAN_TEN)
            )
        )
        XCTAssertNoThrow(
            try PredictionRules.validate(
                draft(kind: .SINGLE, reds: [1, 2, 3], blues: [], type: .KL8, play: .XUAN_THREE)
            )
        )
    }

    // 注：Android 端 `referenceAndLegacyRecordsNeverPretendToBeWinningSingles` 与
    // `validSingleStillReceivesPrizeVerification` 依赖 `LotteryAnalysisEngine.verifyPrediction`，
    // 待引擎层移植完成后再补齐。
}
