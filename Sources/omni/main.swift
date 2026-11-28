import Foundation
import OmniCore

// omni: the Omni recorder from a terminal or an agent.
//   omni run                     headless recorder + HTTP (when the app is not running)
//   omni status | notes [N] [query] | record | stop | arm on|off | margin DB | delete STEM
//   omni transcribe FILE         one file -> text (Parakeet v3, local)
//   omni mcp                     MCP server on stdio (tools proxy to the running app or `omni run`)

let cfg = Config.load()
let base = "http://127.0.0.1:\(cfg.port)"

func call(_ method: String, _ path: String) -> (Int, Data) {
    var req = URLRequest(url: URL(string: base + path)!)
    req.httpMethod = method
    req.timeoutInterval = 5
    let sem = DispatchSemaphore(value: 0)
    var out: (Int, Data) = (0, Data())
    URLSession.shared.dataTask(with: req) { d, r, e in
        if let e {
            let msg = "Omni is not running (\(e.localizedDescription)); open the app or `omni run`"
            out = (0, (try? JSONSerialization.data(withJSONObject: ["error": msg])) ?? Data())
        } else {
            out = ((r as? HTTPURLResponse)?.statusCode ?? 0, d ?? Data())
        }
        sem.signal()
    }.resume()
    sem.wait()
    return out
}

func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }

func printOut(_ r: (Int, Data)) -> Never {
    FileHandle.standardOutput.write(r.1)
    print()
    exit(r.0 >= 200 && r.0 < 300 ? 0 : 1)
}

let args = Array(CommandLine.arguments.dropFirst())
let rest = Array(args.dropFirst())
switch args.first ?? "status" {
case "run":
    let rec = Recorder(config: cfg)
    rec.start()
    let server = Server(recorder: rec)
    do { try server.start(port: cfg.port) } catch { print("port \(cfg.port): \(error)"); exit(1) }
    print("Omni on \(base); notes in \(cfg.notesDir)")
    dispatchMain()
case "status": printOut(call("GET", "/status"))
case "notes":
    let n = rest.first.flatMap { Int($0) }
    let query = (n == nil ? rest : Array(rest.dropFirst())).joined(separator: " ")
    printOut(call("GET", "/notes?n=\(n ?? 10)" + (query.isEmpty ? "" : "&q=\(q(query))")))
case "record": printOut(call("POST", "/record"))
case "stop": printOut(call("POST", "/stop"))
case "arm": printOut(call("POST", "/arm?on=\(rest.first == "off" ? "0" : "1")"))
case "margin": printOut(call("POST", "/margin?db=\(rest.first ?? "10")"))
case "delete":
    guard let stem = rest.first else { print("omni delete STEM"); exit(2) }
    printOut(call("POST", "/delete?stem=\(q(rest.joined(separator: " ")))") )
case "transcribe":
    guard let path = rest.first else { print("omni transcribe FILE"); exit(2) }
    let t = Transcriber(dir: URL(fileURLWithPath: cfg.notesDir), language: cfg.language,
                        allowDownload: cfg.allowModelDownload)
    let url = URL(fileURLWithPath: path)
    Task {
        do { print(try await t.text(of: url)); exit(0) } catch { print("transcribe: \(error)"); exit(1) }
    }
    dispatchMain()
case "mcp":
    MCP.serve(call: call)
default:
    print("omni run | status | notes [N] [query] | record | stop | arm on|off | margin DB | delete STEM | transcribe FILE | mcp")
    exit(2)
}
