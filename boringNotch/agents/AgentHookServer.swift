//
//  AgentHookServer.swift
//  boringNotch
//
//  Minimal HTTP server on 127.0.0.1 that receives hook events from Claude Code and Antigravity.
//

import AgentsKit
import Foundation
import Network

final class AgentHookServer {
    enum Status: Equatable {
        case stopped
        case listening(port: UInt16)
        case failed(String)
    }

    var onStatusChange: ((Status) -> Void)?
    private let onRequest: (HTTPRequest) -> Void
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "boringNotch.agents.hookserver")

    init(onRequest: @escaping (HTTPRequest) -> Void) {
        self.onRequest = onRequest
    }

    func start(port: UInt16) {
        stop()
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStatusChange?(.failed("Porta non valida"))
            return
        }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        params.allowLocalEndpointReuse = true
        do {
            let listener = try NWListener(using: params)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: self?.onStatusChange?(.listening(port: port))
                case .failed(let error):
                    self?.onStatusChange?(.failed("Porta \(port) non disponibile: \(error.localizedDescription)"))
                    self?.listener?.cancel()
                case .cancelled: self?.onStatusChange?(.stopped)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            onStatusChange?(.failed("Porta \(port) non disponibile: \(error.localizedDescription)"))
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        if case let .hostPort(host, _) = connection.endpoint, !Self.isLoopback(host) {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequestParser.parse(buffer) {
            case .complete(let request, _):
                let response: String
                switch (request.method, request.path) {
                case ("GET", "/health"):
                    response = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
                case ("POST", "/claude"), ("POST", "/antigravity"):
                    response = "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n"
                    self.onRequest(request)
                default:
                    response = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                }
                self.reply(response, on: connection)
            case .invalid:
                self.reply("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", on: connection)
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private func reply(_ text: String, on connection: NWConnection) {
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func isLoopback(_ host: NWEndpoint.Host) -> Bool {
        switch host {
        case .ipv4(let a): return a.isLoopback
        case .ipv6(let a): return a.isLoopback
        case .name(let n, _): return n == "localhost"
        @unknown default: return false
        }
    }
}
