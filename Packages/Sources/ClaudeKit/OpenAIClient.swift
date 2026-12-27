import Foundation
import TallyCore

/// Streams replies from OpenAI's Responses API behind the same `AIClient` interface as
/// `ClaudeClient`, so chat, tools, images and structured parsing work with either provider.
public struct OpenAIClient: AIClient {
    public let model: OpenAIModel
    private let apiKey: String
    private let transport: HTTPStreamingTransport
    private let baseURL: URL
    private let retryPolicy: RetryPolicy

    public init(
        apiKey: String,
        model: OpenAIModel = .default,
        transport: HTTPStreamingTransport,
        baseURL: URL? = nil,
        retryPolicy: RetryPolicy = .default
    ) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model
        self.transport = transport
        self.baseURL = baseURL ?? ResponsesAPI.defaultBaseURL
        self.retryPolicy = retryPolicy
    }

    #if !canImport(FoundationNetworking)
    public init(apiKey: String, model: OpenAIModel = .default) {
        self.init(apiKey: apiKey, model: model, transport: URLSessionTransport())
    }
    #endif

    public func stream(_ request: ClaudeRequest) -> AsyncThrowingStream<ClaudeStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let completion = try await self.run(request) { chunk in
                        continuation.yield(.text(chunk))
                    }
                    continuation.yield(.finished(completion))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    private func run(_ request: ClaudeRequest, onText: (String) -> Void) async throws -> ClaudeCompletion {
        guard !apiKey.isEmpty else { throw ClaudeError.missingAPIKey }
        let urlRequest: URLRequest
        do {
            urlRequest = try ResponsesAPI.urlRequest(for: request, model: model, apiKey: apiKey, baseURL: baseURL)
        } catch {
            throw ClaudeError.malformedResponse("The request could not be encoded.")
        }
        let response = try await retryPolicy.open(
            urlRequest,
            transport: transport,
            isRetryable: Self.isRetryable,
            makeError: Self.error
        )

        var completion = ClaudeCompletion()
        var items: [Int: JSONValue] = [:]
        var textIndex: Int?
        var refused = false
        var finished = false

        do {
            for try await line in response.lines {
                guard let signal = ResponsesStreamDecoder.decode(line: line) else { continue }
                switch signal {
                case .started(let model):
                    completion.model = model
                case .textDelta(let index, let text):
                    // One reply can hold several messages (a short update, then the answer).
                    let startsNewMessage = textIndex != nil && textIndex != index && request.jsonSchema == nil
                    let chunk = startsNewMessage ? "\n\n" + text : text
                    textIndex = index
                    completion.text += chunk
                    onText(chunk)
                case .refusal:
                    refused = true
                case .itemDone(let index, let item):
                    items[index] = item
                case .finished(let incompleteReason, let model, let inputTokens, let outputTokens):
                    if let model { completion.model = model }
                    completion.inputTokens = inputTokens
                    completion.outputTokens = outputTokens
                    switch incompleteReason {
                    case nil: completion.stopReason = "end_turn"
                    case "max_output_tokens": completion.stopReason = "max_tokens"
                    case "content_filter": refused = true
                    case let reason?: completion.stopReason = reason
                    }
                    finished = true
                case .error(let code, let message):
                    throw ClaudeError.api(
                        status: Self.status(forCode: code),
                        type: code,
                        message: message,
                        requestID: response.headers["x-request-id"]
                    )
                }
            }
        } catch let error as ClaudeError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            throw ClaudeError.network(error.localizedDescription)
        }

        try Task.checkCancellation()
        if refused { throw ClaudeError.refused(category: nil) }
        guard finished else {
            throw ClaudeError.malformedResponse("The reply ended early.")
        }

        let output = items.sorted { $0.key < $1.key }.map(\.value)
        completion.toolUses = output.compactMap(ResponsesAPI.toolUse(from:))
        if !completion.toolUses.isEmpty {
            // An unfinished call has no result to pair with, so it must not be replayed.
            completion.openAIOutput = output.filter {
                $0["type"]?.stringValue != "function_call" || ResponsesAPI.toolUse(from: $0) != nil
            }
            if completion.stopReason == "end_turn" { completion.stopReason = "tool_use" }
        }
        return completion
    }

    /// Billing and spend-limit problems also arrive as 429, but waiting never fixes those.
    static func isRetryable(_ error: ClaudeError) -> Bool {
        guard case .api(let status, _, _, _) = error, RetryPolicy.isRetryable(status: status) else { return false }
        return error.apiProblem != .outOfCredit && error.apiProblem != .billing
    }

    static func error(status: Int, body: String, headers: [String: String]) -> ClaudeError {
        let detail = (try? JSONDecoder().decode(ResponsesAPI.ErrorEnvelope.self, from: Data(body.utf8)))?.error
        return .api(
            status: status,
            type: detail?.reason ?? "api_error",
            message: detail?.message ?? "",
            requestID: headers["x-request-id"]
        )
    }

    /// Errors reported inside a stream carry no HTTP status.
    private static func status(forCode code: String) -> Int {
        switch code {
        case "invalid_api_key": return 401
        case "model_not_found": return 404
        case "rate_limit_exceeded", "rate_limit_error", "slow_down", "insufficient_quota", "credit_balance_exhausted": return 429
        case "server_is_overloaded", "service_unavailable_error": return 503
        case "invalid_request_error", "invalid_prompt", "context_length_exceeded": return 400
        default: return 500
        }
    }
}
