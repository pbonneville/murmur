import Foundation

/// Whether the Murmur plugin, whose hooks report what Claude Code is doing,
/// is installed and switched on. Read from Claude Code's own files, which
/// Murmur never changes.
struct ClaudeHooks: Equatable {
    /// The plugin is installed for at least one folder, or everywhere.
    var installed = false
    /// On in every folder.
    var everywhere = false
    /// The folders it's on in, when it isn't on everywhere.
    var folders: [String] = []
    /// All of Claude Code's hooks are switched off in its settings.
    var hooksOff = false

    var enabled: Bool { !hooksOff && (everywhere || !folders.isEmpty) }

    static func read(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> ClaudeHooks {
        func json(_ url: URL) -> [String: Any] {
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        }
        /// Whether these settings switch the plugin on or off, or neither.
        func setting(_ settings: [String: Any], _ plugin: String) -> Bool? {
            (settings["enabledPlugins"] as? [String: Any])?[plugin] as? Bool
        }
        let claude = home.appending(path: ".claude")
        let user = json(claude.appending(path: "settings.json"))
        let plugins = json(claude.appending(path: "plugins/installed_plugins.json"))["plugins"] as? [String: Any] ?? [:]
        var result = ClaudeHooks()
        result.hooksOff = user["disableAllHooks"] as? Bool ?? false
        for (plugin, value) in plugins where plugin.hasPrefix("murmur@") {
            let installs = value as? [[String: Any]] ?? []
            if !installs.isEmpty { result.installed = true }
            if setting(user, plugin) == true { result.everywhere = true }
            for path in Set(installs.compactMap { $0["projectPath"] as? String }) {
                let folder = URL(fileURLWithPath: path).appending(path: ".claude")
                // The local file wins over the shared one, as in Claude Code.
                let on = setting(json(folder.appending(path: "settings.local.json")), plugin)
                    ?? setting(json(folder.appending(path: "settings.json")), plugin)
                if on == true, !result.folders.contains(path) { result.folders.append(path) }
            }
        }
        result.folders.sort()
        return result
    }

    /// One line for the tuning window.
    var summary: String {
        if !installed { return "Not installed." }
        if hooksOff { return "Installed, but hooks are switched off in Claude Code's settings." }
        if everywhere { return "On in every folder." }
        if folders.isEmpty { return "Installed, but switched off." }
        let names = folders.prefix(3).map { URL(fileURLWithPath: $0).lastPathComponent }
        let more = folders.count - names.count
        return "On in " + names.formatted(.list(type: .and)) + (more > 0 ? ", and \(more) more." : ".")
    }
}
