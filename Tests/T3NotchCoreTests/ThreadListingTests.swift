import Foundation
import Testing
@testable import T3NotchCore

struct ThreadListingTests {
    private let root = "root"
    private let subagentOfRoot = #"{"parentThreadId":"root","rootThreadId":"root","relationshipToParent":"subagent"}"#
    private let question = #"{"id":"question","kind":"user_input","createdAt":"2026-11-21T12:00:00Z"}"#
    private let userOnlyQuestion = #"{"id":"secret","kind":"user_input","userOnly":true,"createdAt":"2026-11-21T12:00:00Z"}"#
    private let approval = #"{"id":"approval","kind":"command","createdAt":"2026-11-21T12:00:00Z"}"#
    private let signIn = #"{"id":"sign-in","kind":"auth_refresh","createdAt":"2026-11-21T12:00:00Z"}"#

    @Test func lineageAndCreationSourceDecodeFromTheShell() throws {
        let child = try decodeThread(
            "child", status: "waiting", request: question,
            lineage: subagentOfRoot, creationSource: #""mcp""#
        )
        #expect(child.lineage == ThreadLineage(
            parentThreadId: "root", rootThreadId: "root", relationshipToParent: "subagent"
        ))
        #expect(child.creationSource == "mcp")
        #expect(child.pendingRequestKind == "user_input")
        #expect(child.isSubagent)
        #expect(!child.isProviderNativeSubagent)
    }

    @Test func legacyThreadsWithoutLineageStillDecodeAsRoots() throws {
        let legacy = try decodeThread("legacy", status: "running", run: true)
        #expect(legacy.lineage == nil)
        #expect(legacy.creationSource == nil)
        #expect(legacy.pendingRequestKind == nil)
        #expect(!legacy.isSubagent)
        #expect(notchListingPhase(of: legacy) == .running)
    }

    @Test func rootThreadsAreListedByTheirOwnPhase() throws {
        let running = try decodeThread(root, status: "running", run: true)
        let finished = try decodeThread(root, status: "completed", run: true)
        let idle = try decodeThread(root, status: "idle")
        #expect(notchListingPhase(of: running) == .running)
        #expect(notchListingPhase(of: finished) == .completed)
        #expect(notchListingPhase(of: idle) == nil)
    }

    @Test func idleCompletedAndFailedSubagentsStayOffTheNotch() throws {
        let idle = try decodeThread("idle", lineage: subagentOfRoot)
        let running = try decodeThread("running", status: "running", run: true, lineage: subagentOfRoot)
        let completed = try decodeThread("done", status: "completed", run: true, lineage: subagentOfRoot)
        let failed = try decodeThread("broken", status: "failed", run: true, lineage: subagentOfRoot)
        for child in [idle, running, completed, failed] {
            #expect(notchListingPhase(of: child) == nil, "\(child.id) should stay off the notch")
        }
    }

    @Test func subagentQuestionTheParentAgentAnswersStaysOff() throws {
        let child = try decodeThread(
            "child", status: "waiting", activity: "waiting", request: question, lineage: subagentOfRoot
        )
        #expect(!subagentAwaitsUser(child))
        #expect(notchListingPhase(of: child) == nil)
    }

    @Test func subagentWaitingForUserOnlyInputIsListed() throws {
        let child = try decodeThread(
            "child", status: "waiting", activity: "waiting", request: userOnlyQuestion, lineage: subagentOfRoot
        )
        #expect(child.pendingRequestUserOnly == true)
        #expect(notchListingPhase(of: child) == .waitingForInput)
    }

    @Test func subagentWaitingForApprovalIsListed() throws {
        let child = try decodeThread(
            "child", status: "running", run: true, activity: "running", request: approval, lineage: subagentOfRoot
        )
        #expect(notchListingPhase(of: child) == .waitingForApproval)
    }

    @Test func subagentRequestWithoutAnActiveRunStaysOff() throws {
        let child = try decodeThread(
            "child", status: "running", run: true, request: approval, lineage: subagentOfRoot
        )
        #expect(notchListingPhase(of: child) == nil)
    }

    @Test func archivedSubagentStaysOff() throws {
        var child = try decodeThread(
            "child", status: "running", run: true, activity: "running", request: approval, lineage: subagentOfRoot
        )
        child.archivedAt = "2026-11-21T12:01:00Z"
        #expect(notchListingPhase(of: child) == nil)
    }

    @Test func subagentSignInIsNotAnAnswerSoItStaysOff() throws {
        let child = try decodeThread(
            "child", status: "waiting", activity: "waiting", request: signIn, lineage: subagentOfRoot
        )
        #expect(notchListingPhase(of: child) == nil)
    }

    @Test func providerNativeSubagentIsNeverListed() throws {
        let child = try decodeThread(
            "child", status: "waiting", activity: "waiting", request: approval,
            lineage: subagentOfRoot, creationSource: #""provider""#
        )
        #expect(child.isProviderNativeSubagent)
        #expect(notchListingPhase(of: child) == nil)
    }

    @Test func parentKeepsItsOwnPhaseWhileAChildWaits() throws {
        let parent = try decodeThread(root, status: "running", run: true, activity: "running")
        #expect(notchListingPhase(of: parent) == .running)
    }

    @Test func sideChatsAndWorkflowStepsAreNotListed() throws {
        let sideChat = try decodeThread(
            "chat", status: "running", run: true,
            lineage: #"{"parentThreadId":null,"rootThreadId":"chat","sideChat":true}"#
        )
        let step = try decodeThread(
            "step", status: "running", run: true,
            lineage: #"{"parentThreadId":null,"rootThreadId":"step","workflowStep":true}"#
        )
        #expect(notchListingPhase(of: sideChat) == nil)
        #expect(notchListingPhase(of: step) == nil)
    }

    @Test func listedLineageRule() {
        #expect(isListedThreadLineage(nil))
        #expect(isListedThreadLineage(ThreadLineage(rootThreadId: "a", relationshipToParent: "fork")))
        #expect(!isListedThreadLineage(ThreadLineage(relationshipToParent: "subagent")))
        #expect(!isListedThreadLineage(ThreadLineage(sideChat: true)))
        #expect(!isListedThreadLineage(ThreadLineage(workflowStep: true)))
    }

    private func decodeThread(
        _ id: String,
        status: String = "idle",
        run: Bool = false,
        activity: String? = nil,
        request: String = "null",
        lineage: String = "null",
        creationSource: String = "null",
        updatedAt: String = "2026-11-21T12:00:00Z"
    ) throws -> ThreadShell {
        let runField = (run ? #""latestRunId":"run","# : "")
            + (activity.map { #""activityRunStatus":"\#($0)","# } ?? "")
        let data = Data("""
        {"snapshotSequence":1,"projects":[],"threads":[{
          "id":"\(id)","projectId":"project","title":"Test","modelSelection":{"model":"test"},
          "updatedAt":"\(updatedAt)",\(runField)
          "status":"\(status)","pendingRuntimeRequest":\(request),
          "lineage":\(lineage),"creationSource":\(creationSource)
        }]}
        """.utf8)
        return try #require(JSONDecoder().decode(OrchestrationV2Shell.self, from: data).snapshot.threads.first)
    }
}
