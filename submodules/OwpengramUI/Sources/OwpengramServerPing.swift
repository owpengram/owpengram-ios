import Foundation
import Network

/// TCP connect latency to host:port (the server picker's online check, like desktop/Android).
/// Calls back once on the main queue with milliseconds, or nil when unreachable within `timeout`.
public final class OwpengramServerPing {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "org.owpengram.server-ping")
    private var completion: ((Int?) -> Void)?
    private var startTime: CFAbsoluteTime = 0.0

    public init?(host: String, port: Int32) {
        guard port > 0, port <= 65535, let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return nil
        }
        let parameters = NWParameters.tcp
        self.connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
    }

    public func start(timeout: Double = 4.0, completion: @escaping (Int?) -> Void) {
        self.completion = completion
        self.startTime = CFAbsoluteTimeGetCurrent()
        self.connection.stateUpdateHandler = { [weak self] state in
            guard let self else {
                return
            }
            switch state {
            case .ready:
                let elapsed = Int(((CFAbsoluteTimeGetCurrent() - self.startTime) * 1000.0).rounded())
                self.finish(max(1, elapsed))
            case .failed, .cancelled:
                self.finish(nil)
            case .waiting:
                self.finish(nil)
            default:
                break
            }
        }
        self.connection.start(queue: self.queue)
        self.queue.asyncAfter(deadline: .now() + timeout, execute: { [weak self] in
            self?.finish(nil)
        })
    }

    public func cancel() {
        self.queue.async { [weak self] in
            self?.completion = nil
            self?.connection.cancel()
        }
    }

    private func finish(_ result: Int?) {
        guard let completion = self.completion else {
            return
        }
        self.completion = nil
        self.connection.stateUpdateHandler = nil
        self.connection.cancel()
        DispatchQueue.main.async {
            completion(result)
        }
    }
}
