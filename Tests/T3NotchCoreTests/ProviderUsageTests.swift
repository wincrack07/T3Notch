import Foundation
import Testing
@testable import T3NotchCore

@Suite("ProviderUsage")
struct ProviderUsageTests {
    /// `server.getConfig` value, trimmed to the shapes a live T3 Code returns.
    private let config = #"""
    {
      "environment": {"environmentId": "env"},
      "providers": [
        {
          "instanceId": "codex", "driver": "codex", "displayName": "Codex Work",
          "enabled": true, "status": "ready", "models": [{"slug": "gpt"}],
          "usageLimits": {
            "checkedAt": "2026-11-28T02:30:57.301Z",
            "windows": [
              {"id": "primary", "kind": "session", "label": "Session", "usedPercent": 100,
               "resetsAt": "2026-11-28T06:12:10.000Z", "windowDurationMins": 300},
              {"id": "secondary", "kind": "weekly", "label": "Weekly", "usedPercent": 96,
               "resetsAt": "2026-11-30T14:09:28.000Z", "windowDurationMins": 10080}
            ]
          }
        },
        {
          "instanceId": "claudeAgent", "driver": "claudeAgent", "displayName": "Claude Home",
          "enabled": true,
          "usageLimits": {
            "checkedAt": "2026-11-28T02:26:02.377Z",
            "windows": [
              {"id": "seven_day", "kind": "weekly", "label": "Weekly", "usedPercent": 65,
               "resetsAt": "2026-11-29T13:00:00.152Z"},
              {"id": "future", "kind": "hourly", "label": "Future", "usedPercent": "n/a"},
              {"id": "seven_day_fable", "kind": "weekly", "label": "Weekly · Fable", "usedPercent": 100}
            ]
          }
        },
        {
          "instanceId": "cursor", "driver": "cursor", "displayName": "Cursor", "enabled": true,
          "usageLimits": {"checkedAt": "2026-11-28T02:30:57.941Z", "windows": [
            {"id": "totalPercentUsed", "kind": "monthly", "label": "Overall", "usedPercent": 22.85413701342905}
          ]}
        },
        {"instanceId": "grok", "driver": "grok", "displayName": "Grok", "enabled": false},
        {
          "instanceId": "opencode", "driver": "opencode", "displayName": "OpenCode", "enabled": false,
          "usageLimits": {"checkedAt": "2026-11-28T02:26:01.974Z", "windows": [],
                          "unavailable": {"reason": "unsupported"}}
        },
        {"instanceId": "antigravity", "driver": "antigravity", "displayName": "", "enabled": true},
        {"driver": "broken"}
      ],
      "settings": {}
    }
    """#

    private func decode() throws -> [ProviderUsage] {
        try JSONDecoder().decode(ServerConfigUsage.self, from: Data(config.utf8)).providers
    }

    @Test func decodesEachProvidersLimitsInServerOrder() throws {
        let providers = try decode()
        #expect(providers.map(\.instanceId) == ["codex", "claudeAgent", "cursor", "grok", "opencode", "antigravity"])

        let codex = try #require(providers.first)
        #expect(codex.displayName == "Codex Work")
        #expect(codex.driver == "codex")
        #expect(codex.windows == [
            UsageWindow(id: "primary", kind: "session", label: "Session", usedPercent: 100,
                        resetsAt: "2026-11-28T06:12:10.000Z"),
            UsageWindow(id: "secondary", kind: "weekly", label: "Weekly", usedPercent: 96,
                        resetsAt: "2026-11-30T14:09:28.000Z"),
        ])
    }

    @Test func anUnreadableWindowOrProviderIsSkipped() throws {
        let providers = try decode()
        let claude = try #require(providers.first { $0.instanceId == "claudeAgent" })
        #expect(claude.windows.map(\.id) == ["seven_day", "seven_day_fable"])
        #expect(!providers.contains { $0.driver == "broken" })
    }

    @Test func onlyEnabledProvidersWithLimitsAreShown() throws {
        let visible = visibleProviderUsage(try decode())
        #expect(visible.map(\.instanceId) == ["codex", "claudeAgent", "cursor"])
    }

    @Test func anEmptyDisplayNameCountsAsNone() throws {
        let antigravity = try #require(try decode().first { $0.instanceId == "antigravity" })
        #expect(antigravity.displayName == nil)
    }

    @Test func resetDateParsesWithAndWithoutFractionalSeconds() {
        let fractional = UsageWindow(id: "a", kind: "weekly", label: "Weekly", usedPercent: 1,
                                     resetsAt: "2026-11-29T13:00:00.152Z")
        let whole = UsageWindow(id: "b", kind: "weekly", label: "Weekly", usedPercent: 1,
                                resetsAt: "2026-11-29T13:00:00Z")
        let missing = UsageWindow(id: "c", kind: "weekly", label: "Weekly", usedPercent: 1)
        #expect(fractional.resetDate != nil)
        #expect(whole.resetDate == Date(timeIntervalSince1970: 1_795_957_200))
        #expect(missing.resetDate == nil)
    }

    @Test func aConfigWithoutProvidersDecodesToNone() throws {
        let decoded = try JSONDecoder().decode(ServerConfigUsage.self, from: Data(#"{"settings":{}}"#.utf8))
        #expect(decoded.providers.isEmpty)
    }

    @Test func getConfigRequestFrame() throws {
        let data = try JSONEncoder().encode(OrchestrationV2RPCFrame(tag: "server.getConfig", payload: [:]))
        let frame = try JSONDecoder().decode(JSONValue.self, from: data)
        #expect(frame["_tag"]?.stringValue == "Request")
        #expect(frame["tag"]?.stringValue == "server.getConfig")
        #expect(frame["id"]?.numberValue == 1)
        #expect(frame["payload"] == .object([:]))
        #expect(frame["headers"] == .array([]))
    }
}
