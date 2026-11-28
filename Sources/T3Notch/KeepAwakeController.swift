import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import os
import T3NotchCore

/// Keeps the Mac awake the way Amphetamine does: for a session started from the
/// menu, or while agents on this Mac are working, optionally with the lid closed
/// and the display on, and never below the battery floor.
///
/// Idle sleep is held off with IOKit power assertions, which macOS drops by itself
/// if the app dies. The lid needs pmset's `disablesleep`, which outlives the app,
/// so a watchdog shell turns it back off if T3Notch quits or crashes while holding it.
@MainActor
@Observable
final class KeepAwakeController {
    static let durations: [(title: String, seconds: TimeInterval)] = [
        ("30 Minutes", 30 * 60),
        ("1 Hour", 3600),
        ("2 Hours", 2 * 3600),
        ("4 Hours", 4 * 3600),
        ("8 Hours", 8 * 3600),
    ]

    private(set) var session: KeepAwakeSession?
    /// The menu duration the current timed session was started with.
    private(set) var sessionDuration: TimeInterval?
    private(set) var decision = KeepAwakeDecision.off
    private(set) var lidProblem: String?
    private(set) var isAuthorizingLid = false

    private let settings: SettingsStore
    private let agentsWorking: @MainActor () -> Bool
    private var agentsLastWorkedAt: Date?
    private var timer: Timer?

    private var systemAssertion: IOPMAssertionID?
    private var displayAssertion: IOPMAssertionID?

    /// `disablesleep` is on and this app is counting on it.
    private var lidHeld: Bool
    /// This app turned `disablesleep` on, so it is the one to turn it off. Persisted,
    /// so a launch after a crash still cleans up.
    private var ownsLid: Bool {
        didSet { UserDefaults.standard.set(ownsLid, forKey: Self.ownsLidKey) }
    }
    private var lidTask: Task<Void, Never>?
    private var lidRetryAfter: Date?
    private var lidCheckedAt: Date?
    private var watchdog: Process?

    private static let ownsLidKey = "gg.t3tools.t3notch.lidSleepDisabled"
    private static let log = Logger(subsystem: KeychainStore.service, category: "KeepAwake")

    init(settings: SettingsStore, agentsWorking: @escaping @MainActor () -> Bool) {
        self.settings = settings
        self.agentsWorking = agentsWorking
        let owned = UserDefaults.standard.bool(forKey: Self.ownsLidKey)
        ownsLid = owned
        lidHeld = owned
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        Task {
            // A rule removed since the switch was turned on would leave it lying.
            if settings.values.keepAwakeLidClosed, !(await ClosedLidSleep.isPermitted()) {
                settings.set(\.keepAwakeLidClosed, to: false)
            }
            evaluate()
        }
    }

    /// Hands sleep back before the app goes. Assertions die with the process anyway.
    func shutdown() {
        timer?.invalidate()
        lidTask?.cancel()
        releaseAssertions()
        guard ownsLid else { return }
        stopWatchdog()
        if ClosedLidSleep.setSleepDisabledNow(false) {
            ownsLid = false
        }
    }

    // MARK: Sessions

    func startSession(for duration: TimeInterval?) {
        if let duration {
            session = .until(.now.addingTimeInterval(duration))
        } else {
            session = .indefinitely
        }
        sessionDuration = duration
        evaluate()
    }

    func endSession() {
        session = nil
        sessionDuration = nil
        evaluate()
    }

    // MARK: Settings

    func setWhileAgentsWork(_ on: Bool) {
        settings.set(\.keepAwakeWhileAgentsWork, to: on)
    }

    func setKeepDisplayOn(_ on: Bool) {
        settings.set(\.keepAwakeDisplayOn, to: on)
    }

    /// Turning the lid option on asks for an admin password once, unless sudo already
    /// allows the two pmset commands. The switch only turns on once it can work.
    func setLidClosed(_ on: Bool) {
        lidProblem = nil
        guard on else {
            settings.set(\.keepAwakeLidClosed, to: false)
            return
        }
        guard !isAuthorizingLid else { return }
        isAuthorizingLid = true
        Task {
            defer { isAuthorizingLid = false }
            if await ClosedLidSleep.isPermitted() {
                settings.set(\.keepAwakeLidClosed, to: true)
                return
            }
            switch ClosedLidSleep.installRule() {
            case .installed:
                if await ClosedLidSleep.isPermitted() {
                    settings.set(\.keepAwakeLidClosed, to: true)
                } else {
                    lidProblem = "macOS did not accept the sleep rule."
                }
            case .cancelled:
                break
            case let .failed(message):
                lidProblem = message
            }
        }
    }

    // MARK: Evaluation

    /// Cheap: runs every few seconds and after any change.
    func evaluate() {
        let now = Date.now
        if agentsWorking() {
            agentsLastWorkedAt = now
        }
        if let session, session.hasEnded(at: now) {
            self.session = nil
            sessionDuration = nil
        }
        let values = settings.values
        let next = decideKeepAwake(
            KeepAwakeConfiguration(
                whileAgentsWork: values.keepAwakeWhileAgentsWork,
                lidClosed: values.keepAwakeLidClosed,
                keepDisplayOn: values.keepAwakeDisplayOn,
                batteryFloor: values.keepAwakeBatteryFloor
            ),
            session: session,
            agentsLastWorkedAt: agentsLastWorkedAt,
            power: Self.powerSource(),
            now: now
        )
        if next != decision {
            Self.log.info(
                "Keep awake: \(String(describing: next.reason), privacy: .public), lid \(next.lidClosed, privacy: .public), display \(next.keepDisplayOn, privacy: .public), battery stop \(next.stoppedForBattery, privacy: .public)"
            )
            decision = next
        }
        syncAssertions()
        syncLid(wanted: decision.lidClosed, now: now)
    }

    private func syncAssertions() {
        systemAssertion = sync(
            systemAssertion,
            wanted: decision.isActive,
            type: kIOPMAssertionTypePreventUserIdleSystemSleep
        )
        displayAssertion = sync(
            displayAssertion,
            wanted: decision.isActive && decision.keepDisplayOn,
            type: kIOPMAssertionTypePreventUserIdleDisplaySleep
        )
    }

    private func sync(_ assertion: IOPMAssertionID?, wanted: Bool, type: String) -> IOPMAssertionID? {
        if wanted, assertion == nil {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                type as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "T3Notch is keeping this Mac awake" as CFString,
                &id
            )
            guard result == kIOReturnSuccess else {
                Self.log.error("Could not create a \(type, privacy: .public) assertion: \(result, privacy: .public)")
                return nil
            }
            return id
        }
        if !wanted, let assertion {
            IOPMAssertionRelease(assertion)
            return nil
        }
        return assertion
    }

    private func releaseAssertions() {
        systemAssertion = sync(systemAssertion, wanted: false, type: kIOPMAssertionTypePreventUserIdleSystemSleep)
        displayAssertion = sync(displayAssertion, wanted: false, type: kIOPMAssertionTypePreventUserIdleDisplaySleep)
    }

    // MARK: Lid

    /// One pmset change at a time. While holding, the live value is re-read every
    /// minute, so anything else turning it off is noticed and undone.
    private func syncLid(wanted: Bool, now: Date) {
        guard lidTask == nil else { return }
        if wanted, lidHeld, lidCheckedAt.map({ now.timeIntervalSince($0) >= 60 }) ?? true {
            lidCheckedAt = now
            lidTask = Task {
                if await ClosedLidSleep.readSleepDisabled() == false {
                    Self.log.info("Sleep was turned back on elsewhere; holding it off again")
                    lidHeld = false
                }
                lidTask = nil
            }
            return
        }
        guard wanted != lidHeld else { return }
        if let lidRetryAfter, now < lidRetryAfter { return }
        lidTask = Task {
            if wanted {
                await holdLid()
            } else {
                await releaseLid()
            }
            lidTask = nil
            evaluate()
        }
    }

    private func holdLid() async {
        if await ClosedLidSleep.readSleepDisabled() == true {
            // Already off by someone else's hand; leave it to them.
            lidHeld = true
            lidCheckedAt = .now
            return
        }
        do {
            try await ClosedLidSleep.setSleepDisabled(true)
            ownsLid = true
            lidHeld = true
            lidCheckedAt = .now
            lidRetryAfter = nil
            lidProblem = nil
            stopWatchdog()
            watchdog = ClosedLidSleep.startWatchdog()
            Self.log.info("Holding the Mac awake with the lid closed")
        } catch {
            lidRetryAfter = .now.addingTimeInterval(60)
            lidProblem = "Could not keep the Mac awake with the lid closed."
            Self.log.error("Could not turn sleep off: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func releaseLid() async {
        guard ownsLid else {
            lidHeld = false
            return
        }
        do {
            try await ClosedLidSleep.setSleepDisabled(false)
            stopWatchdog()
            ownsLid = false
            lidHeld = false
            lidRetryAfter = nil
            Self.log.info("Let the Mac sleep with the lid closed again")
        } catch {
            lidRetryAfter = .now.addingTimeInterval(60)
            Self.log.error("Could not turn sleep back on: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func stopWatchdog() {
        if let watchdog, watchdog.isRunning {
            watchdog.terminate()
        }
        watchdog = nil
    }

    // MARK: Power

    private static func powerSource() -> PowerSourceState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        var percent: Int?
        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                .takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let maximum = description[kIOPSMaxCapacityKey] as? Int,
                maximum > 0
            else { continue }
            percent = current * 100 / maximum
        }
        return PowerSourceState(onBattery: providing == kIOPMBatteryPowerKey, batteryPercent: percent)
    }
}
