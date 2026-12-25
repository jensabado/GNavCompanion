import Foundation

/// Publishes the current phone navigation state to the HTTPS relay used by
/// the Zepp side service. The timer keeps the watch state fresh even when the
/// phone is stationary and Core Location has not emitted a new position yet.
final class RemoteRelayClient {
    private let endpoint: URL
    private let token: String
    private let queue = DispatchQueue(label: "com.jenn.gnav.relay", qos: .utility)
    private let encoder = JSONEncoder()
    private var timer: DispatchSourceTimer?
    private var latestState: NavigationState?
    private var started = false

    init?() {
        guard
            let endpointString = Bundle.main.object(forInfoDictionaryKey: "GNavRelayURL") as? String,
            let endpoint = URL(string: endpointString),
            let token = Bundle.main.object(forInfoDictionaryKey: "GNavRelayToken") as? String,
            !token.isEmpty
        else {
            return nil
        }
        self.endpoint = endpoint
        self.token = token
    }

    func start() {
        queue.async {
            self.started = true
            self.startTimerIfNeeded()
            self.sendLatestState()
        }
    }

    func update(state: NavigationState) {
        queue.async {
            guard self.started else { return }
            self.latestState = state
            self.sendLatestState()
        }
    }

    func stop() {
        queue.async {
            self.started = false
            self.timer?.setEventHandler {}
            self.timer?.cancel()
            self.timer = nil
            self.latestState = nil
            self.sendDelete()
        }
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in
            self?.sendLatestState()
        }
        self.timer = timer
        timer.resume()
    }

    private func sendLatestState() {
        guard let state = latestState, let body = try? encoder.encode(state) else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "PUT"
        request.timeoutInterval = 5
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        URLSession.shared.dataTask(with: request).resume()
    }

    private func sendDelete() {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "DELETE"
        request.timeoutInterval = 5
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request).resume()
    }
}
