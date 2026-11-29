@testable import MCPKit
import XCTest

final class MCPSetupLinkTests: XCTestCase {
    func testNormalizeWorkerURLHandlesBareHostAndTrailingMCP() {
        XCTAssertEqual(
            MCPSetupLink.normalizeWorkerURL("tally-mcp-server.abc.workers.dev/")?.absoluteString,
            "https://tally-mcp-server.abc.workers.dev"
        )
        XCTAssertEqual(
            MCPSetupLink.normalizeWorkerURL("https://tally-mcp-server.abc.workers.dev/mcp")?.absoluteString,
            "https://tally-mcp-server.abc.workers.dev"
        )
        XCTAssertEqual(
            MCPSetupLink.normalizeWorkerURL("http://127.0.0.1:8787/mcp")?.absoluteString,
            "http://127.0.0.1:8787"
        )
        XCTAssertNil(MCPSetupLink.normalizeWorkerURL("http://example.com"))
        XCTAssertNil(MCPSetupLink.normalizeWorkerURL("ftp://example.com"))
        XCTAssertNil(MCPSetupLink.normalizeWorkerURL("   "))
    }

    func testDeviceInvitationRoundTripAndValidation() throws {
        let base = try XCTUnwrap(MCPSetupLink.normalizeWorkerURL("https://tally.example"))
        let token = String(repeating: "a", count: 64)
        let link = try XCTUnwrap(MCPSetupLink.deviceInvitationURL(baseURL: base, token: token))
        let invitation = try XCTUnwrap(MCPSetupLink.parseDeviceInvitation(link.absoluteString))
        XCTAssertEqual(invitation.baseURL, base)
        XCTAssertEqual(invitation.token, token)
        XCTAssertNil(MCPSetupLink.parseDeviceInvitation("tally://log?amount=10"))
        XCTAssertNil(MCPSetupLink.deviceInvitationURL(baseURL: base, token: "invalid"))
    }
}
