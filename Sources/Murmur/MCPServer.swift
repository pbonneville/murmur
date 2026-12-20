import Foundation
import Network

/// A small MCP server (Streamable HTTP, JSON responses) so Claude can control
/// Murmur mid-conversation. It listens on 127.0.0.1 only, so nothing outside
/// this Mac can reach it, and it refuses browser requests from other sites.
///
/// Endpoint: http://127.0.0.1:<port>/mcp (port 7531 unless the "mcpPort"
/// default says otherwise).
final class MCPServer: @unchecked Sendable {
    static let defaultPort: UInt16 = 7531

    private let listener: NWListener
    private let queue = DispatchQueue(label: "murmur.mcp")
    /// Handles one JSON-RPC request body on the main actor and returns the
    /// response body, or nil for a notification (no response).
    private let handle: @MainActor @Sendable (Data) -> Data?

    let port: UInt16

    init(port: UInt16, handle: @escaping @MainActor @Sendable (Data) -> Data?) throws {
        self.port = port
        self.handle = handle
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params)
    }

    func start() {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(on: connection, buffer: Data())
        }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                NSLog("Murmur MCP server failed: \(error)")
            }
        }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    // MARK: - HTTP

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let request = Self.parse(buffer) {
                self.respond(to: request, on: connection)
            } else if isComplete || error != nil || buffer.count > Self.maxBody + 16_384 {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private struct Request {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
        var badLength = false
    }

    private static let maxBody = 1 << 20

    /// Returns the request once the headers and the whole body have arrived.
    private static func parse(_ data: Data) -> Request? {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[..<split.lowerBound], encoding: .utf8)
        else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ")
        guard start.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        // A missing, negative, malformed or oversized length becomes -1, which
        // respond(to:) answers with 400.
        var length = 0
        if let raw = headers["content-length"] {
            length = Int(raw).flatMap { (0...maxBody).contains($0) ? $0 : nil } ?? -1
        }
        if length < 0 {
            return Request(method: String(start[0]), path: String(start[1]), headers: headers, body: Data(), badLength: true)
        }
        let body = data[split.upperBound...]
        guard body.count >= length else { return nil }
        return Request(method: String(start[0]), path: String(start[1]), headers: headers,
                       body: Data(body.prefix(length)))
    }

    private func respond(to request: Request, on connection: NWConnection) {
        // Refuse anything a web page could send (CSRF / DNS rebinding):
        // an Origin, if present, must be http(s) on this machine ("null" and
        // anything unparseable fail), and Host must name this machine.
        let local: Set<String> = ["127.0.0.1", "localhost", "::1", "[::1]"]
        if let origin = request.headers["origin"] {
            guard let url = URL(string: origin), ["http", "https"].contains(url.scheme ?? ""),
                  let host = url.host, local.contains(host) else {
                send(status: "403 Forbidden", body: nil, on: connection)
                return
            }
        }
        let hostHeader = request.headers["host"] ?? ""
        let hostName = hostHeader.hasPrefix("[")
            ? String(hostHeader.prefix { $0 != "]" }) + "]"
            : String(hostHeader.split(separator: ":").first ?? "")
        guard local.contains(hostName) else {
            send(status: "403 Forbidden", body: nil, on: connection)
            return
        }
        if request.badLength {
            send(status: "400 Bad Request", body: nil, on: connection)
            return
        }
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        guard path == "/mcp" || path == "/" else {
            send(status: "404 Not Found", body: nil, on: connection)
            return
        }
        guard request.method == "POST" else {
            // No server-initiated stream; clients fall back to POST only.
            send(status: "405 Method Not Allowed", body: nil, on: connection, extra: "Allow: POST\r\n")
            return
        }
        // JSON only: a plain HTML form can't send this content type, and a
        // cross-site script can't without a CORS preflight we never approve.
        guard (request.headers["content-type"] ?? "").lowercased().hasPrefix("application/json") else {
            send(status: "415 Unsupported Media Type", body: nil, on: connection)
            return
        }
        let body = request.body
        let handle = handle
        Task { @MainActor in
            let response = handle(body)
            self.send(status: response == nil ? "202 Accepted" : "200 OK", body: response, on: connection)
        }
    }

    private func send(status: String, body: Data?, on connection: NWConnection, extra: String = "") {
        var head = "HTTP/1.1 \(status)\r\nContent-Length: \(body?.count ?? 0)\r\nConnection: close\r\n\(extra)"
        if body != nil { head += "Content-Type: application/json\r\n" }
        head += "\r\n"
        var out = Data(head.utf8)
        if let body { out.append(body) }
        connection.send(content: out, completion: .contentProcessed { _ in connection.cancel() })
    }
}

// MARK: - MCP protocol and tools

/// The MCP methods and tools, run on the main actor against the live settings.
@MainActor
final class MurmurMCP {
    private let settings: FlockSettings

    init(settings: FlockSettings) { self.settings = settings }

    func handle(_ body: Data) -> Data? {
        guard let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return encode(["jsonrpc": "2.0", "id": NSNull(),
                           "error": ["code": -32700, "message": "Parse error"]])
        }
        // Notifications (no id) get no response.
        guard let id = message["id"] else { return nil }
        let method = message["method"] as? String ?? ""
        let params = message["params"] as? [String: Any] ?? [:]

        let result: [String: Any]
        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String
            let supported = ["2025-06-18", "2025-03-26", "2024-11-05"]
            result = [
                "protocolVersion": supported.contains(requested ?? "") ? requested! : supported[0],
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "murmur", "version": "0.1"],
                "instructions": Self.instructions,
            ]
        case "ping":
            result = [:]
        case "tools/list":
            result = ["tools": Self.tools]
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            let (text, isError) = call(name, args)
            result = ["content": [["type": "text", "text": text]], "isError": isError]
        default:
            return encode(["jsonrpc": "2.0", "id": id,
                           "error": ["code": -32601, "message": "Method not found: \(method)"]])
        }
        return encode(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func encode(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    private func json(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Tools

    private func call(_ name: String, _ args: [String: Any]) -> (String, Bool) {
        switch name {
        case "get_settings":
            return (json(settingsReport()), false)

        case "set_settings":
            guard let raw = args["values"] as? [String: Any], !raw.isEmpty else {
                return ("Pass \"values\": an object of setting key → number, e.g. {\"orbRadius\": 0.5}.", true)
            }
            var numbers: [String: Double] = [:]
            var bad: [String] = []
            for (key, value) in raw {
                if let n = value as? NSNumber { numbers[key] = n.doubleValue } else { bad.append(key) }
            }
            bad += settings.set(numbers)
            var report = settingsReport(only: Set(numbers.keys).subtracting(bad))
            if !bad.isEmpty {
                report["unknownOrInvalidKeys"] = bad.sorted()
                report["hint"] = "Call get_settings for the valid keys and their ranges."
            }
            return (json(report), bad.count == raw.count)

        case "show_size_guides":
            guard let visible = args["visible"] as? Bool else { return ("Pass \"visible\": true or false.", true) }
            settings.showSizeGuides = visible
            return (visible ? "Size guides on. Orb: \(ScreenSize.describe(radius: settings.tuning.orbRadius)). Flock: \(ScreenSize.describe(radius: settings.tuning.roamRadius))."
                            : "Size guides off.", false)

        case "reset_settings":
            settings.reset()
            return ("All settings are back to the defaults.", false)

        case "list_presets":
            return (json(["current": settings.currentPresetName ?? "Custom",
                          "presets": ["Default"] + settings.presets.map(\.name)]), false)

        case "apply_preset":
            guard let name = args["name"] as? String else { return ("Pass \"name\".", true) }
            if name == "Default" { settings.reset(); return ("Applied Default.", false) }
            guard let preset = settings.presets.first(where: { $0.name == name }) else {
                return ("No preset named \"\(name)\". Presets: Default, \(settings.presets.map(\.name).joined(separator: ", ")).", true)
            }
            settings.apply(preset)
            return ("Applied \"\(name)\".", false)

        case "save_preset":
            guard let name = (args["name"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
                return ("Pass \"name\".", true)
            }
            guard name != "Default" else { return ("\"Default\" is built in and can't be overwritten.", true) }
            let replacing = settings.presets.contains { $0.name == name }
            settings.savePreset(named: name)
            return (replacing ? "Replaced the preset \"\(name)\" with the current settings."
                              : "Saved the current settings as \"\(name)\".", false)

        case "delete_preset":
            guard let name = args["name"] as? String else { return ("Pass \"name\".", true) }
            guard settings.presets.contains(where: { $0.name == name }) else {
                return ("No saved preset named \"\(name)\".", true)
            }
            settings.deletePreset(named: name)
            return ("Deleted the preset \"\(name)\". The sliders didn't change.", false)

        default:
            return ("Unknown tool \"\(name)\".", true)
        }
    }

    private func settingsReport(only keys: Set<String>? = nil) -> [String: Any] {
        let values = settings.values
        let groups: [[String: Any]] = SettingsCatalog.groups.compactMap { group in
            let items: [[String: Any]] = group.settings.compactMap { info in
                if let keys, !keys.contains(info.key) { return nil }
                return ["key": info.key, "label": info.label, "value": values[info.key] ?? 0,
                        "min": info.min, "max": info.max, "integer": info.isInteger,
                        "description": info.help]
            }
            if items.isEmpty { return nil }
            return ["group": group.title, "about": group.explanation, "settings": items]
        }
        return ["currentPreset": settings.currentPresetName ?? "Custom", "groups": groups,
                "onScreen": ["orbDiameter": ScreenSize.describe(radius: settings.tuning.orbRadius),
                             "flockMaxDiameter": ScreenSize.describe(radius: settings.tuning.roamRadius),
                             "sizeGuidesVisible": settings.showSizeGuides]]
    }

    private static let instructions = """
        Murmur is the particle visual on Paul's screen that reacts to Claude's voice: \
        a starling-like murmuration while Claude is quiet, gathering into a glowing, \
        wavy orb while Claude talks. These tools read and change every setting in its \
        tuning panel and manage presets; changes show live and are saved. Call \
        get_settings first to see keys, ranges and what each one does. Values are \
        clamped to each slider's range. Moving the orb around the screen and turning \
        it into shapes are not available yet.
        """

    private static let tools: [[String: Any]] = [
        [
            "name": "get_settings",
            "description": "Every Murmur setting, grouped as in the tuning panel (Flock, Orb, Timing, Look), with its key, current value, range and a plain description. Also the current preset name (\"Custom\" if changed since).",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "set_settings",
            "description": "Change any number of settings at once by key, e.g. {\"values\": {\"orbRadius\": 0.5, \"maxSpeed\": 1.4}}. Values outside a slider's range are clamped. Returns the new values of the keys you set.",
            "inputSchema": [
                "type": "object",
                "properties": ["values": ["type": "object", "description": "Setting key → number.",
                                          "additionalProperties": ["type": "number"]]],
                "required": ["values"],
            ],
        ],
        [
            "name": "show_size_guides",
            "description": "Show or hide dashed outlines of the orb's size and the flock's maximum (roam) area, each labeled with its on-screen diameter in points and as a percent of the screen height.",
            "inputSchema": ["type": "object", "properties": ["visible": ["type": "boolean"]], "required": ["visible"]],
        ],
        [
            "name": "reset_settings",
            "description": "Put every setting back to Murmur's defaults (the \"Default\" preset).",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "list_presets",
            "description": "The saved presets, plus which one is current.",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "apply_preset",
            "description": "Switch every setting to a saved preset (or \"Default\").",
            "inputSchema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
        ],
        [
            "name": "save_preset",
            "description": "Save the current settings as a named preset. Using an existing name replaces that preset.",
            "inputSchema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
        ],
        [
            "name": "delete_preset",
            "description": "Delete a saved preset. The current settings don't change. Only do this when Paul asks.",
            "inputSchema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
        ],
    ]
}
