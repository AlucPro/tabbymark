import Foundation
import Darwin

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
        // A failed read must never turn the next UI preference change into an overwrite.
        writable = false
        try prepareDirectories()
        try secureBrokenBackups()
        if try secureConfigFileIfPresent() {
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
                try createPrivateFile(at: backup, data: data)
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
        try prepareDirectories()
        _ = try secureConfigFileIfPresent()
        var data = try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(10)
        if (try? Data(contentsOf: file)) == data { return }
        let temporary = directory.appendingPathComponent("config.tmp-\(UUID().uuidString)")
        try createPrivateFile(at: temporary, data: data)
        guard rename(temporary.path, file.path) == 0 else {
            let code = errno
            try? FileManager.default.removeItem(at: temporary)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    private func fileInfo(_ url: URL) throws -> (mode: mode_t, owner: uid_t, links: nlink_t)? {
        var info = stat()
        let result = url.path.withCString { lstat($0, &info) }
        guard result == 0 else {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return (info.st_mode, info.st_uid, info.st_nlink)
    }

    private func requireDirectory(_ url: URL, makePrivate: Bool) throws {
        guard let info = try fileInfo(url), info.mode & mode_t(S_IFMT) == mode_t(S_IFDIR), info.owner == geteuid() else {
            throw EditorError("配置目录不是当前用户拥有的普通目录：\(url.path)")
        }
        if makePrivate && chmod(url.path, mode_t(0o700)) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func prepareDirectories() throws {
        let manager = FileManager.default
        if try fileInfo(directory.deletingLastPathComponent().deletingLastPathComponent()) == nil {
            try manager.createDirectory(at: directory.deletingLastPathComponent().deletingLastPathComponent(),
                                        withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        try requireDirectory(directory.deletingLastPathComponent().deletingLastPathComponent(), makePrivate: false)
        let configRoot = directory.deletingLastPathComponent()
        if try fileInfo(configRoot) == nil {
            try manager.createDirectory(at: configRoot, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
        try requireDirectory(configRoot, makePrivate: false)
        if try fileInfo(directory) == nil {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
        try requireDirectory(directory, makePrivate: true)
        if try fileInfo(themes) == nil {
            try manager.createDirectory(at: themes, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
        try requireDirectory(themes, makePrivate: true)
    }

    private func secureConfigFileIfPresent() throws -> Bool {
        guard let info = try fileInfo(file) else { return false }
        guard info.mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.owner == geteuid(), info.links == 1 else {
            throw EditorError("配置文件必须是当前用户独占的普通文件；为保护原文件，本次不会读取或覆盖它。")
        }
        guard chmod(file.path, mode_t(0o600)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return true
    }

    private func secureBrokenBackups() throws {
        let names = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for url in names where url.lastPathComponent.hasPrefix("config.broken-") && url.pathExtension == "json" {
            guard let info = try fileInfo(url), info.mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                  info.owner == geteuid(), info.links == 1 else { continue }
            guard chmod(url.path, mode_t(0o600)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }

    private func createPrivateFile(at url: URL, data: Data) throws {
        let descriptor = url.path.withCString { open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600)) }
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var failure: Error?
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var written = 0
            while written < buffer.count {
                let count = Darwin.write(descriptor, base.advanced(by: written), buffer.count - written)
                if count < 0 {
                    if errno == EINTR { continue }
                    failure = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    return
                }
                if count == 0 {
                    failure = POSIXError(.EIO)
                    return
                }
                written += count
            }
        }
        if let failure {
            _ = close(descriptor)
            _ = unlink(url.path)
            throw failure
        }
        guard close(descriptor) == 0 else {
            let code = errno
            _ = unlink(url.path)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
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
