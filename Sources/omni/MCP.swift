import Foundation

/// A minimal MCP server (JSON-RPC 2.0, one message per line on stdio). Every tool proxies to the app's HTTP.
enum MCP {
    typealias Call = (String, String) -> (Int, Data)

    static let tools: [[String: Any]] = [
        tool("status", "What the Omni wearable recorder sees now: device, battery, connection, live level, noise floor, "
             + "whether a phrase is being recorded, the last note."),
        tool("notes", "The latest voice notes (one phrase each: wav + json, transcript in `text`), newest first. "
             + "With `query`, only notes whose transcript contains all its words.",
             ["n": ["type": "integer", "description": "how many (default 10)"],
              "query": ["type": "string", "description": "words to find in the transcripts"]]),
        tool("record", "Start a note now, without waiting for speech."),
        tool("stop", "End the current note now."),
        tool("arm", "Turn automatic catching of phrases on or off.", ["on": ["type": "boolean"]], required: ["on"]),
        tool("margin", "How many dB over the room's noise floor counts as speech (default 10).",
             ["db": ["type": "number"]], required: ["db"]),
        tool("delete", "Delete one note (its wav, json and txt).", ["stem": ["type": "string"]], required: ["stem"]),
    ]

    static func tool(_ name: String, _ desc: String, _ props: [String: Any] = [:], required: [String] = []) -> [String: Any] {
        ["name": name, "description": desc,
         "inputSchema": ["type": "object", "properties": props, "required": required] as [String: Any]]
    }

    static func serve(call: Call) -> Never {
        while let line = readLine(strippingNewline: true) {
            guard let msg = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let method = msg["method"] as? String else { continue }
            let id = msg["id"]
            let params = msg["params"] as? [String: Any] ?? [:]
            guard id != nil else { continue }        // notifications need no answer
            switch method {
            case "initialize":
                reply(id, ["protocolVersion": (params["protocolVersion"] as? String) ?? "2025-06-18",
                           "capabilities": ["tools": [:] as [String: Any]],
                           "serverInfo": ["name": "omni", "version": "0.1.0"]])
            case "tools/list":
                reply(id, ["tools": tools])
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let a = params["arguments"] as? [String: Any] ?? [:]
                let (ok, text) = run(name, a, call: call)
                reply(id, ["content": [["type": "text", "text": text]], "isError": !ok])
            case "ping":
                reply(id, [:])
            default:
                send(["jsonrpc": "2.0", "id": id!, "error": ["code": -32601, "message": "no method \(method)"]])
            }
        }
        exit(0)
    }

    static func run(_ name: String, _ a: [String: Any], call: Call) -> (Bool, String) {
        func http(_ m: String, _ p: String) -> (Bool, String) {
            let r = call(m, p)
            return (r.0 >= 200 && r.0 < 300, String(decoding: r.1, as: UTF8.self))
        }
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
        switch name {
        case "status": return http("GET", "/status")
        case "notes":
            let query = a["query"] as? String ?? ""
            return http("GET", "/notes?n=\(a["n"] as? Int ?? 10)" + (query.isEmpty ? "" : "&q=\(enc(query))"))
        case "record": return http("POST", "/record")
        case "stop": return http("POST", "/stop")
        case "arm": return http("POST", "/arm?on=\((a["on"] as? Bool ?? true) ? 1 : 0)")
        case "margin": return http("POST", "/margin?db=\((a["db"] as? NSNumber)?.doubleValue ?? 10)")
        case "delete": return http("POST", "/delete?stem=\(enc(a["stem"] as? String ?? ""))")
        default: return (false, "unknown tool \(name)")
        }
    }

    static func reply(_ id: Any?, _ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id!, "result": result]) }

    static func send(_ v: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: v) else { return }
        FileHandle.standardOutput.write(d + Data("\n".utf8))
    }
}
