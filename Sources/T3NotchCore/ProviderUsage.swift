import Foundation

/// One provider instance's usage limits, as T3 Code reports them in
/// `server.getConfig` (`ServerProvider.usageLimits`). Reading it needs only
/// `orchestration:read`.
public struct ProviderUsage: Sendable, Equatable, Identifiable {
    public let instanceId: String
    public let driver: String?
    public let displayName: String?
    public let enabled: Bool?
    public let windows: [UsageWindow]

    public var id: String { instanceId }

    public init(
        instanceId: String,
        driver: String? = nil,
        displayName: String? = nil,
        enabled: Bool? = nil,
        windows: [UsageWindow] = []
    ) {
        self.instanceId = instanceId
        self.driver = driver
        self.displayName = displayName
        self.enabled = enabled
        self.windows = windows
    }
}

/// A rolling limit such as a provider's session or weekly allowance.
public struct UsageWindow: Sendable, Equatable, Identifiable, Decodable {
    public let id: String
    /// `session`, `weekly`, `monthly` or `other`.
    public let kind: String
    public let label: String
    /// 0 to 100.
    public let usedPercent: Double
    public let resetsAt: String?

    public init(id: String, kind: String, label: String, usedPercent: Double, resetsAt: String? = nil) {
        self.id = id
        self.kind = kind
        self.label = label
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    public var resetDate: Date? {
        resetsAt.flatMap {
            (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0))
                ?? (try? Date.ISO8601FormatStyle().parse($0))
        }
    }
}

/// Enabled providers that report at least one limit, in the server's order.
public func visibleProviderUsage(_ providers: [ProviderUsage]) -> [ProviderUsage] {
    providers.filter { $0.enabled != false && !$0.windows.isEmpty }
}

/// The `providers` of a `server.getConfig` response, keeping only usage. The
/// server's arrays are forward compatible, so an entry this build cannot read
/// is skipped instead of failing the whole list.
struct ServerConfigUsage: Decodable {
    let providers: [ProviderUsage]

    private enum CodingKeys: String, CodingKey { case providers }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        providers = try container.decodeIfPresent([Lenient<Provider>].self, forKey: .providers)?
            .compactMap(\.value?.usage) ?? []
    }

    private struct Provider: Decodable {
        let instanceId: String
        let driver: String?
        let displayName: String?
        let enabled: Bool?
        let usageLimits: Limits?

        struct Limits: Decodable {
            let windows: [Lenient<UsageWindow>]?
        }

        var usage: ProviderUsage {
            ProviderUsage(
                instanceId: instanceId,
                driver: driver,
                displayName: displayName?.nilIfEmpty,
                enabled: enabled,
                windows: usageLimits?.windows?.compactMap(\.value) ?? []
            )
        }
    }
}

/// Decodes a value or nothing, so one unreadable entry does not sink an array.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}
