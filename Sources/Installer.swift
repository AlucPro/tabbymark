import AppKit

enum Installer {
    static func install(source: URL, home: URL) throws -> URL {
        let manager = FileManager.default
        let settings = Settings(home: home)
        let apps = home.appendingPathComponent("Applications", isDirectory: true)
        let target = apps.appendingPathComponent("TabbyMark.app", isDirectory: true)
        let id = "io.github.alucpro.tabbymark"
        guard Bundle(url: source)?.bundleIdentifier == id else { throw EditorError("安装包无效。") }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter({ $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.bundleURL?.path == target.path }).isEmpty {
            throw EditorError("请先保存文稿并退出已安装的 TabbyMark，再更新。")
        }
        try manager.createDirectory(at: apps, withIntermediateDirectories: true)
        if (try? manager.destinationOfSymbolicLink(atPath: target.path)) != nil {
            throw EditorError("目标位置是链接，已取消安装。")
        }
        let updating = manager.fileExists(atPath: target.path)
        if updating && Bundle(url: target)?.bundleIdentifier != id {
            throw EditorError("安装位置已有其他文件，已保留原文件。")
        }
        let temp = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: apps, create: true)
        defer { try? manager.removeItem(at: temp) }
        let staged = temp.appendingPathComponent("TabbyMark.app", isDirectory: true)
        try manager.copyItem(at: source, to: staged)
        try settings.load()
        if let notice = settings.notice { print(notice) }
        if updating { _ = try manager.replaceItemAt(target, withItemAt: staged, options: .usingNewMetadataOnly) }
        else { try manager.moveItem(at: staged, to: target) }
        print("配置文件 \(settings.file.path)")
        return target
    }
}
