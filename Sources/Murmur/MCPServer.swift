import AppKit
import Foundation
import Network
import QuartzCore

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
    private let capture: CaptureController
    private let window: () -> NSWindow?
    private let tuningWindow: () -> NSWindow?

    init(settings: FlockSettings, capture: CaptureController, window: @escaping () -> NSWindow?,
         tuningWindow: @escaping () -> NSWindow?) {
        self.settings = settings
        self.capture = capture
        self.window = window
        self.tuningWindow = tuningWindow
    }

    /// Moves or resizes a window from any subset of x, y, width and height.
    private func setFrame(of w: NSWindow, _ f: [String: Any]) {
        var frame = w.frame
        if let v = (f["width"] as? NSNumber)?.doubleValue { frame.size.width = max(v, w.minSize.width) }
        if var v = (f["height"] as? NSNumber)?.doubleValue {
            v = max(v, w.minSize.height)
            frame.origin.y += frame.size.height - v  // keep the top edge put
            frame.size.height = v
        }
        if let v = (f["x"] as? NSNumber)?.doubleValue { frame.origin.x = v }
        if let v = (f["y"] as? NSNumber)?.doubleValue { frame.origin.y = v }
        w.setFrame(frame, display: true, animate: false)
    }

    private func frameReport(_ w: NSWindow?) -> [String: Int] {
        guard let f = w?.frame else { return [:] }
        return ["x": Int(f.minX), "y": Int(f.minY), "width": Int(f.width), "height": Int(f.height)]
    }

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

        case "get_app_options":
            return (json(appOptions()), false)

        case "set_app_options":
            var changed: [String] = []
            var bad: [String] = []
            for (key, value) in args {
                switch key {
                case "source":
                    if let raw = value as? String, let sel = SourceSelection(rawValue: raw) {
                        capture.selection = sel; changed.append(key)
                    } else { bad.append(key) }
                case "sizeGuides":
                    if let on = value as? Bool { settings.showSizeGuides = on; changed.append(key) } else { bad.append(key) }
                case "tuningPanel":
                    if let on = value as? Bool { settings.showTuningPanel = on; changed.append(key) } else { bad.append(key) }
                case "tuningTab":
                    if let tab = (value as? String).flatMap({ TuningTab(rawValue: $0.lowercased()) }) {
                        settings.tuningTab = tab; changed.append(key)
                    } else { bad.append(key) }
                case "workingLook", "waitingLook":
                    if let look = value as? String, settings.stateLookNames.contains(look) {
                        if key == "workingLook" { settings.workingLook = look } else { settings.waitingLook = look }
                        changed.append(key)
                    } else { bad.append(key) }
                case "murmurOnly":
                    if let on = value as? Bool { settings.murmurOnly = on; changed.append(key) } else { bad.append(key) }
                case "shape":
                    if value is NSNull || (value as? String)?.isEmpty == true {
                        settings.clearShape(); changed.append(key)
                    } else if let name = value as? String, settings.formShape(symbol: name) {
                        changed.append(key)
                    } else { bad.append(key) }
                case "listenToMe":
                    if let on = value as? Bool { MicListener.shared.enabled = on; changed.append(key) } else { bad.append(key) }
                case "micInput":
                    if let name = value as? String {
                        let wanted = name.trimmingCharacters(in: .whitespaces)
                        if wanted.isEmpty || wanted.lowercased() == "default" {
                            MicListener.shared.inputUID = ""; changed.append(key)
                        } else if let input = MicListener.inputs().first(where: {
                            $0.uid == wanted || $0.name.localizedCaseInsensitiveCompare(wanted) == .orderedSame
                        }) {
                            MicListener.shared.inputUID = input.uid; changed.append(key)
                        } else { bad.append(key) }
                    } else { bad.append(key) }
                case "glassBlur":
                    if let v = (value as? NSNumber)?.doubleValue { settings.glassBlur = min(max(v, 0), 1); changed.append(key) } else { bad.append(key) }
                case "glassOpacity":
                    if let v = (value as? NSNumber)?.doubleValue { settings.glassOpacity = min(max(v, 0), 1); changed.append(key) } else { bad.append(key) }
                case "windowBackground":
                    if let kind = (value as? String).flatMap({ WindowBackground(rawValue: $0.lowercased()) }) {
                        settings.windowBackground = kind; changed.append(key)
                    } else { bad.append(key) }
                case "windowColor":
                    if let color = (value as? String).flatMap(WindowColor.init(hex:)) {
                        settings.windowColor = color; changed.append(key)
                    } else { bad.append(key) }
                case "windowVisible":
                    if let on = value as? Bool, let w = window() {
                        if on { NSApp.activate(); w.makeKeyAndOrderFront(nil) } else { w.orderOut(nil) }
                        changed.append(key)
                    } else { bad.append(key) }
                case "window", "tuningWindow":
                    if let w = key == "window" ? window() : tuningWindow(), let f = value as? [String: Any] {
                        setFrame(of: w, f); changed.append(key)
                    } else { bad.append(key) }
                default:
                    bad.append(key)
                }
            }
            var report = appOptions()
            if !bad.isEmpty { report["unknownOrInvalid"] = bad.sorted() }
            return (json(report), changed.isEmpty)

        case "form_shape":
            guard let name = args["symbol"] as? String, !name.isEmpty else {
                return ("Pass \"symbol\": an SF Symbol name, such as \"heart.fill\" or \"hand.point.up.fill\".", true)
            }
            guard settings.formShape(symbol: name) else {
                return ("There's no SF Symbol named \"\(name)\". Filled ones (\"star.fill\") read best.", true)
            }
            return ("The flock is forming \"\(name)\". Shape pull is \(settings.tuning.shapePull); clear_shape lets it go.", false)

        case "set_claude_state":
            guard let report = (args["state"] as? String).flatMap(ClaudeActivity.Report.init(rawValue:)) else {
                return ("Pass \"state\": thinking, waiting, resumed or done.", true)
            }
            func id(_ key: String) -> String { (args[key] as? String).map { String($0.prefix(200)) } ?? "" }
            ClaudeActivity.shared.report(report, session: id("session"), agent: id("agent"), tool: id("tool"))
            return ("Showing: \(ClaudeActivity.shared.state().rawValue).", false)

        case "test_speech":
            guard let play = args["play"] as? Bool else { return ("Pass \"play\": true or false.", true) }
            if play { TestSpeech.shared.start() } else { TestSpeech.shared.stop() }
            return (play ? "Playing the test speech out loud; the orb reacts as it does to Claude." : "Test speech stopped.", false)

        case "clear_shape":
            settings.clearShape()
            return ("Shape cleared: the flock is free again.", false)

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
                          "loaded": settings.activePreset ?? "none", "edited": settings.presetEdited,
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

        case "revert_preset":
            guard let name = settings.activePreset else { return ("No preset is loaded.", true) }
            settings.revertToPreset()
            return ("Back to \"\(name)\" as it was saved.", false)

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

    private func appOptions() -> [String: Any] {
        let status: String
        switch capture.status {
        case .starting: status = "starting"
        case .needsPermission: status = "needs Screen Recording permission"
        case .waitingForApp: status = "waiting for a Claude app to start"
        case .capturing(let sources): status = "listening to " + sources.map(\.displayName).joined(separator: " and ")
        case .failed(let message): status = "failed: \(message)"
        }
        // Not which folders: any local program can ask, and the names of the
        // user's projects are only for the tuning window.
        let hooks = ClaudeHooks.read()
        var claudeHooks: [String: Any] = ["installed": hooks.installed, "enabled": hooks.enabled,
                                          "everywhere": hooks.everywhere, "folderCount": hooks.folders.count]
        if let heard = ClaudeActivity.shared.lastHeard {
            claudeHooks["lastHeardSecondsAgo"] = Int(CACurrentMediaTime() - heard)
        }
        return [
            "source": capture.selection.rawValue,
            "sourceChoices": SourceSelection.allCases.map(\.rawValue),
            "sizeGuides": settings.showSizeGuides,
            "tuningPanel": settings.showTuningPanel,
            "tuningTab": settings.tuningTab.rawValue,
            "tuningTabChoices": TuningTab.allCases.map(\.rawValue),
            "murmurOnly": settings.murmurOnly,
            "windowVisible": window()?.isVisible ?? false,
            "windowBackground": settings.windowBackground.rawValue,
            "windowColor": settings.windowColor.hex,
            "windowBackgroundChoices": WindowBackground.allCases.map(\.rawValue),
            "glassOpacity": settings.glassOpacity,
            "glassBlur": settings.glassBlur,
            "listenToMe": MicListener.shared.enabled,
            "micInput": MicListener.shared.inputName,
            "micInputs": ["Default input"] + MicListener.inputs().map(\.name),
            "micStatus": MicListener.shared.status.rawValue
                + (MicListener.shared.detail.isEmpty ? "" : ": " + MicListener.shared.detail),
            "shape": settings.shapeName ?? "",
            "claudeState": ClaudeActivity.shared.state().rawValue,
            "testSpeech": TestSpeech.shared.problem ?? (TestSpeech.shared.isPlaying ? "playing" : "off"),
            "claudeHooks": claudeHooks,
            "workingLook": settings.workingLook,
            "waitingLook": settings.waitingLook,
            "stateLookChoices": settings.stateLookNames,
            "window": frameReport(window()),
            "tuningWindow": frameReport(tuningWindow()),
            "status": status,
            "voiceLevel": Int((max(capture.meter.level(at: CACurrentMediaTime()), TestSpeech.shared.meter.level(at: CACurrentMediaTime())) * 100).rounded()),
        ]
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
                             "orbMaxDiameter": ScreenSize.describe(radius: max(settings.tuning.orbMaxRadius, settings.tuning.orbRadius)),
                             "flockMaxDiameter": ScreenSize.describe(radius: settings.tuning.roamRadius),
                             "backdropFlockDiameter": "\(Int((Backdrop.flockRadius(settings.tuning) * 2).rounded())) pt",
                             "sizeGuidesVisible": settings.showSizeGuides]]
    }

    private static let instructions = """
        Murmur is the particle visual on the user's screen that reacts to Claude's voice: \
        a starling-like murmuration while Claude is quiet, gathering into a glowing, \
        wavy orb while Claude talks. These tools read and change every setting in its \
        tuning window and manage presets; changes show live and are saved. Call \
        get_settings first to see keys, ranges and what each one does. Values are \
        clamped to each slider's range. get_app_options / set_app_options cover the \
        rest of the app (which Claude app to follow, the size guides, the tuning window). \
        form_shape makes the flock loosely form a shape. Moving the orb around the screen \
        is not available yet.
        """

    private static let tools: [[String: Any]] = [
        [
            "name": "get_settings",
            "description": "Every Murmur setting, grouped as in the tuning window's tabs (Feel, Flock, Orb, Timing, Look, Listening), with its key, current value, range and a plain description. Also the current preset name (\"Custom\" if changed since).",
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
            "name": "form_shape",
            "description": "Make the flock loosely form a shape: an SF Symbol, by name (filled ones read best, e.g. \"heart.fill\", \"star.fill\", \"hand.point.up.fill\", \"a.circle.fill\"). The birds keep moving while they hold it; the Shape pull setting sets how crisply. When Claude talks they still gather into the orb, then return to the shape. Not saved; clear_shape lets the flock go.",
            "inputSchema": ["type": "object", "properties": ["symbol": ["type": "string"]], "required": ["symbol"]],
        ],
        [
            "name": "clear_shape",
            "description": "Let the flock go from its shape, back to the free murmuration.",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "set_claude_state",
            "description": "Show what Claude Code is doing as a temporary look: thinking (unless workingLook in the app options says otherwise, the flock turns blue, tightens, churns and breathes), waiting (for the user: nearly still and amber, unless waitingLook says otherwise), resumed (the wait is over), done (back to the plain flock). Settings and presets don't change, Claude's voice always takes over with the orb, and a state that's never cleared times out. The Murmur plugin's hooks call this on their own, so don't call it unless asked. session keeps several sessions apart; a waiting one shows first. agent (a subagent's id) and tool (a tool's name) say what a wait belongs to: thinking or resumed with a tool ends only that tool's wait, and without one ends all of that agent's. The current state is claudeState in get_app_options.",
            "inputSchema": [
                "type": "object",
                "properties": ["state": ["type": "string", "enum": ClaudeActivity.Report.allCases.map(\.rawValue)],
                               "session": ["type": "string"],
                               "agent": ["type": "string"],
                               "tool": ["type": "string"]],
                "required": ["state"],
            ],
        ],
        [
            "name": "test_speech",
            "description": "Play (or stop) a short test passage, about 20 seconds, out loud through the Mac's speakers in its own voice. The orb reacts as it does to Claude's voice, so tuning can be watched without Claude talking. It makes sound, so only play it when the user wants to hear it. testSpeech in get_app_options says whether it's playing.",
            "inputSchema": [
                "type": "object",
                "properties": ["play": ["type": "boolean"]],
                "required": ["play"],
            ],
        ],
        [
            "name": "get_app_options",
            "description": "Murmur's app options and status: which Claude app it listens to (source: duet, desktop or both), whether the size guides and the tuning window are showing, whether murmur-only mode is on, the normal window's background (windowBackground, windowBackgroundChoices, windowColor), the capture status, what Claude Code is doing (claudeState) and whether its hooks are installed, on and being heard from (claudeHooks; read only), the look for each state (workingLook, waitingLook, stateLookChoices), the current voice level (0-100), and listening to the user: listenToMe, micInput, micInputs (the inputs to choose from) and micStatus. The user's live loudness is deliberately not reported: any local program can reach this server, and it shouldn't be able to tell when the user is talking.",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "set_app_options",
            "description": "Change app options (any subset): source (\"duet\", \"desktop\" or \"both\": which Claude app's voice to follow), sizeGuides (show the size rings), tuningPanel (open or close the tuning window, which holds every slider), tuningTab (which of its tabs is open), tuningWindow (its place and size, like window), workingLook and waitingLook (what the flock shows while Claude Code works or waits for the user: a preset's name, \"Built-in\" for Murmur's own blue or amber look, or \"No change\"; stateLookChoices in get_app_options lists them; the orb and the number of dots stay as set), murmurOnly (true: just the flock on a see-through, borderless window floating above other windows; false: the normal window), windowVisible (show or hide Murmur's window), windowBackground (what's behind the flock in the normal window: \"glass\", the default, see-through frosted glass; or \"solid\"; murmur-only mode is always see-through), windowColor (\"#RRGGBB\": the solid background's color, or the glass's tint; black by default), glassOpacity (with the glass background, how strong the tint is: 0 just the blur, 1 solid), glassBlur (with the glass background, how much it blurs what's behind it, 0 clear to 1 full blur), listenToMe (true: the flock bounces lightly while the user talks, from the microphone, and ignores noise that isn't a voice; macOS asks for microphone permission the first time; the Listening bounce setting sets how much), micInput (which input to listen to: a name from micInputs in get_app_options, or \"default\"), shape (an SF Symbol name for the flock to loosely form, or \"\" to clear it), window ({x, y, width, height} in screen points, any subset; y is the bottom edge, as macOS counts it).",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "source": ["type": "string", "enum": ["duet", "desktop", "both"]],
                    "sizeGuides": ["type": "boolean"],
                    "tuningPanel": ["type": "boolean"],
                    "tuningTab": ["type": "string", "enum": TuningTab.allCases.map(\.rawValue)],
                    "murmurOnly": ["type": "boolean"],
                    "workingLook": ["type": "string"],
                    "waitingLook": ["type": "string"],
                    "windowVisible": ["type": "boolean"],
                    "windowBackground": ["type": "string", "enum": WindowBackground.allCases.map(\.rawValue)],
                    "windowColor": ["type": "string"],
                    "glassOpacity": ["type": "number", "minimum": 0, "maximum": 1],
                    "glassBlur": ["type": "number", "minimum": 0, "maximum": 1],
                    "listenToMe": ["type": "boolean"],
                    "micInput": ["type": "string"],
                    "shape": ["type": "string"],
                    "window": [
                        "type": "object",
                        "properties": ["x": ["type": "number"], "y": ["type": "number"],
                                       "width": ["type": "number"], "height": ["type": "number"]],
                    ],
                    "tuningWindow": [
                        "type": "object",
                        "properties": ["x": ["type": "number"], "y": ["type": "number"],
                                       "width": ["type": "number"], "height": ["type": "number"]],
                    ],
                ],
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
            "description": "The saved presets; which one the settings match exactly (current, or Custom); which one was loaded last (loaded); and whether the settings have changed since (edited). To update the loaded preset, call save_preset with its name.",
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
            "name": "revert_preset",
            "description": "Drop the changes made since the loaded preset was applied or saved.",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "delete_preset",
            "description": "Delete a saved preset. The current settings don't change. Only do this when the user asks.",
            "inputSchema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
        ],
    ]
}
