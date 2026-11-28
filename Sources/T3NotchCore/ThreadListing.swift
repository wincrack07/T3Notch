import Foundation

// MARK: - Which threads get a card

extension ThreadShell {
    /// A thread a parent agent delegated to. Its card belongs under the parent.
    public var isSubagent: Bool { lineage?.relationshipToParent == "subagent" }

    /// A subagent the provider runs itself. Its questions are asked on its parent.
    public var isProviderNativeSubagent: Bool {
        isSubagent && creationSource == "provider"
    }
}

/// A child's question or approval that its top-level thread shows while the child waits.
public struct SubagentRequest: Sendable, Equatable {
    /// The child holding the request. Answers go to this thread, not the one shown.
    public var threadId: String
    public var phase: AgentAwarenessPhase
    public var updatedAt: String

    public init(threadId: String, phase: AgentAwarenessPhase, updatedAt: String) {
        self.threadId = threadId
        self.phase = phase
        self.updatedAt = updatedAt
    }
}

/// Port of `isListedThreadLineage` from T3 Code's agent awareness. Side chats and
/// workflow steps never get a card. Subagents are listed under their parent instead.
public func isListedThreadLineage(_ lineage: ThreadLineage?) -> Bool {
    lineage?.relationshipToParent != "subagent"
        && lineage?.sideChat != true
        && lineage?.workflowStep != true
}

/// The waiting phase a subagent shows on its own. Only a question or approval the
/// child itself can receive counts. Sign-in is not an answer, and a provider-native
/// child asks on its parent. Every other child state returns nil, which keeps idle,
/// running, completed and failed subagents off the notch.
public func subagentAnswerPhase(_ thread: ThreadShell) -> AgentAwarenessPhase? {
    guard thread.isSubagent,
          !thread.isProviderNativeSubagent,
          thread.archivedAt == nil,
          thread.pendingRequestKind != "auth_refresh"
    else { return nil }
    let phase = resolveThreadAwarenessPhase(thread)
    return phase == .waitingForApproval || phase == .waitingForInput ? phase : nil
}

/// The phase that puts a thread's card on the notch, or nil when the thread stays
/// off it. Port of the listing gate in `projectThreadAwarenessV2`. `pendingChild`
/// plays the part of `pendingSubagentRequest`. The thread's own question or
/// approval still wins over a child's.
public func notchListingPhase(
    of thread: ThreadShell,
    pendingChild: SubagentRequest? = nil
) -> AgentAwarenessPhase? {
    if thread.isSubagent {
        return subagentAnswerPhase(thread)
    }
    guard isListedThreadLineage(thread.lineage) else { return nil }
    let own = resolveThreadAwarenessPhase(thread)
    if own == .waitingForApproval || own == .waitingForInput {
        return own
    }
    if let pendingChild {
        return pendingChild.phase
    }
    return own
}

/// The child requests each top-level thread shows, keyed by that thread's id. A
/// request reaches the top-level ancestor however deep the child sits, as in T3
/// Code's `currentSubagentRequestFor`. The newest request wins.
///
/// `parentKey` returns the id a child's parent has within `threads`, or nil when
/// that parent is unknown. Lineage stores raw thread ids, so callers that scope
/// their thread ids map them here.
public func pendingSubagentRequests(
    in threads: [ThreadShell],
    parentKey: (ThreadShell) -> String?
) -> [String: SubagentRequest] {
    let byId = Dictionary(
        threads.map { ($0.id, $0) },
        uniquingKeysWith: { _, latest in latest }
    )
    var pending: [String: SubagentRequest] = [:]
    for child in threads {
        guard let phase = subagentAnswerPhase(child),
              let top = topLevelThread(above: child, byId: byId, parentKey: parentKey)
        else { continue }
        let request = SubagentRequest(threadId: child.id, phase: phase, updatedAt: child.updatedAt)
        if let existing = pending[top.id], existing.updatedAt >= request.updatedAt {
            continue
        }
        pending[top.id] = request
    }
    return pending
}

private func topLevelThread(
    above child: ThreadShell,
    byId: [String: ThreadShell],
    parentKey: (ThreadShell) -> String?
) -> ThreadShell? {
    var current = child
    var visited: Set<String> = [child.id]
    while current.isSubagent || current.lineage?.sideChat == true {
        guard let parentId = parentKey(current),
              visited.insert(parentId).inserted,
              let parent = byId[parentId]
        else { return nil }
        current = parent
    }
    return current
}
