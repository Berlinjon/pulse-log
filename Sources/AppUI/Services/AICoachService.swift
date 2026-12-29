import Foundation
import Security
import CoreDomain

/// Stores the user's BYOK API key strictly inside the system Keychain.
/// Never persisted inside SQLite or exported JSON backups.
public enum AICoachKeychainStore {
    private static let service = "xyz.johnbuilds.pulselog.aicoach"
    private static let account = "openai_compatible_api_key"

    public static func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(insert as CFDictionary, nil)
    }

    public static func loadAPIKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}

public enum AICoachConfigStore {
    private static let defaultsKey = "pulselog.aiCoachConfig.v1"

    public static func load() -> AICoachConfiguration {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let config = try? JSONDecoder().decode(AICoachConfiguration.self, from: data) else {
            return AICoachConfiguration()
        }
        return config
    }

    public static func save(_ config: AICoachConfiguration) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

public actor OpenAICompatibleAICoachClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    private struct RequestBody: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let messages: [Message]
        let temperature: Double
        let stream: Bool
    }

    public func testConnection(config: AICoachConfiguration, apiKey: String) async throws -> String {
        let reply = try await sendChat(
            config: config,
            apiKey: apiKey,
            messages: [
                (role: "system", content: "只需回复两个字：连接成功"),
                (role: "user", content: "ping"),
            ],
            temperature: 0.0
        )
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func generateWorkoutDraft(
        config: AICoachConfiguration,
        apiKey: String,
        request: AICoachWorkoutRequest,
        candidateSlugs: [(slug: String, nameZh: String)]
    ) async throws -> AICoachWorkoutDraft {
        let messages = AICoachPromptBuilder.workoutDraftMessages(
            request: request,
            candidateSlugs: candidateSlugs
        )
        let raw = try await sendChat(
            config: config,
            apiKey: apiKey,
            messages: messages,
            temperature: 0.4
        )
        return try AICoachJSONParser.parseWorkoutDraft(from: raw)
    }

    public func generateWorkoutDraftFromConversation(
        config: AICoachConfiguration,
        apiKey: String,
        history: [AICoachChatMessage],
        healthContextSummary: String,
        candidateSlugs: [(slug: String, nameZh: String)]
    ) async throws -> AICoachWorkoutDraft {
        let messages = AICoachPromptBuilder.workoutDraftFromConversationMessages(
            history: history,
            healthContextSummary: healthContextSummary,
            candidateSlugs: candidateSlugs
        )
        let raw = try await sendChat(
            config: config,
            apiKey: apiKey,
            messages: messages,
            temperature: 0.3
        )
        return try AICoachJSONParser.parseWorkoutDraft(from: raw)
    }

    public func generateWeeklyDigest(
        config: AICoachConfiguration,
        apiKey: String,
        input: AICoachWeeklyDigestInput
    ) async throws -> AICoachWeeklyDigest {
        let messages = AICoachPromptBuilder.weeklyDigestMessages(input: input)
        let raw = try await sendChat(
            config: config,
            apiKey: apiKey,
            messages: messages,
            temperature: 0.4
        )
        return try AICoachJSONParser.parseWeeklyDigest(from: raw)
    }

    public func sendConversation(
        config: AICoachConfiguration,
        apiKey: String,
        history: [AICoachChatMessage],
        healthContextSummary: String
    ) async throws -> String {
        let system = """
        你是 Pulse Log 极简健身的私人 AI 教练。
        请用简洁、实用、克制的中文回答训练、恢复、动作选择、饮食热量等问题（不做医疗诊断）。
        用户当前本地脱敏摘要：
        \(healthContextSummary)
        """
        var messages: [(role: String, content: String)] = [(role: "system", content: system)]
        for msg in history.suffix(12) {
            messages.append((role: msg.isUser ? "user" : "assistant", content: msg.content))
        }
        return try await sendChat(
            config: config,
            apiKey: apiKey,
            messages: messages,
            temperature: 0.6
        )
    }

    private func sendChat(
        config: AICoachConfiguration,
        apiKey: String,
        messages: [(role: String, content: String)],
        temperature: Double
    ) async throws -> String {
        guard config.isEnabled else {
            throw AICoachError.disabled
        }
        guard let url = config.chatCompletionsURL else {
            throw AICoachError.missingEndpoint
        }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            throw AICoachError.missingModel
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.preset.requiresAPIKey && key.isEmpty {
            throw AICoachError.missingAPIKey
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let body = RequestBody(
            model: model,
            messages: messages.map { .init(role: $0.role, content: $0.content) },
            temperature: temperature,
            stream: false
        )
        req.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw AICoachError.invalidResponse("非 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AICoachError.httpError(http.statusCode, text)
        }
        return try Self.extractAssistantContent(from: data)
    }

    static func extractAssistantContent(from data: Data) throws -> String {
        let rawText = String(data: data, encoding: .utf8) ?? ""
        let trimmedRaw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Handle SSE streams returned by gateways that ignore `stream: false`.
        if trimmedRaw.hasPrefix("data:") {
            var chunks: [String] = []
            for line in trimmedRaw.components(separatedBy: .newlines) {
                let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmedLine.hasPrefix("data:") else { continue }
                let payload = trimmedLine.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !payload.isEmpty, payload != "[DONE]",
                      let chunkData = payload.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: chunkData) as? [String: Any],
                      let piece = extractText(from: obj) else {
                    continue
                }
                chunks.append(piece)
            }
            let combined = chunks.joined()
            if !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return combined
            }
        }

        // 2. Standard JSON response (OpenAI Chat Completions, multipart content, reasoning models, etc.).
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let text = extractText(from: json) {
                return text
            }

            // Surface HTTP-200 wrapped API errors (common on OpenAI-compatible gateways/relays).
            if let errObj = json["error"] as? [String: Any],
               let msg = (errObj["message"] as? String) ?? (errObj["msg"] as? String),
               !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AICoachError.invalidResponse(msg)
            }
            if let errStr = json["error"] as? String,
               !errStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AICoachError.invalidResponse(errStr)
            }
            if let msg = (json["message"] as? String) ?? (json["msg"] as? String),
               !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AICoachError.invalidResponse(msg)
            }

            if let choices = json["choices"] as? [[String: Any]], let first = choices.first {
                if let finishReason = first["finish_reason"] as? String, finishReason == "tool_calls" {
                    throw AICoachError.invalidResponse("当前模型/中转接口返回了工具调用（tool_calls）而非文本回复，请在「设置 → AI 教练」更换纯对话模型或关闭中转站的工具注入。")
                }
                if let choiceData = try? JSONSerialization.data(withJSONObject: first, options: [.sortedKeys]),
                   let choiceStr = String(data: choiceData, encoding: .utf8) {
                    let preview = choiceStr.prefix(320)
                    throw AICoachError.invalidResponse("响应缺少 choices[0].message.content（choices[0]：\(preview)）")
                }
            }
        }

        let preview = trimmedRaw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .prefix(260)
        if preview.isEmpty {
            throw AICoachError.invalidResponse("响应缺少 choices[0].message.content（响应体为空）")
        }
        throw AICoachError.invalidResponse("响应缺少 choices[0].message.content（预览：\(preview)）")
    }

    private static func extractText(from json: [String: Any]) -> String? {
        if let choices = json["choices"] as? [[String: Any]], let first = choices.first {
            if let message = first["message"] as? [String: Any] {
                if let text = extractContentValue(message["content"]) {
                    return text
                }
                if let reasoning = extractContentValue(message["reasoning_content"])
                    ?? extractContentValue(message["reasoning"])
                    ?? extractContentValue(message["reasoning_details"])
                    ?? extractContentValue(message["thinking"])
                    ?? extractContentValue(message["thought"])
                    ?? extractContentValue(message["text"]) {
                    return reasoning
                }
                if let refusal = extractContentValue(message["refusal"]) {
                    return refusal
                }
            }
            if let delta = first["delta"] as? [String: Any] {
                if let text = extractContentValue(delta["content"])
                    ?? extractContentValue(delta["reasoning_content"]) {
                    return text
                }
            }
            if let legacyText = extractContentValue(first["text"]) {
                return legacyText
            }
        }

        // OpenAI Responses API / Ollama native fallback
        if let outputText = extractContentValue(json["output_text"]) {
            return outputText
        }
        if let message = json["message"] as? [String: Any],
           let text = extractContentValue(message["content"]) {
            return text
        }
        return nil
    }

    private static func extractContentValue(_ value: Any?) -> String? {
        if let str = value as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : str
        }
        if let parts = value as? [[String: Any]] {
            let texts = parts.compactMap { part -> String? in
                if let t = part["text"] as? String, !t.isEmpty { return t }
                if let c = part["content"] as? String, !c.isEmpty { return c }
                if let s = part["summary"] as? String, !s.isEmpty { return s }
                return nil
            }
            let joined = texts.joined()
            return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
        }
        return nil
    }
}
