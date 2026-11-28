import Foundation
import Network

/// The control harness: JSON over HTTP on 127.0.0.1 only. The CLI, the MCP server and curl all speak to it.
///   GET  /status          GET  /notes?n=20&q=words
///   POST /arm?on=1|0      POST /record        POST /stop
///   POST /margin?db=10    POST /delete?stem=...
public final class Server: @unchecked Sendable {
    private let rec: Recorder
    private var listener: NWListener?
    private let q = DispatchQueue(label: "omni.http")

    public init(recorder: Recorder) { rec = recorder }

    public func start(port: UInt16) throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params)
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.start(queue: q)
        listener = l
    }

    private func serve(_ c: NWConnection) {
        c.start(queue: q)
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self, let data, let head = String(data: data, encoding: .utf8)?.split(separator: "\r\n").first
            else { c.cancel(); return }
            let parts = head.split(separator: " ")
            let (code, body) = parts.count >= 2
                ? self.route(method: String(parts[0]), target: String(parts[1]))
                : (400, Self.json(["error": "bad request"]))
            let resp = "HTTP/1.1 \(code) OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\n"
                + "Connection: close\r\n\r\n"
            c.send(content: Data(resp.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
        }
    }

    func route(method: String, target: String) -> (Int, Data) {
        let comps = URLComponents(string: target)
        let path = comps?.path ?? target
        var arg: [String: String] = [:]
        for i in comps?.queryItems ?? [] { arg[i.name] = i.value ?? "" }
        switch (method, path) {
        case ("GET", "/status"), ("GET", "/"):
            return (200, Self.encode(rec.snapshot()))
        case ("GET", "/notes"):
            let n = Int(arg["n"] ?? "") ?? 20
            let query = arg["q"] ?? ""
            return (200, Self.encode(Array(rec.notes().filter { $0.matches(query) }.prefix(n))))
        case ("POST", "/arm"):
            rec.setArmed(arg["on"] != "0")
            return (200, Self.json(["armed": arg["on"] != "0"]))
        case ("POST", "/record"):
            rec.record()
            return (200, Self.json(["recording": true]))
        case ("POST", "/stop"):
            rec.stop()
            return (200, Self.json(["recording": false]))
        case ("POST", "/margin"):
            guard let db = Float(arg["db"] ?? ""), db > 0, db < 40 else { return (400, Self.json(["error": "db in 0..40"])) }
            rec.setMargin(db)
            return (200, Self.json(["margin_db": db]))
        case ("POST", "/delete"):
            let stem = arg["stem"] ?? ""
            guard !stem.isEmpty, !stem.contains("/") else { return (400, Self.json(["error": "stem"])) }
            rec.delete(stem)
            return (200, Self.json(["deleted": stem]))
        default:
            return (404, Self.json(["error": "no route \(method) \(path)"]))
        }
    }

    static func encode<T: Encodable>(_ v: T) -> Data { (try? Note.encoder.encode(v)) ?? Data("{}".utf8) }
    static func json(_ v: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys])) ?? Data("{}".utf8)
    }
}
