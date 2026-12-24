import Foundation

public enum SessionAggregator {
    public static let completedDecay: TimeInterval = 12 * 60
    public static let canceledDecay: TimeInterval = 20
    public static let workingStaleTTL: TimeInterval = 30 * 60
    public static let waitingStaleTTL: TimeInterval = 2 * 3600
    public static let staleTTL: TimeInterval = 6 * 3600

    public struct Group: Equatable, Sendable {
        public var rootConversationId: String
        public var primary: SessionRecord
        public var urgentRecord: SessionRecord?
        public var activeSubagents: Int
        public var effectivePhase: Phase
        public var effectivePhaseSince: Date

        public init(
            rootConversationId: String,
            primary: SessionRecord,
            urgentRecord: SessionRecord? = nil,
            activeSubagents: Int,
            effectivePhase: Phase,
            effectivePhaseSince: Date
        ) {
            self.rootConversationId = rootConversationId
            self.primary = primary
            self.urgentRecord = urgentRecord
            self.activeSubagents = activeSubagents
            self.effectivePhase = effectivePhase
            self.effectivePhaseSince = effectivePhaseSince
        }
    }

    public static func phaseRank(_ phase: Phase) -> Int {
        switch phase {
        case .waiting: return 6
        case .working: return 5
        case .error: return 4
        case .completed: return 3
        case .canceled: return 2
        case .idle: return 1
        case .offline: return 0
        }
    }

    public static func decayedPhase(for record: SessionRecord, now: Date) -> Phase {
        if record.phase == .completed && now.timeIntervalSince(record.phaseSince) > completedDecay {
            return .idle
        }
        if record.phase == .canceled && now.timeIntervalSince(record.phaseSince) > canceledDecay {
            return .idle
        }
        if record.phase == .working && now.timeIntervalSince(record.updatedAt) > workingStaleTTL {
            return .idle
        }
        if record.phase == .waiting && now.timeIntervalSince(record.updatedAt) > waitingStaleTTL {
            return .idle
        }
        return record.phase
    }

    public static func groups(from records: [SessionRecord], now: Date) -> [Group] {
        let fresh = records.filter { now.timeIntervalSince($0.updatedAt) <= staleTTL }
        let byRoot = Dictionary(grouping: fresh, by: \.rootConversationId)

        var out: [Group] = []
        for (rootId, items) in byRoot {
            let rootRec = items.first { $0.conversationId == rootId }
            let subagents = items.filter { $0.conversationId != rootId }
            let activeSubs = subagents.filter {
                let p = decayedPhase(for: $0, now: now)
                return p == .working || p == .waiting
            }.count

            let chosen = rootRec ?? items.max { lhs, rhs in
                let lp = phaseRank(decayedPhase(for: lhs, now: now))
                let rp = phaseRank(decayedPhase(for: rhs, now: now))
                if lp != rp { return lp < rp }
                return lhs.updatedAt < rhs.updatedAt
            }!

            // Bubble up waiting/error (and active work when parent is idle) from subagents
            var effectivePhase = decayedPhase(for: chosen, now: now)
            var effectiveSince = chosen.phaseSince
            var urgentRecord: SessionRecord?

            if let waitingSub = subagents
                .filter({ decayedPhase(for: $0, now: now) == .waiting })
                .max(by: { $0.phaseSince < $1.phaseSince }),
               effectivePhase != .waiting {
                effectivePhase = .waiting
                effectiveSince = waitingSub.phaseSince
                urgentRecord = waitingSub
            } else if effectivePhase != .waiting && effectivePhase != .error && effectivePhase != .working,
                      let errorSub = subagents
                        .filter({ decayedPhase(for: $0, now: now) == .error })
                        .max(by: { $0.phaseSince < $1.phaseSince }) {
                effectivePhase = .error
                effectiveSince = errorSub.phaseSince
                urgentRecord = errorSub
            } else if effectivePhase == .idle,
                      let workingSub = subagents
                        .filter({ decayedPhase(for: $0, now: now) == .working })
                        .max(by: { $0.updatedAt < $1.updatedAt }) {
                effectivePhase = .working
                effectiveSince = workingSub.phaseSince
                urgentRecord = workingSub
            }

            out.append(Group(
                rootConversationId: rootId,
                primary: chosen,
                urgentRecord: urgentRecord,
                activeSubagents: activeSubs,
                effectivePhase: effectivePhase,
                effectivePhaseSince: effectiveSince
            ))
        }

        return out.sorted { lhs, rhs in
            if lhs.primary.createdAt != rhs.primary.createdAt {
                return lhs.primary.createdAt < rhs.primary.createdAt
            }
            return lhs.rootConversationId < rhs.rootConversationId
        }
    }

    public static func pickActive(from groups: [Group], pinnedRootId: String?) -> Group? {
        if let pinnedRootId, let match = groups.first(where: { $0.rootConversationId == pinnedRootId }) {
            return match
        }
        return groups.max { lhs, rhs in
            let lr = phaseRank(lhs.effectivePhase)
            let rr = phaseRank(rhs.effectivePhase)
            if lr != rr { return lr < rr }
            return lhs.effectivePhaseSince < rhs.effectivePhaseSince
        }
    }
}
