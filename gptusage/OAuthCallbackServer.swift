import Foundation
import Network

/// One listener per attempt. All continuation, timeout and connection changes
/// run on the main actor, including a cancellation that races listener startup.
@MainActor
final class OAuthCallbackServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.msoox.gptusage.oauth-callback")
    private let state: String
    private let chinese: Bool
    private var pending: CheckedContinuation<String, Error>?
    private var deadline: Task<Void, Never>?
    private var clients: [ObjectIdentifier: NWConnection] = [:]

    init(port: UInt16, state: String, chinese: Bool) throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        self.state = state
        self.chinese = chinese
        guard let endpoint = port == 0 ? NWEndpoint.Port.any : NWEndpoint.Port(rawValue: port),
              let listener = try? NWListener(using: parameters, on: endpoint)
        else { throw ChatGPTCredentialError.callbackPortUnavailable }
        self.listener = listener
    }

    func waitForCallback(timeout: Duration, onReady: @escaping @MainActor (UInt16) throws -> Void) async throws -> String {
        defer { withExtendedLifetime(self) {} }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                deadline = Task { [weak self] in
                    do { try await Task.sleep(for: timeout) } catch { return }
                    self?.finish(.failure(ChatGPTCredentialError.callbackTimedOut))
                }
                listener.stateUpdateHandler = { [weak self] status in
                    Task { @MainActor [weak self] in
                        guard let self, self.pending != nil else { return }
                        switch status {
                        case .ready:
                            guard let port = self.listener.port else {
                                self.finish(.failure(ChatGPTCredentialError.callbackPortUnavailable))
                                return
                            }
                            do { try onReady(port.rawValue) }
                            catch { self.finish(.failure(error)) }
                        case .waiting, .failed, .cancelled:
                            self.finish(.failure(ChatGPTCredentialError.callbackPortUnavailable))
                        default: break
                        }
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    Task { @MainActor [weak self] in
                        guard let self, self.pending != nil, self.clients.count < 8 else {
                            connection.cancel()
                            return
                        }
                        self.accept(connection)
                    }
                }
                listener.start(queue: queue)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.failure(CancellationError())) }
        }
    }

    private func accept(_ connection: NWConnection) {
        clients[ObjectIdentifier(connection)] = connection
        connection.start(queue: queue)
        receive(connection, prefix: Data())
        Task { [weak self, weak connection] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, let connection,
                  self.clients.removeValue(forKey: ObjectIdentifier(connection)) != nil else { return }
            connection.cancel()
        }
    }

    private func receive(_ connection: NWConnection, prefix: Data) {
        // TCP can deliver a single request in multiple fragments.
        let limit = 16_384
        connection.receive(minimumIncompleteLength: 1, maximumLength: limit - prefix.count) { [weak self, weak connection] data, _, complete, error in
            Task { @MainActor [weak self, weak connection] in
                guard let self, let connection, self.clients[ObjectIdentifier(connection)] != nil else { return }
                let request = prefix + (data ?? Data())
                if let end = request.range(of: Data("\r\n\r\n".utf8)), let port = self.listener.port {
                    let header = String(decoding: request[..<end.lowerBound], as: UTF8.self)
                    self.respond(to: connection, result: OAuthCallback.parse(header, port: port.rawValue, state: self.state))
                } else if error == nil, !complete, request.count < limit, data?.isEmpty == false {
                    self.receive(connection, prefix: request)
                } else {
                    self.clients.removeValue(forKey: ObjectIdentifier(connection))
                    connection.cancel()
                }
            }
        }
    }

    private func respond(to connection: NWConnection, result: OAuthCallback) {
        clients.removeValue(forKey: ObjectIdentifier(connection))
        let message: String
        switch result {
        case .authorized:
            message = chinese ? "已收到授权，请返回 GPT Usage 查看登录结果。" : "Authorization received. Return to GPT Usage to check sign-in."
        case .denied, .failed:
            message = chinese ? "授权未完成，请返回 GPT Usage 重试。" : "Authorization incomplete. Return to GPT Usage to try again."
        case .ignored:
            message = chinese ? "此请求无效或已过期。" : "Invalid or expired request."
        }
        let status = result == .ignored ? "400 Bad Request" : "200 OK"
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n\(message)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        switch result {
        case let .authorized(code): finish(.success(code))
        case .denied: finish(.failure(ChatGPTCredentialError.loginCancelled))
        case .failed: finish(.failure(ChatGPTCredentialError.callbackInvalid))
        case .ignored: break
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let continuation = pending else { return }
        pending = nil
        deadline?.cancel()
        deadline = nil
        listener.stateUpdateHandler = nil
        listener.newConnectionHandler = nil
        listener.cancel()
        for client in clients.values { client.cancel() }
        clients.removeAll()
        continuation.resume(with: result)
    }
}
