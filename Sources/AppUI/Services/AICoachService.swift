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
    }

    private struct ResponseBody: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message
        }
        let choices: [Choice]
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
            temperature: temperature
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
        guard let decoded = try? JSONDecoder().decode(ResponseBody.self, from: data),
              let content = decoded.choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AICoachError.invalidResponse("响应缺少 choices[0].message.content")
        }
        return content
    }
}
