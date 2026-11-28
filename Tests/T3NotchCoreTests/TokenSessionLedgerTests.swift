@testable import T3NotchCore
import Testing

@Suite("TokenSessionLedger")
struct TokenSessionLedgerTests {
    private struct LookupFailure: Error {}
    private struct RevokeFailure: Error {}

    @Test func firstLaunchWithNothingStoredRecordsTheCurrentSessionWithoutRevoking() async {
        var revoked: [String] = []
        let record = await TokenSessionLedger.adopt(
            previous: nil,
            currentSessionId: { "session-new" },
            revoke: { revoked.append($0) }
        )
        #expect(record == "session-new")
        #expect(revoked.isEmpty)
    }

    @Test func theSameSessionIsReusedWithoutRevoking() async {
        var revoked: [String] = []
        let record = await TokenSessionLedger.adopt(
            previous: "session-same",
            currentSessionId: { "session-same" },
            revoke: { revoked.append($0) }
        )
        #expect(record == "session-same")
        #expect(revoked.isEmpty)
    }

    @Test func aNewTokenRevokesTheRecordedOldSessionAndRecordsItsOwn() async {
        var revoked: [String] = []
        let record = await TokenSessionLedger.adopt(
            previous: "session-old",
            currentSessionId: { "session-new" },
            revoke: { revoked.append($0) }
        )
        #expect(revoked == ["session-old"])
        #expect(record == "session-new")
    }

    @Test func aFailedRevokeIsSwallowedAndStillRecordsTheCurrentSession() async {
        var attempted: [String] = []
        let record = await TokenSessionLedger.adopt(
            previous: "session-old",
            currentSessionId: { "session-new" },
            revoke: { id in
                attempted.append(id)
                throw RevokeFailure()
            }
        )
        #expect(attempted == ["session-old"])
        #expect(record == "session-new")
    }

    @Test func aFailedSessionLookupRevokesNothingAndLeavesTheRecordAlone() async {
        var revoked: [String] = []
        let record = await TokenSessionLedger.adopt(
            previous: "session-old",
            currentSessionId: { throw LookupFailure() },
            revoke: { revoked.append($0) }
        )
        #expect(record == nil)
        #expect(revoked.isEmpty)
    }

    @Test func aServerThatReportsNoSessionIdLeavesTheRecordAlone() async {
        var revoked: [String] = []
        let record = await TokenSessionLedger.adopt(
            previous: "session-old",
            currentSessionId: { nil },
            revoke: { revoked.append($0) }
        )
        #expect(record == nil)
        #expect(revoked.isEmpty)
    }

    @Test func theCurrentSessionIsNeverRevoked() async {
        var revoked: [String] = []
        _ = await TokenSessionLedger.adopt(
            previous: "session-current",
            currentSessionId: { "session-current" },
            revoke: { revoked.append($0) }
        )
        #expect(!revoked.contains("session-current"))
    }
}
