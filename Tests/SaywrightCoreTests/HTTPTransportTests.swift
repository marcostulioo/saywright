import Foundation
import Network
import Synchronization
import Testing
@testable import SaywrightCore

@Suite(.timeLimit(.minutes(1))) struct HTTPTransportTests {
    /// A redirect would send the dictation again to wherever it points, even away from this Mac.
    @Test(arguments: [307, 308, 302]) func redirectsAreNotFollowed(status: Int) async throws {
        let other = try await LocalServer { _ in "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok" }
        let server = try await LocalServer { _ in
            "HTTP/1.1 \(status) Moved\r\nLocation: http://127.0.0.1:\(other.port)/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)/v1")!)
        request.httpMethod = "POST"
        request.httpBody = Data("private".utf8)
        let (_, response) = try await urlSessionTransport(request)
        #expect(response.statusCode == status)
        #expect(server.requests == 1)
        #expect(other.requests == 0)
    }
}

/// Answers every request on a free port of this Mac.
private final class LocalServer: Sendable {
    private let listener: NWListener
    private let count = Mutex(0)
    var requests: Int { count.withLock { $0 } }
    var port: UInt16 { listener.port!.rawValue }

    init(answer: @escaping @Sendable (Data) -> String) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
                self?.count.withLock { $0 += 1 }
                connection.send(content: Data(answer(data ?? Data()).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let (states, continuation) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { continuation.yield($0) }
        listener.start(queue: .global())
        for await state in states {
            if case .ready = state { break }
            if case .failed(let error) = state { throw error }
        }
    }

    deinit { listener.cancel() }
}
