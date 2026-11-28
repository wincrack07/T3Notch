import Foundation
import os

/// Remembers which bearer session the app holds, so that when a newer token replaces
/// it, the replaced session is revoked instead of staying live for 30 days unused.
///
/// Only session ids read from the app's own token are recorded. A session id is not
/// a secret, and UserDefaults survives the signature changes that drop the Keychain
/// token, which is exactly when a session is most likely to be orphaned.
public enum TokenSessionLedger {
    static let defaultsKey = "gg.t3tools.t3notch.tokenSessionId"

    private static let logger = Logger(
        subsystem: KeychainStore.service,
        category: "TokenSessionLedger"
    )

    public static var recordedSessionId: String? {
        get { UserDefaults.standard.string(forKey: defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// Decides what to do once the app has adopted a verified token.
    ///
    /// Returns the session id to record, or nil when the current session could not be
    /// determined, in which case the existing record is kept so a later launch can still
    /// revoke it. The previous session is revoked only when it differs from the current
    /// one. A failed lookup or revoke is logged and never thrown, so connecting proceeds.
    static func adopt(
        previous: String?,
        currentSessionId: () async throws -> String?,
        revoke: (String) async throws -> Void
    ) async -> String? {
        let current: String?
        do {
            current = try await currentSessionId()
        } catch {
            logger.error(
                "Could not read the session of the saved token: \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
        guard let current, !current.isEmpty else { return nil }

        if let previous, !previous.isEmpty, previous != current {
            do {
                try await revoke(previous)
            } catch {
                logRevokeFailure(error)
            }
        }
        return current
    }

    static func logRevokeFailure(_ error: Swift.Error) {
        logger.error(
            "Could not revoke the replaced session: \(error.localizedDescription, privacy: .public)"
        )
    }
}
