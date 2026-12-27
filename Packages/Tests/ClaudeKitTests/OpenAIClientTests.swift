@testable import ClaudeKit
import TallyCore
import XCTest

final class OpenAIClientTests: XCTestCase {
    private final class StubTransport: HTTPStreamingTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var replies: [(status: Int, lines: [String])]
        private var requests: [URLRequest] = []

        init(_ replies: [(status: Int, lines: [String])]) { self.replies = replies }

        var sent: [URLRequest] { lock.withLock { requests } }

        func send(_ request: URLRequest) async throws -> HTTPStreamingResponse {
            let reply = lock.withLock {
                requests.append(request)
                return replies.removeFirst()
            }
            return HTTPStreamingResponse(statusCode: reply.status, headers: [:], lines: AsyncThrowingStream { continuation in
                reply.lines.forEach { continuation.yield($0) }
                continuation.finish()
            })
        }
    }

    private func client(_ transport: StubTransport, model: OpenAIModel = .sol) -> OpenAIClient {
        OpenAIClient(
            apiKey: " test-key ",
            model: model,
            transport: transport,
            baseURL: URL(string: "https://example.invalid")!,
            retryPolicy: RetryPolicy(maxRetries: 2, sleep: { _ in })
        )
    }

    private func body(_ request: ClaudeRequest) -> JSONValue {
        ResponsesAPI.body(for: request, model: .sol)
    }

    func testModelsOfferSolAndAstra() {
        XCTAssertEqual(OpenAIModel.all.map(\.id), ["gpt-6.2-sol", "gpt-6.3-astra"])
        XCTAssertEqual(OpenAIModel.resolve(id: "gpt-6.3-astra"), .astra)
        XCTAssertEqual(OpenAIModel.resolve(id: "retired-model"), .sol)
        XCTAssertEqual(APIKeyDetails.hint(for: "sk-proj-abcdef1234"), "sk-proj-…1234")
    }

    func testRequestUsesResponsesAPIWithoutStoringData() throws {
        let tool = ClaudeTool(name: "add", description: "Adds", inputSchema: .schemaObject([("n", .schemaNumber("n"))], required: []))
        let request = ClaudeRequest(system: "Be brief", messages: [.user("hi")], maxTokens: 2_048, tools: [tool])
        let urlRequest = try ResponsesAPI.urlRequest(for: request, model: .astra, apiKey: "test-key", baseURL: ResponsesAPI.defaultBaseURL)
        XCTAssertEqual(urlRequest.url?.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "authorization"), "Bearer test-key")

        let body = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(urlRequest.httpBody))
        XCTAssertEqual(body["model"], "gpt-6.3-astra")
        XCTAssertEqual(body["store"], false)
        XCTAssertEqual(body["instructions"], "Be brief")
        XCTAssertEqual(body["reasoning"], ["effort": "low"])
        XCTAssertEqual(body["max_output_tokens"], 25_000)
        XCTAssertEqual(body["input"], [["role": "user", "content": "hi"]])
        XCTAssertEqual(body["tools"]?.arrayValue?.first?["strict"], false)
        XCTAssertEqual(body["tools"]?.arrayValue?.first?["parameters"], tool.inputSchema)
        XCTAssertNil(body["text"])
    }

    func testImagesAndSchemaEncoding() {
        let image = ClaudeImageSource(mediaType: "image/jpeg", base64Data: "/9j/")
        let schema = JSONValue.schemaObject([("ok", .schemaBool("ok"))])
        let body = body(ClaudeRequest(messages: [.user("Read", images: [image])], jsonSchema: schema))
        XCTAssertEqual(body["input"], [[
            "role": "user",
            "content": [
                ["type": "input_image", "image_url": "data:image/jpeg;base64,/9j/"],
                ["type": "input_text", "text": "Read"],
            ],
        ]])
        XCTAssertEqual(body["text"]?["format"]?["type"], "json_schema")
        XCTAssertEqual(body["text"]?["format"]?["strict"], true)
        XCTAssertEqual(body["text"]?["format"]?["schema"], schema)
    }

    func testToolLoopReplaysReasoningOnlyWithinTheCurrentTurn() async throws {
        let transport = StubTransport([(200, [
            #"data: {"type":"response.created","response":{"model":"gpt-6.2-sol"}}"#,
            #"data: {"type":"response.output_item.done","output_index":0,"item":{"type":"reasoning","id":"rs_1","encrypted_content":"abc"}}"#,
            #"data: {"type":"response.output_item.done","output_index":1,"item":{"type":"function_call","status":"completed","call_id":"call_1","name":"add","arguments":"{\"n\":2}"}}"#,
            #"data: {"type":"response.completed","response":{"model":"gpt-6.2-sol","usage":{"input_tokens":9,"output_tokens":4}}}"#,
        ])])
        let completion = try await client(transport).complete(ClaudeRequest(messages: [.user("add 2")]))
        XCTAssertEqual(completion.toolUses, [ClaudeToolUse(id: "call_1", name: "add", input: ["n": 2])])
        XCTAssertEqual(completion.stopReason, "tool_use")
        XCTAssertEqual(completion.inputTokens, 9)

        let loop: [ClaudeMessage] = [
            .user("add 2"),
            completion.assistantMessage,
            .toolResults([(id: "call_1", content: "no such item", isError: true)]),
        ]
        let current = ResponsesAPI.input(from: loop)
        XCTAssertEqual(current.map { $0["type"]?.stringValue }, [nil, "reasoning", "function_call", "function_call_output"])
        XCTAssertEqual(current.last?["output"], "Error: no such item")

        // Next turn: the call stays, the reasoning (readable only by that model) does not.
        let next = ResponsesAPI.input(from: loop + [.assistant("Done"), .user("thanks")])
        XCTAssertEqual(next.map { $0["type"]?.stringValue }, [nil, "function_call", "function_call_output", nil, nil])
        XCTAssertEqual(next[1]["arguments"], #"{"n":2}"#)

        // Switching to Claude mid-conversation never sends OpenAI's items.
        let anthropic = String(decoding: try JSONEncoder().encode(completion.assistantMessage), as: UTF8.self)
        XCTAssertFalse(anthropic.contains("encrypted_content"))
        XCTAssertTrue(anthropic.contains("tool_use"))
    }

    func testStreamsTextAndSeparatesMessages() async throws {
        let transport = StubTransport([(200, [
            "event: response.output_text.delta",
            #"data: {"type":"response.output_text.delta","output_index":0,"delta":"Check"}"#,
            #"data: {"type":"response.output_text.delta","output_index":0,"delta":"ing."}"#,
            #"data: {"type":"response.output_text.delta","output_index":1,"delta":"Done."}"#,
            #"data: {"type":"response.completed","response":{}}"#,
        ])])
        var chunks: [String] = []
        for try await event in client(transport).stream(ClaudeRequest(messages: [.user("hi")])) {
            if case .text(let chunk) = event { chunks.append(chunk) }
        }
        XCTAssertEqual(chunks.joined(), "Checking.\n\nDone.")
    }

    func testIncompleteRefusedAndCutOffReplies() async throws {
        let truncated = StubTransport([(200, [
            #"data: {"type":"response.output_item.done","output_index":0,"item":{"type":"function_call","status":"incomplete","call_id":"c","name":"add","arguments":"{\"n\":"}}"#,
            #"data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}"#,
        ])])
        let completion = try await client(truncated).complete(ClaudeRequest(messages: [.user("hi")]))
        XCTAssertTrue(completion.wasTruncated)
        XCTAssertTrue(completion.toolUses.isEmpty)

        await assertError(.refused(category: nil), [(200, [
            #"data: {"type":"response.refusal.delta","output_index":0,"delta":"I can't"}"#,
            #"data: {"type":"response.completed","response":{}}"#,
        ])])
        await assertError(.malformedResponse("The reply ended early."), [(200, [
            #"data: {"type":"response.output_text.delta","output_index":0,"delta":"Hal"}"#,
        ])])
        await assertError(.api(status: 503, type: "server_is_overloaded", message: "busy", requestID: nil), [(200, [
            #"data: {"type":"response.failed","response":{"error":{"code":"server_is_overloaded","message":"busy"}}}"#,
        ])])
    }

    func testRetriesRateLimitsButNotEmptyBalance() async throws {
        let limited = StubTransport([
            (429, [#"{"error":{"type":"rate_limit_error","code":"rate_limit_exceeded","message":"slow"}}"#]),
            (200, [#"data: {"type":"response.completed","response":{}}"#]),
        ])
        _ = try await client(limited).complete(ClaudeRequest(messages: [.user("hi")]))
        XCTAssertEqual(limited.sent.count, 2)

        let broke = StubTransport([
            (429, [#"{"error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"empty"}}"#]),
        ])
        do {
            _ = try await client(broke).complete(ClaudeRequest(messages: [.user("hi")]))
            XCTFail("Expected an error")
        } catch let error as ClaudeError {
            XCTAssertEqual(error.apiProblem, .outOfCredit)
            XCTAssertEqual(error.localizedMessage(in: .english, vendor: .openAI), "Your OpenAI API account has run out of credit.")
        }
        XCTAssertEqual(broke.sent.count, 1)
    }

    func testErrorsNameTheRightProvider() {
        XCTAssertTrue(ClaudeError.missingAPIKey.localizedMessage(in: .english, vendor: .openAI).contains("OpenAI API key"))
        XCTAssertTrue(ClaudeError.missingAPIKey.localizedMessage(in: .english).contains("Anthropic API key"))
        XCTAssertEqual(APIProblem.classify(status: 404, type: "model_not_found", message: ""), .modelUnavailable)
        XCTAssertEqual(APIProblem.classify(status: 429, type: "project_spend_limit_exceeded", message: ""), .billing)
    }

    private func assertError(
        _ expected: ClaudeError,
        _ replies: [(status: Int, lines: [String])],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await client(StubTransport(replies)).complete(ClaudeRequest(messages: [.user("hi")]))
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ClaudeError, expected, file: file, line: line)
        }
    }
}
