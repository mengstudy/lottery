import XCTest
@testable import LotteryDB
import LotteryCore

final class ArchivePayloadCodecTests: XCTestCase {
    private let groups = [Pair([1, 2, 3, 4, 5, 6], [1]), Pair([7, 9], [Int]())]

    private func facts() throws -> SafeAiArchiveFacts {
        let draw = LotteryRecord(issue: "2026001", drawDate: "2026-01-01", redBalls: Array(1...6), blueBalls: [1])
        let stats = try WindowStrategyEngine.analyze(type: .SSQ, records: [draw], periods: 50)
        let analysis = LotteryAnalysisEngine.analyze(record: draw, missingStat: nil, type: .SSQ)
        let request = AiRecommendationRequest(
            config: AiConfig(apiKey: "NEVER_STORE_THIS"),
            lotteryType: .SSQ,
            analysis: analysis,
            targetNextIssue: "2026002",
            mode: .FULL_RECOMMEND,
            userSelection: [7, 9],
            topOtherBalls: [Pair(1, 3), Pair(9, 0)],
            topOtherBlues: [Pair(1, 2)],
            otherCompleteBets: groups,
            windowContext: AiWindowContext(stats: stats, strategy: .BALANCED)
        )
        return SafeAiArchiveFacts.from(request)
    }

    func testGroupsUseExplicitVersionAndNamesAndRoundTrip() throws {
        let encoded = ArchivePayloadCodec.encodeGroups(groups)
        let root = try JSONParser.parse(encoded).asObject
        XCTAssertEqual(2, root?["payload_schema_version"]?.asInt)
        let first = root?["groups"]?.asArray?.first?.asObject
        XCTAssertEqual(Set(["reds", "blues"]), Set(first?.keys ?? []))
        XCTAssertEqual(groups, try ArchivePayloadCodec.decodeGroups(encoded))
        XCTAssertEqual([Pair<[Int], [Int]>()], try ArchivePayloadCodec.decodeGroups("[]"))
    }

    func testExistingUnversionedFirstSecondGroupsAreReadable() throws {
        let legacy = """
        [{"first":[1,2,3,4,5,6],"second":[1]},{"first":[7,9],"second":[]}]
        """
        XCTAssertEqual(groups, try ArchivePayloadCodec.decodeGroups(legacy))
        XCTAssertEqual([Pair([1, 33], [16])], try ArchivePayloadCodec.decodeGroups("[{\"first\":[1,33],\"second\":[16]}]"))
    }

    func testFactsRoundTripWithoutLeakingCredentials() throws {
        let value = try facts()
        let current = ArchivePayloadCodec.encodeFacts(value)
        let decoded = try ArchivePayloadCodec.decodeFacts(current)
        XCTAssertEqual("SSQ", decoded["lotteryType"]?.asString)
        XCTAssertEqual("2026002", decoded["targetIssue"]?.asString)
        XCTAssertEqual(2, decoded["payload_schema_version"]?.asInt)
        XCTAssertEqual(
            Set(["number", "count"]),
            Set(decoded["otherRedFrequency"]?.asArray?.first?.asObject?.keys ?? [])
        )
        XCTAssertFalse(current.contains("NEVER_STORE_THIS"))
        XCTAssertFalse(current.contains("apiKey"))
        XCTAssertEqual(decoded, try ArchivePayloadCodec.decodeFacts(JSONWriter.string(from: .object(decoded))))
    }

    func testLegacyFactsNormalizeToProtocolV2() throws {
        let legacy = """
        {"payload_schema_version":1,"lotteryType":"SSQ","targetIssue":"2026002","mode":"FULL_RECOMMEND",
        "otherRedFrequency":[{"first":1,"second":3}],"otherBlueFrequency":[{"first":1,"second":2}],
        "collectedGroups":[{"first":[1,2],"second":[3]}],"requestedCount":3}
        """
        let normalized = try ArchivePayloadCodec.decodeFacts(legacy)
        XCTAssertEqual(2, normalized["payload_schema_version"]?.asInt)
        let redFrequency = normalized["otherRedFrequency"]?.asArray?.first?.asObject
        XCTAssertEqual(Set(["number", "count"]), Set(redFrequency?.keys ?? []))
        XCTAssertEqual(1, redFrequency?["number"]?.asInt)
        XCTAssertEqual(3, redFrequency?["count"]?.asInt)
        let collected = try ArchivePayloadCodec.decodeGroups(
            JSONWriter.string(from: normalized["collectedGroups"] ?? .null)
        )
        XCTAssertEqual([Pair([1, 2], [3])], collected)
    }

    func testCollectionHashIsDeterministicAndSensitiveToContent() {
        let snapshot = CollectionSnapshot(
            lotteryType: .SSQ,
            targetIssue: "2026002",
            rawText: "<原文>&='\"",
            groups: groups,
            sourceLabel: "来源<>&'"
        )
        XCTAssertEqual(ArchivePayloadCodec.collectionHash(snapshot), ArchivePayloadCodec.collectionHash(snapshot))
        let other = CollectionSnapshot(
            lotteryType: .SSQ,
            targetIssue: "2026002",
            rawText: "x",
            groups: groups
        )
        XCTAssertNotEqual(ArchivePayloadCodec.collectionHash(snapshot), ArchivePayloadCodec.collectionHash(other))
    }

    func testOldAndNewPromptEnvelopesAreReadable() throws {
        let prompt = AiPromptContent(system: "system <>&", user: "用户内容")
        XCTAssertEqual(prompt, try ArchivePayloadCodec.decodePrompt(ArchivePayloadCodec.encodePrompt(prompt)))
        XCTAssertEqual(prompt, try ArchivePayloadCodec.decodePrompt("{\"system\":\"system <>&\",\"user\":\"用户内容\"}"))
    }

    func testUnknownVersionsAndNonIntegerNumbersFail() {
        XCTAssertThrowsError(try ArchivePayloadCodec.decodeGroups("{\"payload_schema_version\":99,\"groups\":[]}"))
        XCTAssertThrowsError(try ArchivePayloadCodec.decodeFacts("{\"payload_schema_version\":99}"))
        XCTAssertThrowsError(try ArchivePayloadCodec.decodeGroups("[{\"first\":[1.5],\"second\":[]}]"))
        XCTAssertThrowsError(try ArchivePayloadCodec.decodeGroups("[{\"first\":[\"1\"],\"second\":[]}]"))
    }
}
