import Foundation

/// Administrative credentials returned by a local Worker deployment.
public struct MCPPairingPayload: Equatable, Sendable {
    public var baseURL: URL
    public var syncSecret: String
    public var accessToken: String

    public init(baseURL: URL, syncSecret: String, accessToken: String) {
        self.baseURL = baseURL
        self.syncSecret = syncSecret
        self.accessToken = accessToken
    }
}

public struct MCPDeviceInvitation: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public let baseURL: URL
    public let token: String
}

/// Pure helpers for building and parsing Cloud & Local MCP URLs and pairing links.
public enum MCPSetupLink {
    /// Normalizes a Cloudflare Worker URL (`https://...workers.dev` or loopback `http://127.0.0.1:...`).
    /// Strips any trailing `/mcp` or trailing slash so either a base URL or full `/mcp` URL works.
    public static func normalizeWorkerURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else if trimmed.lowercased().hasPrefix("127.0.0.1") || trimmed.lowercased().hasPrefix("localhost") {
            withScheme = "http://\(trimmed)"
        } else {
            withScheme = "https://\(trimmed)"
        }

        guard var comps = URLComponents(string: withScheme),
              let scheme = comps.scheme?.lowercased(),
              let host = comps.host?.lowercased(),
              !host.isEmpty, comps.user == nil, comps.password == nil
        else { return nil }

        if scheme == "http" {
            guard host == "127.0.0.1" || host == "localhost" else { return nil }
        } else if scheme != "https" {
            return nil
        }

        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.lowercased() == "/mcp" {
            path = ""
        }
        comps.path = path
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    public static func mcpURL(baseURL: URL) -> String {
        baseURL.appendingPathComponent("mcp").absoluteString
    }

    public static func deviceInvitationURL(baseURL: URL, token: String) -> URL? {
        guard baseURL.scheme == "https", isInviteToken(token) else { return nil }
        var components = URLComponents()
        components.scheme = "tally"
        components.host = "mcp"
        components.queryItems = [.init(name: "url", value: baseURL.absoluteString), .init(name: "invite", value: token)]
        return components.url
    }

    public static func parseDeviceInvitation(_ raw: String) -> MCPDeviceInvitation? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 2_048, let components = URLComponents(string: text),
              components.scheme == "tally", components.host == "mcp", components.path.isEmpty,
              components.user == nil, components.password == nil, components.port == nil, components.fragment == nil,
              let items = components.queryItems, items.count == 2,
              let url = items.first(where: { $0.name == "url" })?.value,
              let base = normalizeWorkerURL(url), base.scheme == "https",
              let token = items.first(where: { $0.name == "invite" })?.value, isInviteToken(token)
        else { return nil }
        return MCPDeviceInvitation(baseURL: base, token: token)
    }

    private static func isInviteToken(_ token: String) -> Bool {
        token.utf8.count == 64 && token.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    public static func localQuickURL(port: Int, token: String) -> String {
        "http://127.0.0.1:\(port)/u/\(token)/mcp"
    }
}
