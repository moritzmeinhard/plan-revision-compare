/// Sorts the overview, not the underlying sheet sections or finding identifiers.
enum OverviewPriority: Int, CaseIterable {
    case notCompared, limitedCoverage, changed, noVisibleDifferences

    static func rowOrder(_ priorities: [Self]) -> [Int] {
        let buckets = Dictionary(grouping: priorities.indices, by: { priorities[$0] })
        return allCases.flatMap { buckets[$0] ?? [] }
    }

    static func summary(_ priorities: [Self]) -> String {
        let counts = Dictionary(grouping: priorities, by: { $0 }).mapValues(\.count)
        let review = (counts[.notCompared] ?? 0) + (counts[.limitedCoverage] ?? 0)
        return "\(review) to check · \(counts[.changed] ?? 0) changed · \(counts[.noVisibleDifferences] ?? 0) no visible differences"
    }
}
