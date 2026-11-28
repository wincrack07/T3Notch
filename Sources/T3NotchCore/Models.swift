import Foundation

// MARK: - Shell snapshot

public struct ShellSnapshot: Codable, Sendable, Equatable {
    public var snapshotSequence: Int
    public var projects: [ProjectShell]
    public var threads: [ThreadShell]
    public var updatedAt: String

    public init(
        snapshotSequence: Int,
        projects: [ProjectShell],
        threads: [ThreadShell],
        updatedAt: String
    ) {
        self.snapshotSequence = snapshotSequence
        self.projects = projects
        self.threads = threads
        self.updatedAt = updatedAt
    }
}

public struct ProjectShell: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var workspaceRoot: String?
    public var createdAt: String?
    public var updatedAt: String?

    public init(
        id: String,
        title: String,
        workspaceRoot: String? = nil,
        createdAt: String? = nil,
        updatedAt: String? = nil
    ) {
        self.id = id
        self.title = title
        self.workspaceRoot = workspaceRoot
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ModelSelection: Codable, Sendable, Equatable {
    public var instanceId: String?
    public var provider: String?
    public var model: String

    public init(instanceId: String? = nil, provider: String? = nil, model: String) {
        self.instanceId = instanceId
        self.provider = provider
        self.model = model
    }

    public var displayName: String { model }
}

public struct Session: Codable, Sendable, Equatable {
    public var threadId: String?
    public var status: String
    public var providerName: String?
    public var providerInstanceId: String?
    public var runtimeMode: String?
    public var activeTurnId: String?
    public var lastError: String?
    public var updatedAt: String?

    public init(
        threadId: String? = nil,
        status: String,
        providerName: String? = nil,
        providerInstanceId: String? = nil,
        runtimeMode: String? = nil,
        activeTurnId: String? = nil,
        lastError: String? = nil,
        updatedAt: String? = nil
    ) {
        self.threadId = threadId
        self.status = status
        self.providerName = providerName
        self.providerInstanceId = providerInstanceId
        self.runtimeMode = runtimeMode
        self.activeTurnId = activeTurnId
        self.lastError = lastError
        self.updatedAt = updatedAt
    }
}

public struct LatestTurn: Codable, Sendable, Equatable {
    public var turnId: String
    public var state: String
    public var requestedAt: String?
    public var startedAt: String?
    public var completedAt: String?
    public var assistantMessageId: String?

    public init(
        turnId: String,
        state: String,
        requestedAt: String? = nil,
        startedAt: String? = nil,
        completedAt: String? = nil,
        assistantMessageId: String? = nil
    ) {
        self.turnId = turnId
        self.state = state
        self.requestedAt = requestedAt
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.assistantMessageId = assistantMessageId
    }
}

/// Where a thread sits in T3 Code's thread tree. Absent from legacy servers.
public struct ThreadLineage: Codable, Sendable, Equatable {
    public var parentThreadId: String?
    public var rootThreadId: String?
    /// `"subagent"` for a thread a parent agent delegated to, `"fork"` for a fork.
    public var relationshipToParent: String?
    public var sideChat: Bool?
    public var workflowStep: Bool?

    public init(
        parentThreadId: String? = nil,
        rootThreadId: String? = nil,
        relationshipToParent: String? = nil,
        sideChat: Bool? = nil,
        workflowStep: Bool? = nil
    ) {
        self.parentThreadId = parentThreadId
        self.rootThreadId = rootThreadId
        self.relationshipToParent = relationshipToParent
        self.sideChat = sideChat
        self.workflowStep = workflowStep
    }
}

public struct ThreadShell: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var projectId: String
    public var title: String
    public var modelSelection: ModelSelection
    public var runtimeMode: String?
    public var interactionMode: String?
    public var branch: String?
    public var worktreePath: String?
    public var latestTurn: LatestTurn?
    public var createdAt: String?
    public var updatedAt: String
    public var archivedAt: String?
    public var settledAt: String?
    public var session: Session?
    public var latestUserMessageAt: String?
    public var hasPendingApprovals: Bool
    public var hasPendingUserInput: Bool
    public var hasActionableProposedPlan: Bool?
    public var lastError: String?
    public var lineage: ThreadLineage?
    /// Who started the thread, such as `"web"`, `"mcp"` or `"provider"`.
    public var creationSource: String?
    /// Kind of the open runtime request, such as `"command"` or `"user_input"`.
    public var pendingRequestKind: String?
    /// Whether only the user can answer the open request, rather than a parent agent.
    public var pendingRequestUserOnly: Bool?
    /// Status of the run the thread is working on, absent when no run is active.
    public var activityRunStatus: String?
    /// The provider instance that runs the thread (T3 Code's `providerInstanceId`).
    public var providerInstanceId: String?
    /// The newest run, which is the one a failure belongs to.
    public var latestRunId: String?
    /// `usage_limit`, `provider_error`, and so on. Set on v2 shells only.
    public var lastErrorClass: String?
    public var lastErrorCode: String?
    /// When a usage-limited provider accepts runs again, as T3 Code reports it.
    public var usageLimitResetAt: String?

    public init(
        id: String,
        projectId: String,
        title: String,
        modelSelection: ModelSelection,
        runtimeMode: String? = nil,
        interactionMode: String? = nil,
        branch: String? = nil,
        worktreePath: String? = nil,
        latestTurn: LatestTurn? = nil,
        createdAt: String? = nil,
        updatedAt: String,
        archivedAt: String? = nil,
        settledAt: String? = nil,
        session: Session? = nil,
        latestUserMessageAt: String? = nil,
        hasPendingApprovals: Bool = false,
        hasPendingUserInput: Bool = false,
        hasActionableProposedPlan: Bool? = nil,
        lastError: String? = nil,
        lineage: ThreadLineage? = nil,
        creationSource: String? = nil,
        pendingRequestKind: String? = nil,
        pendingRequestUserOnly: Bool? = nil,
        activityRunStatus: String? = nil,
        providerInstanceId: String? = nil,
        latestRunId: String? = nil,
        lastErrorClass: String? = nil,
        lastErrorCode: String? = nil,
        usageLimitResetAt: String? = nil
    ) {
        self.id = id
        self.projectId = projectId
        self.title = title
        self.modelSelection = modelSelection
        self.runtimeMode = runtimeMode
        self.interactionMode = interactionMode
        self.branch = branch
        self.worktreePath = worktreePath
        self.latestTurn = latestTurn
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
        self.settledAt = settledAt
        self.session = session
        self.latestUserMessageAt = latestUserMessageAt
        self.hasPendingApprovals = hasPendingApprovals
        self.hasPendingUserInput = hasPendingUserInput
        self.hasActionableProposedPlan = hasActionableProposedPlan
        self.lastError = lastError
        self.lineage = lineage
        self.creationSource = creationSource
        self.pendingRequestKind = pendingRequestKind
        self.pendingRequestUserOnly = pendingRequestUserOnly
        self.activityRunStatus = activityRunStatus
        self.providerInstanceId = providerInstanceId
        self.latestRunId = latestRunId
        self.lastErrorClass = lastErrorClass
        self.lastErrorCode = lastErrorCode
        self.usageLimitResetAt = usageLimitResetAt
    }
}

// MARK: - Thread detail

public struct ThreadDetailSnapshot: Codable, Sendable, Equatable {
    public var snapshotSequence: Int
    public var thread: ThreadDetail

    public init(snapshotSequence: Int, thread: ThreadDetail) {
        self.snapshotSequence = snapshotSequence
        self.thread = thread
    }
}

public struct ThreadDetail: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var projectId: String
    public var title: String
    public var modelSelection: ModelSelection
    public var runtimeMode: String?
    public var interactionMode: String?
    public var branch: String?
    public var worktreePath: String?
    public var latestTurn: LatestTurn?
    public var createdAt: String?
    public var updatedAt: String
    public var messages: [ThreadMessage]
    public var activities: [ThreadActivity]
    public var session: Session?

    public init(
        id: String,
        projectId: String,
        title: String,
        modelSelection: ModelSelection,
        runtimeMode: String? = nil,
        interactionMode: String? = nil,
        branch: String? = nil,
        worktreePath: String? = nil,
        latestTurn: LatestTurn? = nil,
        createdAt: String? = nil,
        updatedAt: String,
        messages: [ThreadMessage] = [],
        activities: [ThreadActivity] = [],
        session: Session? = nil
    ) {
        self.id = id
        self.projectId = projectId
        self.title = title
        self.modelSelection = modelSelection
        self.runtimeMode = runtimeMode
        self.interactionMode = interactionMode
        self.branch = branch
        self.worktreePath = worktreePath
        self.latestTurn = latestTurn
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
        self.activities = activities
        self.session = session
    }
}

public struct ThreadMessage: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var role: String
    public var text: String
    public var turnId: String?
    public var streaming: Bool?
    public var createdAt: String?
    public var updatedAt: String?

    public init(
        id: String,
        role: String,
        text: String,
        turnId: String? = nil,
        streaming: Bool? = nil,
        createdAt: String? = nil,
        updatedAt: String? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.turnId = turnId
        self.streaming = streaming
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ThreadActivity: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var tone: String?
    public var kind: String
    public var summary: String
    public var payload: JSONValue?
    public var turnId: String?
    public var sequence: Int?
    public var createdAt: String

    public init(
        id: String,
        tone: String? = nil,
        kind: String,
        summary: String,
        payload: JSONValue? = nil,
        turnId: String? = nil,
        sequence: Int? = nil,
        createdAt: String
    ) {
        self.id = id
        self.tone = tone
        self.kind = kind
        self.summary = summary
        self.payload = payload
        self.turnId = turnId
        self.sequence = sequence
        self.createdAt = createdAt
    }
}

// MARK: - Environment descriptor

public struct EnvironmentDescriptor: Codable, Sendable, Equatable {
    public var environmentId: String?
    public var label: String?
    public var platform: EnvironmentPlatform?
    public var serverVersion: String?
    public var auth: AuthDescriptor?

    public init(
        environmentId: String? = nil,
        label: String? = nil,
        platform: EnvironmentPlatform? = nil,
        serverVersion: String? = nil,
        auth: AuthDescriptor? = nil
    ) {
        self.environmentId = environmentId
        self.label = label
        self.platform = platform
        self.serverVersion = serverVersion
        self.auth = auth
    }
}

public struct EnvironmentPlatform: Codable, Sendable, Equatable {
    public var os: String?
    public var arch: String?

    public init(os: String? = nil, arch: String? = nil) {
        self.os = os
        self.arch = arch
    }

    /// "macOS · arm64" style label for the notch header.
    public var displayName: String? {
        let osLabel: String? = switch os {
        case "darwin": "macOS"
        case "win32": "Windows"
        case "linux": "Linux"
        case let other: other
        }
        return [osLabel, arch].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
            .nilIfEmpty
    }
}

extension String {
    public var nilIfEmpty: String? { isEmpty ? nil : self }
}

public struct AuthDescriptor: Codable, Sendable, Equatable {
    public var policy: String?
    public var bootstrapMethods: [String]?
    public var sessionMethods: [String]?
    public var sessionCookieName: String?

    public init(
        policy: String? = nil,
        bootstrapMethods: [String]? = nil,
        sessionMethods: [String]? = nil,
        sessionCookieName: String? = nil
    ) {
        self.policy = policy
        self.bootstrapMethods = bootstrapMethods
        self.sessionMethods = sessionMethods
        self.sessionCookieName = sessionCookieName
    }
}

// MARK: - Dispatch

public enum ApprovalDecision: String, Codable, Sendable {
    case accept
    case acceptForSession
    case decline
    case cancel
}

public enum DispatchCommand: Encodable, Sendable {
    case approvalRespond(
        commandId: String,
        threadId: String,
        requestId: String,
        decision: ApprovalDecision,
        createdAt: String
    )
    case userInputRespond(
        commandId: String,
        threadId: String,
        requestId: String,
        answers: [String: JSONValue],
        createdAt: String
    )
    case turnInterrupt(
        commandId: String,
        threadId: String,
        turnId: String?,
        createdAt: String
    )
    /// Settles a thread in T3 Code (`thread.settle`). `expectedLatestRunId` makes
    /// the server refuse when another run has started since the notch looked.
    case threadSettle(
        commandId: String,
        threadId: String,
        expectedLatestRunId: String?
    )
    /// Arms a usage-limited run to resume at its reset (`thread.metadata.update`
    /// with `limitRecovery`).
    case limitRecoveryArm(
        commandId: String,
        threadId: String,
        runId: String,
        resetAt: String
    )
    /// Starts a new run on a usage-limited thread, on the given model selection
    /// (`message.dispatch` with `manualContinuationOfRunId`).
    case usageLimitContinuation(
        commandId: String,
        messageId: String,
        threadId: String,
        runId: String,
        modelSelection: ModelSelection
    )

    /// Whether T3 Code only accepts this command over the v2 `/ws` path.
    /// Legacy servers do not know these commands, so callers must not send them there.
    public var requiresOrchestrationV2: Bool {
        switch self {
        case .approvalRespond, .userInputRespond, .turnInterrupt: false
        case .threadSettle, .limitRecoveryArm, .usageLimitContinuation: true
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case commandId
        case threadId
        case requestId
        case decision
        case answers
        case turnId
        case createdAt
        case expectedLatestRunId
        case limitRecovery
        case messageId
        case text
        case attachments
        case createdBy
        case creationSource
        case manualContinuationOfRunId
        case modelSelection
        case dispatchMode
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .approvalRespond(commandId, threadId, requestId, decision, createdAt):
            try container.encode("thread.approval.respond", forKey: .type)
            try container.encode(commandId, forKey: .commandId)
            try container.encode(threadId, forKey: .threadId)
            try container.encode(requestId, forKey: .requestId)
            try container.encode(decision, forKey: .decision)
            try container.encode(createdAt, forKey: .createdAt)
        case let .userInputRespond(commandId, threadId, requestId, answers, createdAt):
            try container.encode("thread.user-input.respond", forKey: .type)
            try container.encode(commandId, forKey: .commandId)
            try container.encode(threadId, forKey: .threadId)
            try container.encode(requestId, forKey: .requestId)
            try container.encode(answers, forKey: .answers)
            try container.encode(createdAt, forKey: .createdAt)
        case let .turnInterrupt(commandId, threadId, turnId, createdAt):
            try container.encode("thread.turn.interrupt", forKey: .type)
            try container.encode(commandId, forKey: .commandId)
            try container.encode(threadId, forKey: .threadId)
            try container.encodeIfPresent(turnId, forKey: .turnId)
            try container.encode(createdAt, forKey: .createdAt)
        case let .threadSettle(commandId, threadId, expectedLatestRunId):
            try container.encode("thread.settle", forKey: .type)
            try container.encode(commandId, forKey: .commandId)
            try container.encode(threadId, forKey: .threadId)
            try container.encodeIfPresent(expectedLatestRunId, forKey: .expectedLatestRunId)
        case let .limitRecoveryArm(commandId, threadId, runId, resetAt):
            try container.encode("thread.metadata.update", forKey: .type)
            try container.encode(commandId, forKey: .commandId)
            try container.encode(threadId, forKey: .threadId)
            try container.encode(
                LimitRecoveryArm(runId: runId, resetAt: resetAt, autoResume: true),
                forKey: .limitRecovery
            )
        case let .usageLimitContinuation(commandId, messageId, threadId, runId, modelSelection):
            try container.encode("message.dispatch", forKey: .type)
            try container.encode(commandId, forKey: .commandId)
            try container.encode(messageId, forKey: .messageId)
            try container.encode(threadId, forKey: .threadId)
            try container.encode("", forKey: .text)
            try container.encode([JSONValue](), forKey: .attachments)
            try container.encode("user", forKey: .createdBy)
            try container.encode("web", forKey: .creationSource)
            try container.encode(runId, forKey: .manualContinuationOfRunId)
            try container.encode(
                ContinuationModelSelection(
                    instanceId: modelSelection.instanceId,
                    model: modelSelection.model
                ),
                forKey: .modelSelection
            )
            try container.encode(["type": "start_immediately"], forKey: .dispatchMode)
        }
    }
}

/// The wire shape of `thread.metadata.update.limitRecovery`.
struct LimitRecoveryArm: Encodable, Equatable {
    let runId: String
    let resetAt: String
    let autoResume: Bool
}

/// Only the fields T3 Code's `ModelSelection` reads from a caller. Options such
/// as reasoning effort are left for the server to default.
struct ContinuationModelSelection: Encodable, Equatable {
    let instanceId: String?
    let model: String
}

public struct DispatchResult: Codable, Sendable, Equatable {
    public var sequence: Int?
    public var accepted: Bool?
    public var ok: Bool?

    public init(sequence: Int? = nil, accepted: Bool? = nil, ok: Bool? = nil) {
        self.sequence = sequence
        self.accepted = accepted
        self.ok = ok
    }
}
