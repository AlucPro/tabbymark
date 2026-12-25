import Foundation

typealias JSON = [String: Any]

final class Settings {
    let directory: URL
    var file: URL { directory.appendingPathComponent("config.json") }
    var themes: URL { directory.appendingPathComponent("themes", isDirectory: true) }
    private(set) var values: JSON = [:]
    private(set) var notice: String?
    private var writable = false
    private var cachedCustomThemes: [JSON]?
    private let defaults: JSON = [
        "version": 1, "recentFolders": [String](), "lastFolder": "", "lastFile": "",
        "theme": "classic", "sidebar": true, "themePrefs": JSON(), "autoSave": "onChange"
    ]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        directory = home.appendingPathComponent(".config/tabbymark", isDirectory: true)
    }

    func load() throws {
        let manager = FileManager.default
        // A failed read must never turn the next UI preference change into an overwrite.
        writable = false
        try manager.createDirectory(at: themes, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if manager.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            if let object = try? JSONSerialization.jsonObject(with: data) as? JSON {
                if let version = object["version"] as? Int, version > 1 {
                    notice = "配置来自更新版本，本次仅使用默认值，不会覆盖原配置。"
                    values = defaults
                    return
                }
                values = object
            } else {
                let backup = directory.appendingPathComponent("config.broken-\(UUID().uuidString).json")
                try manager.copyItem(at: file, to: backup)
                notice = "配置无法解析，原文件已备份为 \(backup.lastPathComponent)。"
            }
        }
        for (key, fallback) in defaults where values[key] == nil { values[key] = fallback }
        if values["themePrefs"] as? JSON == nil { values["themePrefs"] = JSON() }
        values["version"] = 1
        migrateMonospaceGrid()
        writable = true
        cachedCustomThemes = nil
        try write()
    }

    func update(_ changes: JSON) throws {
        values.merge(changes) { _, new in new }
        try write()
    }

    private func write() throws {
        guard writable else { return }
        var data = try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(10)
        if (try? Data(contentsOf: file)) == data { return }
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    var recent: [String] {
        (values["recentFolders"] as? [String] ?? []).filter {
            $0.hasPrefix("/") && LocalFiles.permitted(URL(fileURLWithPath: $0))
        }
    }

    var themePrefs: JSON { values["themePrefs"] as? JSON ?? [:] }
    static let autoSaveModes: Set<String> = ["off", "onSwitch", "onChange"]
    var autoSaveMode: String {
        let value = values["autoSave"] as? String ?? "onChange"
        return Self.autoSaveModes.contains(value) ? value : "onChange"
    }

    // Legacy global monospace grid option is now one of the per-theme paper
    // textures. Keep an explicitly enabled grid when upgrading.
    private func migrateMonospaceGrid() {
        guard var mono = values["monospace"] as? JSON, mono["monoGrid"] as? Bool == true else { return }
        var all = themePrefs
        var entry = all["monospace"] as? JSON ?? [:]
        var shared = entry["shared"] as? JSON ?? [:]
        if shared["texture"] == nil {
            shared["texture"] = "grid"
            entry["shared"] = shared
            if entry["sync"] == nil { entry["sync"] = true }
            all["monospace"] = entry
            values["themePrefs"] = all
        }
        mono.removeValue(forKey: "monoGrid")
        values["monospace"] = mono
    }

    private static let paperOptions: Set<String> = ["original", "white", "warm", "gray", "green", "night"]
    private static let textureOptions: Set<String> = ["none", "grid", "lines"]
    private static let hanOptions: Set<String> = ["theme", "wenkai", "pingfang", "songti"]

    private func cleanedThemeValues(_ value: Any?) -> JSON {
        guard let raw = value as? JSON else { return [:] }
        var clean = JSON()
        func number(_ key: String, _ low: Double, _ high: Double) {
            if let number = raw[key] as? NSNumber {
                let value = number.doubleValue
                if value.isFinite && value >= low && value <= high { clean[key] = value }
            }
        }
        number("scale", 0.8, 1.5)
        number("weight", 100, 800)
        number("leading", 1.2, 2.5)
        if let value = raw["paper"] as? String, Self.paperOptions.contains(value) { clean["paper"] = value }
        if let value = raw["texture"] as? String, Self.textureOptions.contains(value) { clean["texture"] = value }
        if let value = raw["hanFont"] as? String, Self.hanOptions.contains(value) { clean["hanFont"] = value }
        return clean
    }

    private func cleanedThemePrefs(_ raw: JSON) -> JSON {
        ["sync": raw["sync"] as? Bool ?? true,
         "shared": cleanedThemeValues(raw["shared"]),
         "writing": cleanedThemeValues(raw["writing"]),
         "reading": cleanedThemeValues(raw["reading"])]
    }

    func setThemePrefs(theme: String, prefs: JSON) throws {
        guard !theme.isEmpty, theme.count <= 200, !theme.contains(where: { $0.isNewline }) else {
            throw EditorError("主题标识无效。")
        }
        var all = themePrefs
        all[theme] = cleanedThemePrefs(prefs)
        try update(["themePrefs": all])
    }

    func remember(folder: URL?, file: URL?) throws {
        var changes: JSON = ["lastFolder": folder?.path ?? "", "lastFile": file?.path ?? ""]
        if let folder {
            changes["recentFolders"] = Array(([folder.path] + recent.filter { $0 != folder.path }).prefix(8))
        }
        try update(changes)
    }

    // A theme may supply data, never code. CSS property names are fixed by the editor.
    private func theme(at file: URL) throws -> JSON {
        guard file.pathExtension.lowercased() == "json" else { throw EditorError("请选择 JSON 主题文件。") }
        try LocalFiles.check(file)
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 65536,
              let theme = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? JSON,
              theme["version"] as? Int == 1, let name = theme["name"] as? String, !name.isEmpty,
              let tokens = theme["tokens"] as? [String: String] else {
            throw EditorError("无法载入主题。请检查 version、name 和 tokens，文件上限为 64 KiB。")
        }
        return ["id": "user:" + file.lastPathComponent, "name": name, "tokens": tokens]
    }

    func importTheme(from file: URL) throws {
        let parsed = try theme(at: file)
        let target = themes.appendingPathComponent(file.lastPathComponent)
        if file.path != target.path {
            guard !FileManager.default.fileExists(atPath: target.path) else {
                throw EditorError("已有同名主题。请重命名后再导入，或在主题文件夹中编辑原文件。")
            }
            try FileManager.default.copyItem(at: file, to: target)
        }
        cachedCustomThemes = nil
        try update(["theme": parsed["id"]!])
    }

    func reloadCustomThemes() {
        cachedCustomThemes = nil
    }

    func customThemes() -> [JSON] {
        if let cachedCustomThemes { return cachedCustomThemes }
        guard let files = try? FileManager.default.contentsOfDirectory(at: themes, includingPropertiesForKeys: nil,
                                                                       options: .skipsHiddenFiles) else {
            cachedCustomThemes = []
            return []
        }
        let loaded = files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { try? theme(at: $0) }
        cachedCustomThemes = loaded
        return loaded
    }
}
