import Foundation
import Testing
@testable import T3NotchCore

struct UsageLimitNoticeTests {
    private let resetAt = "2026-11-27T18:55:37.000Z"

    @Test func sampleFailureDecodesItsLimitFields() throws {
        let threads = try decodeThreads([
            failedThread(id: "failed", settled: true, runId: "run:failed:ordinal:1"),
        ])
        let thread = try #require(threads.first)
        #expect(thread.lastErrorClass == "usage_limit")
        #expect(thread.lastErrorCode == "usageLimitExceeded")
        #expect(thread.usageLimitResetAt == resetAt)
        #expect(thread.providerInstanceId == "codex")
        #expect(thread.latestRunId == "run:failed:ordinal:1")
        #expect(thread.isProviderNativeSubagent == false)
        #expect(resolveThreadAwarenessPhase(thread) == .failed)
    }

    @Test func settledFailuresAreNotNotices() throws {
        let threads = try decodeThreads([failedThread(id: "settled", settled: true)])
        #expect(isUsageLimitFailure(threads[0]) == false)
        #expect(usageLimitNotices(in: threads).isEmpty)
    }

    @Test func aBurstOnOneProviderAndResetIsOneNotice() throws {
        let threads = try decodeThreads([
            failedThread(id: "a"),
            failedThread(id: "b"),
            failedThread(id: "c"),
            failedThread(id: "other", provider: "claudeAgent"),
        ])
        let notices = usageLimitNotices(in: threads)
        #expect(notices.count == 2)
        let codex = try #require(notices.first { $0.providerInstanceId == "codex" })
        #expect(codex.resetAt == resetAt)
        #expect(codex.threads.map(\.id) == ["a", "b", "c"])
        #expect(codex.id == "codex|\(resetAt)")
    }

    @Test func aDifferentResetIsADifferentNotice() throws {
        let threads = try decodeThreads([
            failedThread(id: "early", resetAt: "2026-11-27T18:00:00.000Z"),
            failedThread(id: "late", resetAt: "2026-11-27T20:00:00.000Z"),
        ])
        let notices = usageLimitNotices(in: threads)
        #expect(notices.map(\.resetAt) == ["2026-11-27T18:00:00.000Z", "2026-11-27T20:00:00.000Z"])
    }

    @Test func aHiddenNativeSubagentStillCountsButIsNotActionable() throws {
        let threads = try decodeThreads([
            failedThread(
                id: "child",
                creationSource: "provider",
                relationship: "subagent"
            ),
        ])
        let notice = try #require(usageLimitNotices(in: threads).first)
        #expect(notice.threads.count == 1)
        #expect(notice.actionableThreads.isEmpty)
        #expect(notice.canSwitchProvider == false)
        #expect(notice.canResumeAtReset(now: try instant("2026-11-27T18:00:00Z")) == false)
    }

    @Test func liveArchivedAndOtherErrorsAreIgnored() throws {
        let threads = try decodeThreads([
            failedThread(id: "provider-error", errorClass: "provider_error"),
            failedThread(id: "running", status: "running"),
            failedThread(id: "archived", archived: true),
        ])
        #expect(threads.allSatisfy { !isUsageLimitFailure($0) })
        #expect(usageLimitNotices(in: threads).isEmpty)
    }

    @Test func handledNoticesStayHandledAcrossStores() throws {
        let suite = "UsageLimitNoticeTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let threads = try decodeThreads([failedThread(id: "a"), failedThread(id: "b")])
        let id = "codex|\(resetAt)"

        let before = try instant("2026-11-27T18:00:00Z")
        let first = UsageLimitNoticeStore(defaults: defaults)
        #expect(pendingUsageLimitNotices(in: threads, store: first, now: before).count == 1)
        #expect(first.isAnnounced(id) == false)
        first.markAnnounced(id)
        first.markHandled(id)

        let relaunched = UsageLimitNoticeStore(defaults: defaults)
        #expect(relaunched.isAnnounced(id))
        #expect(relaunched.isHandled(id))
        #expect(pendingUsageLimitNotices(in: threads, store: relaunched, now: before).isEmpty)
    }

    @Test func noticesRetireOnceTheirResetPasses() throws {
        let suite = "UsageLimitNoticeTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UsageLimitNoticeStore(defaults: defaults)
        let threads = try decodeThreads([failedThread(id: "a")])

        let beforeReset = try instant("2026-11-27T18:55:00Z")
        let afterReset = try instant("2026-11-27T18:56:00Z")
        #expect(pendingUsageLimitNotices(in: threads, store: store, now: beforeReset).count == 1)
        #expect(pendingUsageLimitNotices(in: threads, store: store, now: afterReset).isEmpty)
        // Retired, not handled: it is not marked as acted on.
        #expect(store.isHandled("codex|\(resetAt)") == false)
    }

    @Test func resumeAtResetArmsTheFailedRunOnlyWhileTheResetIsAhead() throws {
        let threads = try decodeThreads([failedThread(id: "a", runId: "run:a:ordinal:1")])
        let thread = try #require(threads.first)

        let before = try instant("2026-11-27T18:00:00Z")
        let command = try #require(resumeAtResetCommand(
            for: thread, threadId: "a", commandId: "command", now: before
        ))
        let frame = try OrchestrationV2CommandFrame(command: command)
        #expect(frame.payload["type"] == .string("thread.metadata.update"))
        #expect(frame.payload["threadId"] == .string("a"))
        #expect(frame.payload["limitRecovery"] == .object([
            "runId": .string("run:a:ordinal:1"),
            "resetAt": .string(resetAt),
            "autoResume": .bool(true),
        ]))

        let after = try instant("2026-11-27T19:00:00Z")
        #expect(resumeAtResetCommand(for: thread, threadId: "a", commandId: "c", now: after) == nil)
    }

    @Test func resumeAtResetIsNotOfferedForSettledThreads() throws {
        let threads = try decodeThreads([failedThread(id: "a", settled: true)])
        let before = try instant("2026-11-27T18:00:00Z")
        #expect(resumeAtResetCommand(for: threads[0], threadId: "a", commandId: "c", now: before) == nil)
    }

    @Test func switchProviderOffersOtherInstancesAndStartsARunOnTheChosenModel() throws {
        let threads = try decodeThreads([
            failedThread(id: "a", runId: "run:a:ordinal:1"),
            failedThread(id: "b", provider: "claudeAgent", runId: "run:b:ordinal:1"),
        ])
        let choices = providerSwitchChoices(in: threads, excluding: "codex")
        #expect(choices.map(\.selection.instanceId) == ["claudeAgent"])
        let choice = try #require(choices.first)
        #expect(choice.selection.model == "gpt-6.1-terra")

        let command = try #require(providerSwitchCommand(
            for: threads[0],
            threadId: "a",
            to: ModelSelection(instanceId: "claudeAgent", model: "claude-opus-5-5"),
            commandId: "command",
            messageId: "message"
        ))
        let payload = try OrchestrationV2CommandFrame(command: command).payload
        #expect(payload["type"] == .string("message.dispatch"))
        #expect(payload["manualContinuationOfRunId"] == .string("run:a:ordinal:1"))
        #expect(payload["messageId"] == .string("message"))
        #expect(payload["text"] == .string(""))
        #expect(payload["createdBy"] == .string("user"))
        #expect(payload["dispatchMode"] == .object(["type": .string("start_immediately")]))
        #expect(payload["modelSelection"] == .object([
            "instanceId": .string("claudeAgent"),
            "model": .string("claude-opus-5-5"),
        ]))
    }

    @Test func providerChoicesAreDistinctAndSorted() throws {
        let threads = try decodeThreads([
            failedThread(id: "a", provider: "zeta"),
            failedThread(id: "b", provider: "alpha"),
            failedThread(id: "c", provider: "alpha"),
        ])
        let choices = providerSwitchChoices(in: threads, excluding: "codex")
        #expect(choices.map(\.id) == ["alpha|gpt-6.1-terra", "zeta|gpt-6.1-terra"])
    }

    @Test func settleCarriesTheExpectedRunAndOnlyV2CommandsNeedV2() throws {
        let settle = DispatchCommand.threadSettle(
            commandId: "command", threadId: "thread", expectedLatestRunId: "run"
        )
        let payload = try OrchestrationV2CommandFrame(command: settle).payload
        #expect(payload["type"] == .string("thread.settle"))
        #expect(payload["threadId"] == .string("thread"))
        #expect(payload["expectedLatestRunId"] == .string("run"))
        #expect(settle.requiresOrchestrationV2)

        let unpinned = DispatchCommand.threadSettle(
            commandId: "command", threadId: "thread", expectedLatestRunId: nil
        )
        let bare = try OrchestrationV2CommandFrame(command: unpinned).payload
        #expect(bare["expectedLatestRunId"] == nil)

        let approval = DispatchCommand.approvalRespond(
            commandId: "c", threadId: "t", requestId: "r", decision: .accept,
            createdAt: "2026-11-21T12:00:00Z"
        )
        #expect(approval.requiresOrchestrationV2 == false)
    }

    @Test func legacyEncodingNamesTheSameCommandTypes() throws {
        let settle = DispatchCommand.threadSettle(
            commandId: "command", threadId: "thread", expectedLatestRunId: "run"
        )
        let json = try JSONDecoder().decode(
            JSONValue.self, from: JSONEncoder().encode(settle)
        )
        #expect(json["type"] == .string("thread.settle"))
        #expect(json["expectedLatestRunId"] == .string("run"))
    }

    // MARK: - Helpers

    private func instant(_ text: String) throws -> Date {
        try Date.ISO8601FormatStyle().parse(text)
    }

    private func decodeThreads(_ threads: [String]) throws -> [ThreadShell] {
        let data = Data("""
        {"snapshotSequence":1,"projects":[],"threads":[\(threads.joined(separator: ","))]}
        """.utf8)
        return try JSONDecoder().decode(OrchestrationV2Shell.self, from: data).snapshot.threads
    }

    /// A failed thread shaped like the redacted live shell sample.
    private func failedThread(
        id: String,
        provider: String = "codex",
        resetAt: String? = nil,
        settled: Bool = false,
        archived: Bool = false,
        errorClass: String = "usage_limit",
        status: String = "failed",
        creationSource: String = "mcp",
        relationship: String? = nil,
        runId: String? = nil
    ) -> String {
        let reset = resetAt ?? "2026-11-27T18:55:37.000Z"
        let settledAt = settled ? #""2026-11-27T16:40:39.125Z""# : "null"
        let archivedAt = archived ? #""2026-11-27T16:41:00.000Z""# : "null"
        let relation = relationship.map { #""\#($0)""# } ?? "null"
        let run = runId ?? "run:\(id):ordinal:1"
        return """
        {"id":"\(id)","projectId":"project","title":"<title>",
         "modelSelection":{"instanceId":"\(provider)","model":"gpt-6.1-terra","options":[{"id":"reasoningEffort","value":"low"}]},
         "providerInstanceId":"\(provider)","creationSource":"\(creationSource)",
         "lineage":{"parentThreadId":null,"relationshipToParent":\(relation),"rootThreadId":"root"},
         "createdAt":"2026-11-27T16:36:55.603Z","updatedAt":"2026-11-27T16:40:39.125Z",
         "latestRunId":"\(run)","latestRunRequestedAt":"2026-11-27T16:36:55.603Z",
         "latestRunStartedAt":"2026-11-27T16:36:55.866Z","latestRunCompletedAt":"2026-11-27T16:36:59.509Z",
         "activeRunId":null,"activityRunStatus":null,"status":"\(status)",
         "lastError":"Your workspace is out of credits.","lastErrorClass":"\(errorClass)",
         "lastErrorCode":"usageLimitExceeded","usageLimitResetAt":"\(reset)",
         "pendingRuntimeRequest":null,"latestUserMessageAt":"2026-11-27T16:36:55.603Z",
         "settledAt":\(settledAt),"archivedAt":\(archivedAt)}
        """
    }
}
