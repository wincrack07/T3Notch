import Foundation

// MARK: - Which threads get a card

extension ThreadShell {
    /// A thread a parent agent delegated to.
    public var isSubagent: Bool { lineage?.relationshipToParent == "subagent" }

    /// A subagent the provider runs itself. Its questions are asked on its parent.
    public var isProviderNativeSubagent: Bool {
        isSubagent && creationSource == "provider"
    }
}

/// Port of `isListedThreadLineage` from T3 Code. Subagents, side chats and workflow
/// steps live inside another thread's view, never in thread lists.
public func isListedThreadLineage(_ lineage: ThreadLineage?) -> Bool {
    lineage?.relationshipToParent != "subagent"
        && lineage?.sideChat != true
        && lineage?.workflowStep != true
}

/// Port of `subagentAwaitsUser` from T3 Code's agent awareness: a subagent request
/// only the user can answer. The parent agent answers its subagents' questions
/// unless they are user-only, sign-in is not an answer, and a provider-native
/// subagent asks on its parent instead.
public func subagentAwaitsUser(_ thread: ThreadShell) -> Bool {
    guard thread.isSubagent,
          !thread.isProviderNativeSubagent,
          thread.archivedAt == nil,
          thread.activityRunStatus != nil,
          let kind = thread.pendingRequestKind,
          kind != "auth_refresh"
    else { return false }
    return kind != "user_input" || thread.pendingRequestUserOnly == true
}

/// The phase that puts a thread's card on the notch, or nil when it stays off,
/// following T3 Code's `projectThreadAwarenessV2`.
///
/// T3 Code shows a subagent's request on its top-level thread. The notch answers
/// requests on the card's own thread, so here the subagent itself gets the card,
/// and only while it awaits the user. Idle, running, finished and failed
/// subagents stay off the notch.
public func notchListingPhase(of thread: ThreadShell) -> AgentAwarenessPhase? {
    if thread.isSubagent {
        guard subagentAwaitsUser(thread) else { return nil }
        return thread.pendingRequestKind == "user_input" ? .waitingForInput : .waitingForApproval
    }
    guard isListedThreadLineage(thread.lineage) else { return nil }
    return resolveThreadAwarenessPhase(thread)
}
