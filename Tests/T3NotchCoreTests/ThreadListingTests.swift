import Foundation
import Testing
@testable import T3NotchCore

struct ThreadListingTests {
    private let root = "root"
    private let subagentOfRoot = #"{"parentThreadId":"root","rootThreadId":"root","relationshipToParent":"subagent"}"#
    private let question = #"{"id":"question","kind":"user_input","createdAt":"2026-11-21T12:00:00Z"}"#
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

    @Test func subagentWaitingForUserInputIsListed() throws {
        let child = try decodeThread(
            "child", status: "waiting", request: question, lineage: subagentOfRoot
        )
        #expect(notchListingPhase(of: child) == .waitingForInput)
    }

    @Test func subagentWaitingForApprovalIsListed() throws {
        let child = try decodeThread(
            "child", status: "running", run: true, request: approval, lineage: subagentOfRoot
        )
        #expect(notchListingPhase(of: child) == .waitingForApproval)
    }

    @Test func subagentSignInIsNotAnAnswerSoItStaysOff() throws {
        let child = try decodeThread(
            "child", status: "waiting", request: signIn, lineage: subagentOfRoot
        )
        #expect(notchListingPhase(of: child) == nil)
    }

    @Test func providerNativeSubagentIsNeverListed() throws {
        let child = try decodeThread(
            "child", status: "waiting", request: question,
            lineage: subagentOfRoot, creationSource: #""provider""#
        )
        #expect(child.isProviderNativeSubagent)
        #expect(notchListingPhase(of: child) == nil)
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

    @Test func childRequestSurfacesOnItsTopLevelThread() throws {
        let parent = try decodeThread(root)
        let child = try decodeThread(
            "child", status: "waiting", request: question, lineage: subagentOfRoot
        )
        let threads = [parent, child]
        let pending = pendingSubagentRequests(in: threads) { $0.lineage?.parentThreadId }
        let request = try #require(pending[root])
        #expect(request.threadId == "child")
        #expect(request.phase == .waitingForInput)
        #expect(notchListingPhase(of: parent, pendingChild: request) == .waitingForInput)
        #expect(notchListingPhase(of: child) == .waitingForInput)
    }

    @Test func childRequestSurfacesThroughNestedSubagentsToTheTopLevelThread() throws {
        let parent = try decodeThread(root)
        let middle = try decodeThread(
            "middle", lineage: #"{"parentThreadId":"root","rootThreadId":"root","relationshipToParent":"subagent"}"#
        )
        let leaf = try decodeThread(
            "leaf", status: "running", run: true, request: approval,
            lineage: #"{"parentThreadId":"middle","rootThreadId":"root","relationshipToParent":"subagent"}"#
        )
        let pending = pendingSubagentRequests(in: [parent, middle, leaf]) { $0.lineage?.parentThreadId }
        #expect(pending.keys.sorted() == [root])
        #expect(pending[root]?.threadId == "leaf")
        #expect(pending[root]?.phase == .waitingForApproval)
        #expect(notchListingPhase(of: middle) == nil)
    }

    @Test func childWhoseParentIsUnknownStillListsItself() throws {
        let orphan = try decodeThread(
            "orphan", status: "waiting", request: question,
            lineage: #"{"parentThreadId":"gone","rootThreadId":"gone","relationshipToParent":"subagent"}"#
        )
        let pending = pendingSubagentRequests(in: [orphan]) { $0.lineage?.parentThreadId }
        #expect(pending.isEmpty)
        #expect(notchListingPhase(of: orphan) == .waitingForInput)
    }

    @Test func providerNativeRequestDoesNotSurfaceOnTheParent() throws {
        let parent = try decodeThread(root)
        let child = try decodeThread(
            "child", status: "waiting", request: question,
            lineage: subagentOfRoot, creationSource: #""provider""#
        )
        let pending = pendingSubagentRequests(in: [parent, child]) { $0.lineage?.parentThreadId }
        #expect(pending.isEmpty)
    }

    @Test func aThreadsOwnRequestWinsOverAChildsRequest() throws {
        let parent = try decodeThread(root, status: "waiting", request: approval)
        let child = try decodeThread(
            "child", status: "waiting", request: question, lineage: subagentOfRoot
        )
        let pending = pendingSubagentRequests(in: [parent, child]) { $0.lineage?.parentThreadId }
        #expect(notchListingPhase(of: parent, pendingChild: pending[root]) == .waitingForApproval)
    }

    @Test func finishedParentIsListedWhileAChildWaits() throws {
        let parent = try decodeThread(root, status: "completed", run: true)
        let child = try decodeThread(
            "child", status: "waiting", request: approval, lineage: subagentOfRoot
        )
        let pending = pendingSubagentRequests(in: [parent, child]) { $0.lineage?.parentThreadId }
        #expect(notchListingPhase(of: parent, pendingChild: pending[root]) == .waitingForApproval)
    }

    @Test func newestChildRequestWinsOnATopLevelThread() throws {
        let parent = try decodeThread(root)
        let older = try decodeThread(
            "older", status: "waiting", request: question, lineage: subagentOfRoot,
            updatedAt: "2026-11-21T12:00:00Z"
        )
        let newer = try decodeThread(
            "newer", status: "running", run: true, request: approval, lineage: subagentOfRoot,
            updatedAt: "2026-11-21T12:05:00Z"
        )
        let pending = pendingSubagentRequests(in: [parent, older, newer]) { $0.lineage?.parentThreadId }
        #expect(pending[root]?.threadId == "newer")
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
        request: String = "null",
        lineage: String = "null",
        creationSource: String = "null",
        updatedAt: String = "2026-11-21T12:00:00Z"
    ) throws -> ThreadShell {
        let runField = run ? #""latestRunId":"run","# : ""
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
