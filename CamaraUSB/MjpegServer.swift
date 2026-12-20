import Foundation
import Network

/// Servidor MJPEG minimo con clave. Mismo protocolo que la version de Android.
final class MjpegServer {
    private final class Client {
        let connection: NWConnection
        var ready = false
        var sending = false
        init(_ c: NWConnection) { connection = c }
    }

    private let port: NWEndpoint.Port
    private let key: String
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "mjpeg.server")
    private var clients: [ObjectIdentifier: Client] = [:]

    private let lock = NSLock()
    private var readyCount = 0

    var onClientsChanged: ((Int) -> Void)?

    init(port: UInt16, key: String) {
        self.port = NWEndpoint.Port(rawValue: port)!
        self.key = key
    }

    var hasClients: Bool {
        lock.lock(); defer { lock.unlock() }
        return readyCount > 0
    }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params, on: port)
        l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        l.start(queue: queue)
        listener = l
    }

    func stop() {
        listener?.cancel()
        queue.async {
            self.clients.values.forEach { $0.connection.cancel() }
            self.clients.removeAll()
            self.updateCount()
        }
    }

    // MARK: conexion
    private func accept(_ conn: NWConnection) {
        let client = Client(conn)
        let id = ObjectIdentifier(client)
        clients[id] = client
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.remove(id)
            default: break
            }
        }
        conn.start(queue: queue)
        receiveRequest(client, id: id, buffer: Data())
    }

    private func receiveRequest(_ client: Client, id: ObjectIdentifier, buffer: Data) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil || (isComplete && data == nil) { self.remove(id); return }
            var buf = buffer
            if let d = data { buf.append(d) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[..<range.lowerBound], as: UTF8.self)
                self.respond(client, id: id, request: head)
            } else if buf.count > 8192 {
                self.remove(id)
            } else {
                self.receiveRequest(client, id: id, buffer: buf)
            }
        }
    }

    private func respond(_ client: Client, id: ObjectIdentifier, request: String) {
        let firstLine = request.components(separatedBy: "\r\n").first ?? ""
        guard firstLine.contains("key=\(key)") else {
            let body = "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            client.connection.send(content: Data(body.utf8),
                                   completion: .contentProcessed { [weak self] _ in self?.remove(id) })
            return
        }
        let head = "HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=frame\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
        client.connection.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] err in
            guard let self = self else { return }
            if err != nil { self.remove(id) } else { client.ready = true; self.updateCount() }
        })
    }

    private func remove(_ id: ObjectIdentifier) {
        queue.async {
            if let c = self.clients.removeValue(forKey: id) { c.connection.cancel() }
            self.updateCount()
        }
    }

    private func updateCount() {
        let n = clients.values.filter { $0.ready }.count
        lock.lock(); readyCount = n; lock.unlock()
        DispatchQueue.main.async { self.onClientsChanged?(n) }
    }

    // MARK: publicar cuadros
    func publish(jpeg: Data, rotation: Int) {
        queue.async {
            let part = "--frame\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.count)\r\nX-Rotation: \(rotation)\r\n\r\n"
            var payload = Data(part.utf8)
            payload.append(jpeg)
            payload.append(Data("\r\n".utf8))
            for (id, c) in self.clients where c.ready && !c.sending {
                c.sending = true
                c.connection.send(content: payload, completion: .contentProcessed { [weak self] err in
                    c.sending = false
                    if err != nil { self?.remove(id) }
                })
            }
        }
    }
}
