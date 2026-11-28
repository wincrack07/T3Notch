import Foundation

// A provider that runs out of usage fails every run on it within seconds. These
// helpers turn that burst into one notice per (provider, reset), and build the
// v2 commands that resume or move the stopped threads.

/// One provider that stopped on its usage limit, with every failed thread it stopped.
public struct UsageLimitNotice: Sendable, Equatable, Identifiable {
    public let providerInstanceId: String
    public let resetAt: String
    /// Every failed thread on this provider and reset, including native subagents.
    public let threads: [ThreadShell]

    public var id: String {
        Self.key(providerInstanceId: providerInstanceId, resetAt: resetAt)
    }

    public static func key(providerInstanceId: String, resetAt: String) -> String {
        "\(providerInstanceId)|\(resetAt)"
    }

    public var resetDate: Date? {
        usageLimitDate(resetAt)
    }

    /// The threads a command can reach. T3 Code refuses commands on native provider subagents.
    public var actionableThreads: [ThreadShell] {
        threads.filter { $0.isProviderNativeSubagent != true }
    }

    /// Resume-at-reset needs a reset still ahead and a thread the server will arm.
    public func canResumeAtReset(now: Date) -> Bool {
        guard !actionableThreads.isEmpty, let resetDate else { return false }
        return resetDate > now
    }

    public var canSwitchProvider: Bool {
        !actionableThreads.isEmpty
    }
}

/// Whether a thread stopped because its provider ran out of usage. A settled
/// thread is one the user already handled in T3 Code, so it is not a notice.
public func isUsageLimitFailure(_ thread: ThreadShell) -> Bool {
    thread.lastErrorClass == "usage_limit"
        && thread.settledAt == nil
        && thread.archivedAt == nil
        && thread.latestRunId != nil
        && thread.usageLimitResetAt != nil
        && usageLimitProviderInstanceId(of: thread) != nil
        && resolveThreadAwarenessPhase(thread) == .failed
}

/// Groups the usage-limit failures in `threads` into one notice per (provider, reset).
/// Pass the whole shell's `threads`, not the active ones: a hidden subagent can
/// hold the failure.
public func usageLimitNotices(in threads: [ThreadShell]) -> [UsageLimitNotice] {
    let failures = threads.compactMap { thread -> (providerInstanceId: String, resetAt: String, thread: ThreadShell)? in
        guard isUsageLimitFailure(thread),
              let providerInstanceId = usageLimitProviderInstanceId(of: thread),
              let resetAt = thread.usageLimitResetAt
        else { return nil }
        return (providerInstanceId, resetAt, thread)
    }
    let grouped = Dictionary(grouping: failures) {
        UsageLimitNotice.key(providerInstanceId: $0.providerInstanceId, resetAt: $0.resetAt)
    }
    return grouped.values.map { group in
        UsageLimitNotice(
            providerInstanceId: group[0].providerInstanceId,
            resetAt: group[0].resetAt,
            threads: group.map(\.thread)
        )
    }
    .sorted { lhs, rhs in
        (lhs.resetAt, lhs.providerInstanceId) < (rhs.resetAt, rhs.providerInstanceId)
    }
}

/// The notices to show: not acted on or dismissed, and their reset still ahead.
/// Once the reset passes, a notice retires on its own, so it never pins the
/// panel. A later failure carries a later reset and so becomes a new notice.
public func pendingUsageLimitNotices(
    in threads: [ThreadShell],
    store: UsageLimitNoticeStore,
    now: Date = .now
) -> [UsageLimitNotice] {
    usageLimitNotices(in: threads).filter { notice in
        guard !store.isHandled(notice.id), let resetDate = notice.resetDate else { return false }
        return resetDate > now
    }
}

/// Remembers which usage-limit notices were announced, and which the user acted
/// on or dismissed, so a notice opens the panel once and never returns once handled.
public final class UsageLimitNoticeStore {
    private let defaults: UserDefaults
    private let handledKey: String
    private let announcedKey: String
    private let limit = 500
    private var handled: [String]
    private var announced: [String]

    public init(defaults: UserDefaults = .standard, keyPrefix: String = "usageLimitNotice") {
        self.defaults = defaults
        handledKey = "\(keyPrefix).handled"
        announcedKey = "\(keyPrefix).announced"
        handled = defaults.stringArray(forKey: handledKey) ?? []
        announced = defaults.stringArray(forKey: announcedKey) ?? []
    }

    public func isHandled(_ noticeId: String) -> Bool {
        handled.contains(noticeId)
    }

    public func markHandled(_ noticeId: String) {
        guard !handled.contains(noticeId) else { return }
        handled = Self.appending(noticeId, to: handled, limit: limit)
        defaults.set(handled, forKey: handledKey)
    }

    public func isAnnounced(_ noticeId: String) -> Bool {
        announced.contains(noticeId)
    }

    public func markAnnounced(_ noticeId: String) {
        guard !announced.contains(noticeId) else { return }
        announced = Self.appending(noticeId, to: announced, limit: limit)
        defaults.set(announced, forKey: announcedKey)
    }

    private static func appending(_ value: String, to list: [String], limit: Int) -> [String] {
        var list = list + [value]
        if list.count > limit {
            list.removeFirst(list.count - limit)
        }
        return list
    }
}

/// `thread.metadata.update` that arms a usage-limited run to resume at its reset.
/// Nil when the server would refuse: the thread must still be failed on that
/// run, unsettled, and the reset must still be ahead.
public func resumeAtResetCommand(
    for thread: ThreadShell,
    threadId: String,
    commandId: String,
    now: Date
) -> DispatchCommand? {
    guard isUsageLimitFailure(thread),
          thread.isProviderNativeSubagent != true,
          let runId = thread.latestRunId,
          let resetAt = thread.usageLimitResetAt,
          let resetDate = usageLimitDate(resetAt),
          resetDate > now
    else { return nil }
    return .limitRecoveryArm(commandId: commandId, threadId: threadId, runId: runId, resetAt: resetAt)
}

/// `message.dispatch` that starts a new run on a usage-limited thread, on another
/// model selection. Nil when the thread is not a usage-limited failure.
public func providerSwitchCommand(
    for thread: ThreadShell,
    threadId: String,
    to selection: ModelSelection,
    commandId: String,
    messageId: String
) -> DispatchCommand? {
    guard isUsageLimitFailure(thread),
          thread.isProviderNativeSubagent != true,
          let runId = thread.latestRunId
    else { return nil }
    return .usageLimitContinuation(
        commandId: commandId,
        messageId: messageId,
        threadId: threadId,
        runId: runId,
        modelSelection: selection
    )
}

/// A provider instance and model seen on a thread in the shell, offered as a target.
public struct ProviderSwitchChoice: Sendable, Equatable, Identifiable {
    public let selection: ModelSelection

    public var id: String {
        "\(selection.instanceId ?? "")|\(selection.model)"
    }
}

/// Provider instances and models seen across the shell's threads, minus the
/// instance that stopped. The list needs no scope beyond orchestration read.
public func providerSwitchChoices(
    in threads: [ThreadShell],
    excluding providerInstanceId: String
) -> [ProviderSwitchChoice] {
    var seen: Set<String> = []
    var choices: [ProviderSwitchChoice] = []
    for thread in threads {
        guard let instanceId = thread.modelSelection.instanceId ?? thread.providerInstanceId,
              instanceId != providerInstanceId,
              let model = thread.modelSelection.model.nilIfEmpty
        else { continue }
        let choice = ProviderSwitchChoice(
            selection: ModelSelection(instanceId: instanceId, model: model)
        )
        if seen.insert(choice.id).inserted {
            choices.append(choice)
        }
    }
    return choices.sorted { lhs, rhs in
        (lhs.selection.instanceId ?? "", lhs.selection.model)
            < (rhs.selection.instanceId ?? "", rhs.selection.model)
    }
}

private func usageLimitProviderInstanceId(of thread: ThreadShell) -> String? {
    (thread.providerInstanceId ?? thread.modelSelection.instanceId)?.nilIfEmpty
}

private func usageLimitDate(_ string: String) -> Date? {
    (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string))
        ?? (try? Date.ISO8601FormatStyle().parse(string))
}
