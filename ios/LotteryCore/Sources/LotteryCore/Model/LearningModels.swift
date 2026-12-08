import Foundation

public struct AiMemoryOptions: Equatable {
    public let enabled: Bool
    public let twoStage: Bool
    public let adaptive: Bool
    public let historyPeriods: Int
    public let candidateCount: Int

    public init(
        enabled: Bool = true,
        twoStage: Bool = true,
        adaptive: Bool = true,
        historyPeriods: Int = 30,
        candidateCount: Int = 16
    ) {
        self.enabled = enabled
        self.twoStage = twoStage
        self.adaptive = adaptive
        self.historyPeriods = historyPeriods
        self.candidateCount = candidateCount
    }
}

public struct LearningContext: Equatable {
    public let asOfIssue: String
    public let historyPeriods: Int
    public let formalIssues: Int
    public let observationIssues: Int
    public let evaluatedPlans: Int
    public let requestedGroups: Int
    public let retainedGroups: Int
    public let formalSummary: String
    /// 策略族权重：顺序参与归档 JSON 与展示，必须保持插入顺序。
    public let weights: OrderedMap<String, Double>
    public let policyKey: String
    public let policyStatus: String
    public let policyVersion: String
    public let evidenceDigest: String

    public init(
        asOfIssue: String,
        historyPeriods: Int,
        formalIssues: Int,
        observationIssues: Int,
        evaluatedPlans: Int,
        requestedGroups: Int,
        retainedGroups: Int,
        formalSummary: String,
        weights: OrderedMap<String, Double>,
        policyKey: String,
        policyStatus: String,
        policyVersion: String,
        evidenceDigest: String
    ) {
        self.asOfIssue = asOfIssue
        self.historyPeriods = historyPeriods
        self.formalIssues = formalIssues
        self.observationIssues = observationIssues
        self.evaluatedPlans = evaluatedPlans
        self.requestedGroups = requestedGroups
        self.retainedGroups = retainedGroups
        self.formalSummary = formalSummary
        self.weights = weights
        self.policyKey = policyKey
        self.policyStatus = policyStatus
        self.policyVersion = policyVersion
        self.evidenceDigest = evidenceDigest
    }
}

public struct LocalCandidate: Equatable {
    public let id: String
    public let strategy: String
    public let reds: [Int]
    public let blues: [Int]
    public let sum: Int
    public let odd: Int
    public let zones: [Int]
    public let consecutive: Int
    public let heartOverlap: Int
    public let minOtherOverlap: Int
    public let maxOtherOverlap: Int

    public init(
        id: String,
        strategy: String,
        reds: [Int],
        blues: [Int],
        sum: Int,
        odd: Int,
        zones: [Int],
        consecutive: Int,
        heartOverlap: Int,
        minOtherOverlap: Int,
        maxOtherOverlap: Int
    ) {
        self.id = id
        self.strategy = strategy
        self.reds = reds
        self.blues = blues
        self.sum = sum
        self.odd = odd
        self.zones = zones
        self.consecutive = consecutive
        self.heartOverlap = heartOverlap
        self.minOtherOverlap = minOtherOverlap
        self.maxOtherOverlap = maxOtherOverlap
    }
}

public struct CandidateSelectionContext: Equatable {
    public let seed: Int64
    public let candidates: [LocalCandidate]
    public let baselineOrder: [String]
    public let generatorVersion: String
    public let evaluationProtocol: String
    public let basis: String

    public init(
        seed: Int64,
        candidates: [LocalCandidate],
        baselineOrder: [String],
        generatorVersion: String = "candidate-v1",
        evaluationProtocol: String = "eval-v1",
        basis: String = "FREQUENCY"
    ) {
        self.seed = seed
        self.candidates = candidates
        self.baselineOrder = baselineOrder
        self.generatorVersion = generatorVersion
        self.evaluationProtocol = evaluationProtocol
        self.basis = basis
    }
}

public struct SettlementResult: Equatable {
    public let revisedIssues: Int
    public let evaluated: Int
    public let skipped: Int

    public init(revisedIssues: Int = 0, evaluated: Int = 0, skipped: Int = 0) {
        self.revisedIssues = revisedIssues
        self.evaluated = evaluated
        self.skipped = skipped
    }
}

public struct PerformanceRow: Equatable {
    public let track: String
    public let kind: String
    public let play: String?
    public let redCount: Int
    public let blueCount: Int
    public let eligibility: String
    public let issues: Int
    public let plans: Int
    public let redMean: Double
    public let blueMean: Double
    public let randomRed: Double
    public let randomBlue: Double
    public let constrainedRed: Double?
    public let constrainedBlue: Double?
    public let poolRed: Double?
    public let poolBlue: Double?

    public init(
        track: String,
        kind: String,
        play: String?,
        redCount: Int,
        blueCount: Int,
        eligibility: String,
        issues: Int,
        plans: Int,
        redMean: Double,
        blueMean: Double,
        randomRed: Double,
        randomBlue: Double,
        constrainedRed: Double?,
        constrainedBlue: Double?,
        poolRed: Double?,
        poolBlue: Double?
    ) {
        self.track = track
        self.kind = kind
        self.play = play
        self.redCount = redCount
        self.blueCount = blueCount
        self.eligibility = eligibility
        self.issues = issues
        self.plans = plans
        self.redMean = redMean
        self.blueMean = blueMean
        self.randomRed = randomRed
        self.randomBlue = randomBlue
        self.constrainedRed = constrainedRed
        self.constrainedBlue = constrainedBlue
        self.poolRed = poolRed
        self.poolBlue = poolBlue
    }
}

public struct PerformanceReport: Equatable {
    public let rows: [PerformanceRow]
    public let issues: Int
    public let formalIssues: Int
    public let observationIssues: Int
    public let pendingIssues: Int
    public let ruleVersion: String
    public let requestedGroups: Int
    public let retainedGroups: Int

    public init(
        rows: [PerformanceRow] = [],
        issues: Int = 0,
        formalIssues: Int = 0,
        observationIssues: Int = 0,
        pendingIssues: Int = 0,
        ruleVersion: String = "eval-v1",
        requestedGroups: Int = 0,
        retainedGroups: Int = 0
    ) {
        self.rows = rows
        self.issues = issues
        self.formalIssues = formalIssues
        self.observationIssues = observationIssues
        self.pendingIssues = pendingIssues
        self.ruleVersion = ruleVersion
        self.requestedGroups = requestedGroups
        self.retainedGroups = retainedGroups
    }
}
