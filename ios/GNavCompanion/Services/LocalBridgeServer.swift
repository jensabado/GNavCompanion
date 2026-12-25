import Foundation
import Network

final class LocalBridgeServer {
    private let queue = DispatchQueue(label: "com.jenn.gnav.bridge", qos: .userInitiated)
    private let lock = NSLock()
    private var listener: NWListener?
    private var stateData = Data("{}".utf8)
    private let port: UInt16 = 8765

    func start() {
        guard listener == nil else { return }
        do {
            let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state {
                    NSLog("GNav bridge failed: %@", error.localizedDescription)
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            NSLog("GNav bridge could not start: %@", error.localizedDescription)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    func update(state: NavigationState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        lock.lock()
        stateData = data
        lock.unlock()
    }

    private func currentStateData() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return stateData
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }

            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let isStateRequest = request.hasPrefix("GET /v1/state")
            let body = isStateRequest ? self.currentStateData() : Data("{\"error\":\"not_found\"}".utf8)
            let status = isStateRequest ? "200 OK" : "404 Not Found"
            let headers = [
                "HTTP/1.1 \(status)",
                "Content-Type: application/json",
                "Content-Length: \(body.count)",
                "Connection: close",
                "Cache-Control: no-store",
                "\r\n",
            ].joined(separator: "\r\n")
            connection.send(content: Data(headers.utf8) + body, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}
