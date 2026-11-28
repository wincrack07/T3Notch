import Foundation
import Testing
@testable import T3NotchCore

@Suite("KeepAwake")
struct KeepAwakeTests {
    private let now = Date(timeIntervalSince1970: 1_795_957_200)
    private let plugged = PowerSourceState(onBattery: false, batteryPercent: 5)

    private func configuration(
        whileAgentsWork: Bool = true,
        lidClosed: Bool = false,
        keepDisplayOn: Bool = false,
        batteryFloor: Int = 20
    ) -> KeepAwakeConfiguration {
        KeepAwakeConfiguration(
            whileAgentsWork: whileAgentsWork,
            lidClosed: lidClosed,
            keepDisplayOn: keepDisplayOn,
            batteryFloor: batteryFloor
        )
    }

    @Test func nothingKeepsTheMacAwakeByDefault() {
        let decision = decideKeepAwake(
            configuration(), session: nil, agentsLastWorkedAt: nil, power: plugged, now: now
        )
        #expect(decision == .off)
        #expect(!decision.isActive)
    }

    @Test func aSessionKeepsItAwakeUntilItsEnd() {
        let session = KeepAwakeSession.until(now.addingTimeInterval(3600))
        let during = decideKeepAwake(
            configuration(lidClosed: true, keepDisplayOn: true),
            session: session, agentsLastWorkedAt: nil, power: plugged, now: now
        )
        #expect(during == KeepAwakeDecision(
            reason: .session, keepDisplayOn: true, lidClosed: true, stoppedForBattery: false
        ))

        let after = decideKeepAwake(
            configuration(), session: session, agentsLastWorkedAt: nil, power: plugged,
            now: now.addingTimeInterval(3600)
        )
        #expect(after == .off)
        #expect(session.hasEnded(at: now.addingTimeInterval(3600)))
        #expect(!KeepAwakeSession.indefinitely.hasEnded(at: .distantFuture))
    }

    @Test func workingAgentsKeepItAwakeForAMinuteAfterTheLastRun() {
        let working = decideKeepAwake(
            configuration(lidClosed: true), session: nil, agentsLastWorkedAt: now, power: plugged, now: now
        )
        #expect(working.reason == .agents)
        #expect(working.lidClosed)

        let inGrace = decideKeepAwake(
            configuration(), session: nil, agentsLastWorkedAt: now.addingTimeInterval(-59),
            power: plugged, now: now
        )
        #expect(inGrace.reason == .agents)

        let afterGrace = decideKeepAwake(
            configuration(), session: nil, agentsLastWorkedAt: now.addingTimeInterval(-60),
            power: plugged, now: now
        )
        #expect(afterGrace == .off)
    }

    @Test func theAgentTriggerCanBeTurnedOff() {
        let decision = decideKeepAwake(
            configuration(whileAgentsWork: false), session: nil, agentsLastWorkedAt: now,
            power: plugged, now: now
        )
        #expect(decision == .off)
    }

    @Test func aSessionWinsOverTheAgentTrigger() {
        let decision = decideKeepAwake(
            configuration(), session: .indefinitely, agentsLastWorkedAt: now, power: plugged, now: now
        )
        #expect(decision.reason == .session)
    }

    @Test func onBatteryItStopsAtTheFloor() {
        let low = PowerSourceState(onBattery: true, batteryPercent: 20)
        let stopped = decideKeepAwake(
            configuration(lidClosed: true), session: .indefinitely, agentsLastWorkedAt: now,
            power: low, now: now
        )
        #expect(!stopped.isActive)
        #expect(!stopped.lidClosed)
        #expect(stopped.stoppedForBattery)

        let above = decideKeepAwake(
            configuration(), session: .indefinitely, agentsLastWorkedAt: nil,
            power: PowerSourceState(onBattery: true, batteryPercent: 21), now: now
        )
        #expect(above.reason == .session)
    }

    @Test func theFloorIgnoresChargingMacsAndCanBeOff() {
        let charging = decideKeepAwake(
            configuration(batteryFloor: 50), session: .indefinitely, agentsLastWorkedAt: nil,
            power: plugged, now: now
        )
        #expect(charging.reason == .session)

        let never = decideKeepAwake(
            configuration(batteryFloor: 0), session: .indefinitely, agentsLastWorkedAt: nil,
            power: PowerSourceState(onBattery: true, batteryPercent: 2), now: now
        )
        #expect(never.reason == .session)

        let desktop = decideKeepAwake(
            configuration(), session: .indefinitely, agentsLastWorkedAt: nil,
            power: PowerSourceState(onBattery: false, batteryPercent: nil), now: now
        )
        #expect(desktop.reason == .session)
    }

    @Test func onlyRunsInProgressKeepTheMacAwakeLikeT3Code() throws {
        for status in ["preparing", "starting", "running"] {
            #expect(threadKeepsMacAwake(try thread(activity: status)), "\(status)")
        }
        for status in ["queued", "waiting", "completed", "failed", "cancelled"] {
            #expect(!threadKeepsMacAwake(try thread(activity: status)), "\(status)")
        }
        #expect(!threadKeepsMacAwake(try thread(status: "idle")))
    }

    @Test func serversWithoutRunStatusFallBackToThePhase() throws {
        #expect(threadKeepsMacAwake(try thread(status: "running", run: true)))
        #expect(!threadKeepsMacAwake(try thread(status: "completed", run: true)))
    }

    // MARK: Closed lid

    @Test func theSudoersRuleAllowsOnlyTheTwoPmsetCommands() {
        #expect(
            ClosedLidSleep.sudoersRule(userID: 501)
                == "#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0\n"
        )
        #expect(ClosedLidSleep.pmsetArguments(disabled: true) == ["-a", "disablesleep", "1"])
        #expect(ClosedLidSleep.pmsetArguments(disabled: false) == ["-a", "disablesleep", "0"])
    }

    @Test func theInstallScriptValidatesBeforeInstalling() throws {
        let script = ClosedLidSleep.installScript(userID: 501)
        let check = try #require(script.range(of: "/usr/sbin/visudo -cqf"))
        let install = try #require(script.range(of: "/usr/bin/install -m 0440 -o root -g wheel"))
        #expect(script.hasPrefix("set -e; "))
        #expect(check.lowerBound < install.lowerBound)
        #expect(script.hasSuffix(ClosedLidSleep.ruleFile))
        #expect(script.contains("'#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0'"))
    }

    @Test func appleScriptStringsEscapeQuotesAndBackslashes() {
        #expect(ClosedLidSleep.appleScriptString(#"a "b" \n"#) == #""a \"b\" \\n""#)
        let source = ClosedLidSleep.installAppleScript(userID: 501)
        #expect(source.hasPrefix("do shell script \"set -e; "))
        #expect(source.hasSuffix("with administrator privileges"))
        #expect(source.contains(#"printf '%s\\n'"#))
    }

    @Test func sleepDisabledIsReadFromPmset() {
        let on = "System-wide power settings:\n SleepDisabled\t\t1\nCurrently in use:\n standby 1\n"
        let off = "System-wide power settings:\n SleepDisabled\t\t0\n"
        #expect(ClosedLidSleep.parseSleepDisabled(on) == true)
        #expect(ClosedLidSleep.parseSleepDisabled(off) == false)
        #expect(ClosedLidSleep.parseSleepDisabled("Currently in use:\n sleep 1\n") == nil)
    }

    @Test func theWatchdogTurnsSleepBackOnOnceTheAppIsGone() {
        let arguments = ClosedLidSleep.watchdogArguments(appPID: 4242)
        #expect(arguments.first == "-c")
        #expect(arguments.last == "4242")
        let script = arguments[1]
        #expect(script.contains(#"while /bin/kill -0 "$0""#))
        #expect(script.hasSuffix("exec /usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0"))
        #expect(script.hasPrefix("trap '' INT HUP;"))
    }

    private func thread(status: String = "idle", run: Bool = false, activity: String? = nil) throws -> ThreadShell {
        let runField = (run || activity != nil ? #""latestRunId":"run","# : "")
            + (activity.map { #""activityRunStatus":"\#($0)","# } ?? "")
        let data = Data("""
        {"snapshotSequence":1,"projects":[],"threads":[{
          "id":"thread","projectId":"project","title":"Test","modelSelection":{"model":"test"},
          "updatedAt":"2026-11-21T12:00:00Z",\(runField)
          "status":"\(status)","pendingRuntimeRequest":null
        }]}
        """.utf8)
        return try #require(JSONDecoder().decode(OrchestrationV2Shell.self, from: data).snapshot.threads.first)
    }
}
