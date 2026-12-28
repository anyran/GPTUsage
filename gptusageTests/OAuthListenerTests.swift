import Foundation
import Testing
@testable import gptusage

/// Uses a system-assigned loopback port. No browser, OpenAI endpoint, or user credential.
@MainActor
struct OAuthListenerTests {
    @Test func aStrayRequestDoesNotEndTheAttempt() async throws {
        let server = try OAuthCallbackServer(port: 0, state: "expected", chinese: false)
        var browser: Task<Void, Error>?
        let code = try await server.waitForCallback(timeout: .seconds(10)) { port in
            browser = Task {
                let session = URLSession(configuration: .ephemeral)
                defer { session.invalidateAndCancel() }
                let base = "http://localhost:\(port)/auth/callback"
                let wrong = try #require(URL(string: base + "?state=other&code=ignored"))
                let (_, error) = try await session.data(from: wrong)
                #expect((error as? HTTPURLResponse)?.statusCode == 400)
                let right = try #require(URL(string: base + "?state=expected&code=accepted"))
                let (body, response) = try await session.data(from: right)
                #expect((response as? HTTPURLResponse)?.statusCode == 200)
                #expect(String(decoding: body, as: UTF8.self).contains("Return to GPT Usage"))
            }
        }
        #expect(code == "accepted")
        try await browser?.value
    }

    @Test func abandonedAttemptTimesOut() async throws {
        let server = try OAuthCallbackServer(port: 0, state: "expected", chinese: false)
        do {
            _ = try await server.waitForCallback(timeout: .milliseconds(150)) { _ in }
            Issue.record("Unexpected callback")
        } catch ChatGPTCredentialError.callbackTimedOut { }
    }

    @Test func cancellationWhileWaitingResumesTheCaller() async throws {
        let server = try OAuthCallbackServer(port: 0, state: "expected", chinese: false)
        let (ready, signal) = AsyncStream<Void>.makeStream()
        let pending = Task {
            try await server.waitForCallback(timeout: .seconds(5)) { _ in signal.yield(()) }
        }
        let cancel = Task {
            for await _ in ready {
                pending.cancel()
                return
            }
        }
        defer {
            signal.finish()
            cancel.cancel()
        }
        do {
            _ = try await pending.value
            Issue.record("Unexpected callback")
        } catch is CancellationError { }
    }
}
