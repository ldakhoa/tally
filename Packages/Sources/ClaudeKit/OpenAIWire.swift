import Foundation
import TallyCore

/// Maps the app's provider-neutral request onto OpenAI's Responses API.
enum ResponsesAPI {
    static let defaultBaseURL = URL(string: "https://api.openai.com")!

    /// `max_output_tokens` also covers hidden reasoning, so a small cap can end a reply before any
    /// text appears. OpenAI advises reserving at least this much. It is a ceiling, not a spend.
    static let minimumOutputTokens = 25_000

    static func urlRequest(
        for request: ClaudeRequest,
        model: OpenAIModel,
        apiKey: String,
        baseURL: URL
    ) throws -> URLRequest {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("v1/responses"))
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = try encoder.encode(body(for: request, model: model))
        urlRequest.timeoutInterval = 120
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization")
        return urlRequest
    }

    static func body(for request: ClaudeRequest, model: OpenAIModel) -> JSONValue {
        var body: [String: JSONValue] = [
            "model": .string(model.id),
            "stream": true,
            // Financial context must not be kept in OpenAI's response storage.
            "store": false,
            "max_output_tokens": .int(max(request.maxTokens, minimumOutputTokens)),
            "reasoning": ["effort": .string(request.effort.rawValue)],
            "input": .array(input(from: request.messages)),
        ]
        if let system = request.system, !system.isEmpty {
            body["instructions"] = .string(system)
        }
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map { tool in
                [
                    "type": "function",
                    "name": .string(tool.name),
                    "description": .string(tool.description),
                    "parameters": tool.inputSchema,
                    // Strict mode requires every property; Tally's tools have optional ones.
                    "strict": false,
                ]
            })
        }
        if let schema = request.jsonSchema {
            body["text"] = [
                "format": ["type": "json_schema", "name": "tally_reply", "strict": true, "schema": schema],
            ]
        }
        return .object(body)
    }

    static func input(from messages: [ClaudeMessage]) -> [JSONValue] {
        // Raw output items (with encrypted reasoning) are replayed only inside the current tool
        // loop. Earlier turns may come from another model, which cannot read that reasoning.
        let currentTurn = messages.lastIndex(where: \.isUserTurn) ?? messages.startIndex
        return messages.enumerated().flatMap { index, message -> [JSONValue] in
            if index > currentTurn, let items = message.openAIOutput, !items.isEmpty {
                return items
            }
            return self.items(from: message)
        }
    }

    private static func items(from message: ClaudeMessage) -> [JSONValue] {
        let role = JSONValue.string(message.role.rawValue)
        guard let blocks = message.blocks else {
            return [["role": role, "content": .string(message.content)]]
        }
        var items: [JSONValue] = []
        var parts: [JSONValue] = []
        func flush() {
            guard !parts.isEmpty else { return }
            items.append(["role": role, "content": .array(parts)])
            parts = []
        }
        for block in blocks {
            switch block {
            case .text(let text):
                parts.append(["type": message.role == .user ? "input_text" : "output_text", "text": .string(text)])
            case .image(let source):
                parts.append([
                    "type": "input_image",
                    "image_url": .string("data:\(source.mediaType);base64,\(source.base64Data)"),
                ])
            case .toolUse(let tool):
                flush()
                let arguments = (try? JSONEncoder().encode(tool.input)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                items.append([
                    "type": "function_call",
                    "call_id": .string(tool.id),
                    "name": .string(tool.name),
                    "arguments": .string(arguments),
                ])
            case .toolResult(let id, let content, let isError):
                flush()
                items.append([
                    "type": "function_call_output",
                    "call_id": .string(id),
                    "output": .string(isError ? "Error: \(content)" : content),
                ])
            }
        }
        flush()
        return items
    }

    static func toolUse(from item: JSONValue) -> ClaudeToolUse? {
        guard item["type"]?.stringValue == "function_call",
              let id = item["call_id"]?.stringValue,
              let name = item["name"]?.stringValue
        else { return nil }
        // A call cut off by the output limit has incomplete arguments: never run it.
        if let status = item["status"]?.stringValue, status != "completed" { return nil }
        let raw = item["arguments"]?.stringValue ?? ""
        let input = try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8))
        return ClaudeToolUse(id: id, name: name, input: input ?? .object([:]))
    }

    struct ErrorEnvelope: Decodable {
        let error: ErrorDetail?
    }

    struct ErrorDetail: Decodable {
        let type: String?
        let code: String?
        let message: String?

        /// `code` is the specific reason (`invalid_api_key`), `type` the broad family.
        var reason: String { code ?? type ?? "api_error" }
    }
}

enum ResponsesSignal: Equatable {
    case started(model: String?)
    case textDelta(outputIndex: Int, text: String)
    case refusal
    case itemDone(outputIndex: Int, item: JSONValue)
    /// `incompleteReason` is `nil` for a reply that completed normally.
    case finished(incompleteReason: String?, model: String?, inputTokens: Int?, outputTokens: Int?)
    case error(code: String, message: String)
}

enum ResponsesStreamDecoder {
    private struct Event: Decodable {
        struct Response: Decodable {
            struct Usage: Decodable {
                let inputTokens: Int?
                let outputTokens: Int?
                enum CodingKeys: String, CodingKey {
                    case inputTokens = "input_tokens"
                    case outputTokens = "output_tokens"
                }
            }
            struct IncompleteDetails: Decodable {
                let reason: String?
            }

            let model: String?
            let usage: Usage?
            let error: ResponsesAPI.ErrorDetail?
            let incompleteDetails: IncompleteDetails?
            enum CodingKeys: String, CodingKey {
                case model, usage, error
                case incompleteDetails = "incomplete_details"
            }
        }

        let type: String
        let delta: String?
        let outputIndex: Int?
        let item: JSONValue?
        let response: Response?
        let error: ResponsesAPI.ErrorDetail?
        let code: String?
        let message: String?
        enum CodingKeys: String, CodingKey {
            case type, delta, item, response, error, code, message
            case outputIndex = "output_index"
        }
    }

    static func decode(line: String) -> ResponsesSignal? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty,
              let event = try? JSONDecoder().decode(Event.self, from: Data(payload.utf8))
        else { return nil }

        switch event.type {
        case "response.created":
            return .started(model: event.response?.model)
        case "response.output_text.delta":
            guard let text = event.delta, !text.isEmpty else { return nil }
            return .textDelta(outputIndex: event.outputIndex ?? 0, text: text)
        case "response.refusal.delta", "response.refusal.done":
            return .refusal
        case "response.output_item.done":
            guard let item = event.item else { return nil }
            return .itemDone(outputIndex: event.outputIndex ?? 0, item: item)
        case "response.completed", "response.incomplete":
            return .finished(
                incompleteReason: event.type == "response.incomplete"
                    ? event.response?.incompleteDetails?.reason ?? "unknown"
                    : nil,
                model: event.response?.model,
                inputTokens: event.response?.usage?.inputTokens,
                outputTokens: event.response?.usage?.outputTokens
            )
        case "response.failed", "error":
            let detail = event.response?.error ?? event.error
            return .error(
                code: detail?.reason ?? event.code ?? "server_error",
                message: detail?.message ?? event.message ?? "The stream reported an error."
            )
        default:
            return nil
        }
    }
}
