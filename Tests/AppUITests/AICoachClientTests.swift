import Foundation
import Testing
@testable import CoreDomain
@testable import AppUI

private final class StubURLProtocolRegistry: @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private let lock = NSLock()
    private var handlers: [String: Handler] = [:]

    func register(urlString: String, handler: @escaping Handler) {
        lock.lock()
        handlers[urlString] = handler
        lock.unlock()
    }

    func unregister(urlString: String) {
        lock.lock()
        handlers.removeValue(forKey: urlString)
        lock.unlock()
    }

    func handler(for urlString: String) -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[urlString]
    }
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    static let registry = StubURLProtocolRegistry()

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let client else { return }
        guard let urlString = request.url?.absoluteString,
              let handler = Self.registry.handler(for: urlString) else {
            client.urlProtocol(
                self,
                didFailWithError: NSError(
                    domain: "StubURLProtocol",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "No stub handler registered for \(request.url?.absoluteString ?? "nil")"]
                )
            )
            return
        }

        do {
            let (response, data) = try handler(request)
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: data)
            client.urlProtocolDidFinishLoading(self)
        } catch {
            client.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class CapturedRequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequest: URLRequest?

    func store(_ request: URLRequest) {
        lock.lock()
        storedRequest = request
        lock.unlock()
    }

    var request: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return storedRequest
    }
}

@Suite("OpenAICompatibleAICoachClient Tests")
struct AICoachClientTests {
    private func makeStubbedClient() -> OpenAICompatibleAICoachClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return OpenAICompatibleAICoachClient(session: session)
    }

    private static func makeHTTPResponse(url: URL, statusCode: Int) throws -> HTTPURLResponse {
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        ) else {
            throw NSError(
                domain: "AICoachClientTests",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create HTTPURLResponse"]
            )
        }
        return response
    }

    @Test("HTTP 401 unauthorized response surfaces AICoachError.httpError(401, ...)")
    func testHTTP401UnauthorizedThrowsHTTPError() async throws {
        let baseURL = "https://stub-401-\(UUID().uuidString).pulselog.test/v1"
        let config = AICoachConfiguration(
            isEnabled: true,
            preset: .openai,
            baseURL: baseURL,
            model: "gpt-4o-mini"
        )
        let endpoint = try #require(config.chatCompletionsURL)
        let payload = Data(#"{"error":{"message":"Invalid API key","type":"invalid_request_error"}}"#.utf8)

        StubURLProtocol.registry.register(urlString: endpoint.absoluteString) { _ in
            (try Self.makeHTTPResponse(url: endpoint, statusCode: 401), payload)
        }
        defer { StubURLProtocol.registry.unregister(urlString: endpoint.absoluteString) }

        let client = makeStubbedClient()
        do {
            _ = try await client.testConnection(config: config, apiKey: "sk-invalid")
            Issue.record("Expected AICoachError.httpError(401, ...)")
        } catch let error as AICoachError {
            if case let .httpError(statusCode, body) = error {
                #expect(statusCode == 401)
                #expect(body.contains("Invalid API key"))
            } else {
                Issue.record("Expected .httpError(401, ...), got \(error)")
            }
        }
    }

    @Test("HTTP 429 rate-limit response surfaces AICoachError.httpError(429, ...)")
    func testHTTP429RateLimitThrowsHTTPError() async throws {
        let baseURL = "https://stub-429-\(UUID().uuidString).pulselog.test/v1"
        let config = AICoachConfiguration(
            isEnabled: true,
            preset: .deepseek,
            baseURL: baseURL,
            model: "deepseek-chat"
        )
        let endpoint = try #require(config.chatCompletionsURL)
        let payload = Data(#"{"error":{"message":"Rate limit exceeded"}}"#.utf8)

        StubURLProtocol.registry.register(urlString: endpoint.absoluteString) { _ in
            (try Self.makeHTTPResponse(url: endpoint, statusCode: 429), payload)
        }
        defer { StubURLProtocol.registry.unregister(urlString: endpoint.absoluteString) }

        let client = makeStubbedClient()
        do {
            _ = try await client.testConnection(config: config, apiKey: "sk-rate-limited")
            Issue.record("Expected AICoachError.httpError(429, ...)")
        } catch let error as AICoachError {
            if case let .httpError(statusCode, body) = error {
                #expect(statusCode == 429)
                #expect(body.contains("Rate limit exceeded"))
            } else {
                Issue.record("Expected .httpError(429, ...), got \(error)")
            }
        }
    }

    @Test("HTTP 200 with empty choices array surfaces AICoachError.invalidResponse")
    func testHTTP200WithEmptyChoicesThrowsInvalidResponse() async throws {
        let baseURL = "https://stub-empty-\(UUID().uuidString).pulselog.test/v1"
        let config = AICoachConfiguration(
            isEnabled: true,
            preset: .openai,
            baseURL: baseURL,
            model: "gpt-4o-mini"
        )
        let endpoint = try #require(config.chatCompletionsURL)
        let payload = Data(#"{"choices":[]}"#.utf8)

        StubURLProtocol.registry.register(urlString: endpoint.absoluteString) { _ in
            (try Self.makeHTTPResponse(url: endpoint, statusCode: 200), payload)
        }
        defer { StubURLProtocol.registry.unregister(urlString: endpoint.absoluteString) }

        let client = makeStubbedClient()
        do {
            _ = try await client.testConnection(config: config, apiKey: "sk-valid")
            Issue.record("Expected AICoachError.invalidResponse for empty choices")
        } catch let error as AICoachError {
            if case let .invalidResponse(reason) = error {
                #expect(reason.contains("choices"))
            } else {
                Issue.record("Expected .invalidResponse, got \(error)")
            }
        }
    }

    @Test("AICoachPreset.ollama omits Authorization header when apiKey is empty and succeeds")
    func testOllamaPresetOmitsAuthorizationHeaderWhenAPIKeyIsEmpty() async throws {
        let baseURL = "http://127.0.0.1:11434/v1/\(UUID().uuidString)"
        let config = AICoachConfiguration(
            isEnabled: true,
            preset: .ollama,
            baseURL: baseURL,
            model: AICoachPreset.ollama.defaultModel
        )
        let endpoint = try #require(config.chatCompletionsURL)
        let payload = Data(#"{"choices":[{"message":{"content":"连接成功"}}]}"#.utf8)
        let capture = CapturedRequestBox()

        StubURLProtocol.registry.register(urlString: endpoint.absoluteString) { request in
            capture.store(request)
            return (try Self.makeHTTPResponse(url: endpoint, statusCode: 200), payload)
        }
        defer { StubURLProtocol.registry.unregister(urlString: endpoint.absoluteString) }

        let client = makeStubbedClient()
        let reply = try await client.testConnection(config: config, apiKey: "   ")
        #expect(reply == "连接成功")

        let sentRequest = try #require(capture.request)
        #expect(sentRequest.httpMethod == "POST")
        #expect(sentRequest.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(sentRequest.value(forHTTPHeaderField: "Authorization") == nil)
    }
}
