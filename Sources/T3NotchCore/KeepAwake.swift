import Foundation

/// A keep-awake session started by hand, as in Amphetamine.
public enum KeepAwakeSession: Equatable, Sendable {
    case indefinitely
    case until(Date)

    public func hasEnded(at now: Date) -> Bool {
        if case let .until(end) = self { return end <= now }
        return false
    }
}

public struct PowerSourceState: Equatable, Sendable {
    public var onBattery: Bool
    /// 0 to 100, or nil on a Mac without a battery.
    public var batteryPercent: Int?

    public init(onBattery: Bool, batteryPercent: Int?) {
        self.onBattery = onBattery
        self.batteryPercent = batteryPercent
    }
}

public struct KeepAwakeConfiguration: Equatable, Sendable {
    public var whileAgentsWork: Bool
    public var lidClosed: Bool
    public var keepDisplayOn: Bool
    /// On battery, keeping awake stops at or below this percentage. 0 never stops.
    public var batteryFloor: Int

    public init(whileAgentsWork: Bool, lidClosed: Bool, keepDisplayOn: Bool, batteryFloor: Int) {
        self.whileAgentsWork = whileAgentsWork
        self.lidClosed = lidClosed
        self.keepDisplayOn = keepDisplayOn
        self.batteryFloor = batteryFloor
    }
}

public struct KeepAwakeDecision: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case session
        case agents
    }

    /// Why the Mac is being kept awake, or nil when it may sleep.
    public var reason: Reason?
    public var keepDisplayOn: Bool
    public var lidClosed: Bool
    /// A session or working agents would keep it awake, but the battery is too low.
    public var stoppedForBattery: Bool

    public var isActive: Bool { reason != nil }

    public static let off = KeepAwakeDecision(
        reason: nil,
        keepDisplayOn: false,
        lidClosed: false,
        stoppedForBattery: false
    )
}

/// How long the hold outlasts the last run, as in T3 Code's own keep-awake, so the
/// Mac does not sleep between one turn and the next.
public let keepAwakeAgentGrace: TimeInterval = 60

/// A session wins over the agent trigger. Either one stops on battery at the floor,
/// so a Mac shut in a bag does not run itself flat.
public func decideKeepAwake(
    _ configuration: KeepAwakeConfiguration,
    session: KeepAwakeSession?,
    agentsLastWorkedAt: Date?,
    power: PowerSourceState?,
    now: Date
) -> KeepAwakeDecision {
    let reason: KeepAwakeDecision.Reason
    if let session, !session.hasEnded(at: now) {
        reason = .session
    } else if configuration.whileAgentsWork,
              let worked = agentsLastWorkedAt,
              now.timeIntervalSince(worked) < keepAwakeAgentGrace
    {
        reason = .agents
    } else {
        return .off
    }

    if configuration.batteryFloor > 0,
       let power, power.onBattery,
       let percent = power.batteryPercent,
       percent <= configuration.batteryFloor
    {
        var stopped = KeepAwakeDecision.off
        stopped.stoppedForBattery = true
        return stopped
    }

    return KeepAwakeDecision(
        reason: reason,
        keepDisplayOn: configuration.keepDisplayOn,
        lidClosed: configuration.lidClosed,
        stoppedForBattery: false
    )
}

/// Whether a thread has a run in progress, by T3 Code's own keep-awake rule: a run
/// that is preparing, starting or running. A run waiting on the user does not count.
/// Servers without run status fall back to the thread's phase.
public func threadKeepsMacAwake(_ thread: ThreadShell) -> Bool {
    if let status = thread.activityRunStatus {
        return ["preparing", "starting", "running"].contains(status)
    }
    switch resolveThreadAwarenessPhase(thread) {
    case .running, .starting: return true
    default: return false
    }
}
