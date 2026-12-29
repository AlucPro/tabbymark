import Foundation

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw EditorError(message) }
}

func mustFail(_ operation: () throws -> Void, _ message: String) throws {
    do { try operation() }
    catch { return }
    throw EditorError(message)
}

@main struct FilesTest {
    static func main() throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("TabbyMark-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: home) }
        let settings = Settings(home: home)
        try settings.load()
        try check(manager.fileExists(atPath: settings.file.path), "missing configuration")
        func mode(_ url: URL) throws -> Int {
            (try manager.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
        }
        try check(try mode(settings.directory) == 0o700 && mode(settings.themes) == 0o700 && mode(settings.file) == 0o600,
                  "new settings paths do not have private permissions")
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: settings.directory.path)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: settings.themes.path)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: settings.file.path)
        let securedExisting = Settings(home: home)
        try securedExisting.load()
        try check(try mode(settings.directory) == 0o700 && mode(settings.themes) == 0o700 && mode(settings.file) == 0o600,
                  "existing settings permissions were not repaired before the no-op write")
        let sample = URL(fileURLWithPath: "Themes/forest.json")
        try settings.importTheme(from: sample)
        try check(settings.customThemes().count == 1 && settings.values["theme"] as? String == "user:forest.json", "theme import")
        try mustFail({ try settings.importTheme(from: sample) }, "theme import replaced another file")
        let folder = home.appendingPathComponent("写作 2026", isDirectory: true)
        let nested = folder.appendingPathComponent("Deeper", isDirectory: true)
        try manager.createDirectory(at: nested, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("文稿 2.MD")
        let source = Data([0xef, 0xbb, 0xbf]) + Data("Hello\r\n你好\r\n".utf8)
        try source.write(to: file)
        try Data("other".utf8).write(to: folder.appendingPathComponent("文稿 10.markdown"))
        try Data("ignored".utf8).write(to: folder.appendingPathComponent("a.txt"))
        let shortcut = folder.appendingPathComponent("link.md")
        try manager.createSymbolicLink(at: shortcut, withDestinationURL: file)
        let outsideFile = home.appendingPathComponent("outside.md")
        try Data("outside".utf8).write(to: outsideFile)
        let outsideLink = folder.appendingPathComponent("outside-link.md")
        try manager.createSymbolicLink(at: outsideLink, withDestinationURL: outsideFile)
        let dirLink = folder.appendingPathComponent("dir-link")
        try manager.createSymbolicLink(at: dirLink, withDestinationURL: nested)
        let hiddenDir = folder.appendingPathComponent(".hidden", isDirectory: true)
        try manager.createDirectory(at: hiddenDir, withIntermediateDirectories: true)
        let hiddenFile = hiddenDir.appendingPathComponent("secret.md")
        try Data("secret".utf8).write(to: hiddenFile)
        let hiddenLink = folder.appendingPathComponent("hidden-link.md")
        try manager.createSymbolicLink(at: hiddenLink, withDestinationURL: hiddenFile)
        let brokenLink = folder.appendingPathComponent("broken.md")
        try manager.createSymbolicLink(at: brokenLink, withDestinationURL: folder.appendingPathComponent("missing.md"))

        // Both internal and external valid Markdown symlinks are listed; unsafe symlinks are excluded.
        let names = try LocalFiles.children(of: folder).compactMap { $0["name"] as? String }
        try check(Set(names) == Set(["Deeper", "link.md", "outside-link.md", "文稿 2.MD", "文稿 10.markdown"]) && names.first == "Deeper",
                  "unexpected directory entries with symlinks: \(names)")
        let listed = try LocalFiles.children(of: folder, in: folder)
        let linkRow = listed.first { $0["name"] as? String == "link.md" }
        try check(linkRow?["symlink"] as? Bool == true && linkRow?["external"] == nil, "in-root symlink flags mismatch")
        let extRow = listed.first { $0["name"] as? String == "outside-link.md" }
        try check(extRow?["symlink"] as? Bool == true && extRow?["external"] as? Bool == true, "external symlink flags mismatch")
        try check(try LocalFiles.relative("../文稿 2.MD", from: nested, in: folder).path == file.path, "sibling resolution")
        try mustFail({ _ = try LocalFiles.relative("../../outside", from: nested, in: folder) }, "escaped folder")
        try mustFail({ _ = try LocalFiles.relative("/absolute", from: folder, in: folder) }, "absolute path")
        try mustFail({ _ = try Document(opening: shortcut) }, "followed symlink without root boundary")
        try mustFail({ _ = try Document(opening: outsideLink) }, "followed external symlink without root boundary")
        try mustFail({ _ = try Document(opening: hiddenLink, in: folder) }, "followed hidden symlink")
        try mustFail({ _ = try Document(opening: brokenLink, in: folder) }, "opened broken symlink")

        // External Markdown symlink opens strictly in read-only mode and cannot be saved.
        var extDoc = try Document(opening: outsideLink, in: folder)
        try check(extDoc.readOnly && extDoc.externalSymlink && extDoc.text == "outside", "external symlink not read-only")
        try check(!extDoc.changed("modified"), "read-only document reported dirty")
        try mustFail({ try extDoc.save("tampered", to: outsideLink) }, "saved external symlink")
        try check(try String(contentsOf: outsideFile, encoding: .utf8) == "outside", "external symlink target modified")

        // Opening and saving an in-root Markdown symlink must preserve the symlink.
        var linkedDoc = try Document(opening: shortcut, in: folder)
        try check(try LocalFiles.identity(shortcut, in: folder) == LocalFiles.identity(file, in: folder), "symlink identity mismatch")
        try linkedDoc.save(linkedDoc.text + "via-link\n", to: shortcut)
        try check(LocalFiles.isSymbolicLink(shortcut), "saving replaced symlink with regular file")
        try check(try String(contentsOf: file, encoding: .utf8).contains("via-link"), "symlink save did not update target")
        // Restore original target bytes for the remaining checks below.
        try source.write(to: file)

        // Image insertion helper checks.
        let fakePng = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        let img1 = try LocalFiles.saveImage(data: fakePng, suggestedName: "松林 晨光:1", ext: "png", nextTo: file)
        let img2 = try LocalFiles.saveImage(data: fakePng, suggestedName: "松林 晨光:1", ext: "png", nextTo: file)
        try check(img1.path == "assets/松林-晨光-1.png" && img2.path == "assets/松林-晨光-1-2.png", "image collision naming")
        try mustFail({ _ = try LocalFiles.saveImage(data: fakePng, suggestedName: "bad", ext: "svg", nextTo: file) }, "accepted svg image")
        try mustFail({ _ = try LocalFiles.saveImage(data: Data(), suggestedName: "empty", ext: "png", nextTo: file) }, "accepted empty image")
        let imgParens = try LocalFiles.saveImage(data: fakePng, suggestedName: "diagram (v1) [draft)] 100%", ext: "png", nextTo: file)
        try check(!imgParens.path.contains("(") && !imgParens.path.contains(")") && !imgParens.path.contains("[") && !imgParens.path.contains("]") && !imgParens.path.contains("%"),
                  "image filename retained unsafe markdown characters: \(imgParens.path)")
        try check(manager.fileExists(atPath: folder.appendingPathComponent(imgParens.path).path), "sanitized image file not written")

        // Clean up temporary link artifacts before the remaining existing checks.
        for extra in [outsideLink, dirLink, hiddenLink, brokenLink] { try? manager.removeItem(at: extra) }
        try? manager.removeItem(at: folder.appendingPathComponent("assets", isDirectory: true))

        for name in ["", "  ", ".hidden.md", "../test", "a/b", "a:b", "a.txt", "a."] {
            try mustFail({ _ = try LocalFiles.destination(name, in: folder) }, "accepted invalid name " + name)
        }
        // In-root Markdown symlink is allowed as a sidebar item (operations act on the symlink itself); unsafe targets remain blocked.
        _ = try LocalFiles.sidebarItem("link.md", in: folder, directory: false)
        for path in ["../other.md", "a.txt", "Deeper", "/文稿 2.MD"] {
            try mustFail({ _ = try LocalFiles.sidebarItem(path, in: folder, directory: false) }, "unsafe target " + path)
        }
        let first = try LocalFiles.destination("Note", in: nested, suffix: "MD")
        let second = try LocalFiles.destination("note.MD", in: nested)
        try source.write(to: first)
        try LocalFiles.rename(first, to: second)
        try check(try Data(contentsOf: second) == source, "case-only rename")
        let conflict = try LocalFiles.destination("conflict", in: nested)
        try Data().write(to: conflict)
        try mustFail({ try LocalFiles.rename(second, to: conflict) }, "overwrote existing file")
        try check(try Data(contentsOf: conflict).isEmpty && Data(contentsOf: second) == source, "collision lost data")
        try manager.setAttributes([.posixPermissions: 0o444], ofItemAtPath: second.path)
        try mustFail({ _ = try LocalFiles.sidebarItem("Deeper/note.MD", in: folder, directory: false) }, "read-only target")
        // CR-P0-02 / TEST-P0-01: POSIX 0444 file in writable dir must reject save and replace.
        var roDoc = try Document(opening: second, in: folder)
        try mustFail({ try roDoc.save("tampered", to: second) }, "overwrote 0444 read-only file")
        try mustFail({ try roDoc.save("tampered", to: second, replace: true) }, "replaced 0444 read-only file")
        let roPerms = (try manager.attributesOfItem(atPath: second.path)[.posixPermissions] as? NSNumber)?.intValue
        try check(try Data(contentsOf: second) == source && roPerms == 0o444, "0444 file content or mode changed")
        // CR-P0-02: Saving a 0600 private file must preserve POSIX 0600 permissions.
        let secret = nested.appendingPathComponent("private.md")
        try Data("secret".utf8).write(to: secret)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secret.path)
        var secretDoc = try Document(opening: secret, in: folder)
        try secretDoc.save("secret updated", to: secret)
        let secretPerms = (try manager.attributesOfItem(atPath: secret.path)[.posixPermissions] as? NSNumber)?.intValue
        try check(secretPerms == 0o600, "0600 permissions were not preserved: \(String(secretPerms ?? -1, radix: 8))")
        try check(try String(contentsOf: secret, encoding: .utf8) == "secret updated", "0600 content mismatch")
        var doc = try Document(opening: file)
        try check(doc.text == "Hello\n你好\n" && !doc.changed(doc.text), "newline handling")
        try doc.save(doc.text, to: file)
        try check(try Data(contentsOf: file) == source, "no-op changed document")
        try doc.save(doc.text + "🌲\n", to: file)
        try check(try Data(contentsOf: file) == source + Data("🌲\r\n".utf8), "encoding lost")
        let outside = Data("newer version".utf8)
        try outside.write(to: file)
        try mustFail({ try doc.save("overwritten", to: file) }, "missed external edit")
        try check(try Data(contentsOf: file) == outside, "external edit overwritten")
        let another = folder.appendingPathComponent("save-as.md")
        try doc.save("new file", to: another)
        try check(try String(contentsOf: another, encoding: .utf8).hasSuffix("new file"), "save as")
        var blank = Document()
        try mustFail({ try blank.save("collision", to: file) }, "unexpected overwrite")
        let bad = folder.appendingPathComponent("bad.md")
        try Data([0xff, 0xff]).write(to: bad)
        try mustFail({ _ = try Document(opening: bad) }, "invalid UTF-8 opened")
        try settings.remember(folder: folder, file: file)
        try settings.remember(folder: nested, file: nil)
        try settings.remember(folder: folder, file: file)
        try check(settings.autoSaveMode == "onChange", "default autoSave should be onChange")
        try settings.update(["theme": "paper", "extra": 42, "autoSave": "off"])
        let restored = Settings(home: home)
        try restored.load()
        try check(restored.recent == [folder.path, nested.path] && restored.values["extra"] as? Int == 42 &&
                  restored.values["lastFile"] as? String == file.path && restored.values["theme"] as? String == "paper" &&
                  restored.autoSaveMode == "off",
                  "settings not preserved")
        let corrupted = Data("{ broken".utf8)
        try corrupted.write(to: restored.file)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: restored.file.path)
        let recovered = Settings(home: home)
        try recovered.load()
        let backup = try manager.contentsOfDirectory(at: recovered.directory, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.starts(with: "config.broken-") }
        try check(try backup.map { try Data(contentsOf: $0) } == corrupted, "missing broken backup")
        try check(try backup.map { try mode($0) } == 0o600, "broken configuration backup is not private")
        let future = Data(#"{"version":99,"theme":"future"}"#.utf8)
        try future.write(to: recovered.file)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: recovered.file.path)
        let oldApp = Settings(home: home)
        try oldApp.load()
        try oldApp.update(["theme": "night"])
        try check(try Data(contentsOf: oldApp.file) == future, "downgrade overwrote config")
        try check(try mode(oldApp.file) == 0o600, "future configuration permissions were not restricted")
        let unavailable = Settings(home: home.appendingPathComponent("unreadable"))
        try manager.createDirectory(at: unavailable.file, withIntermediateDirectories: true)
        try mustFail({ try unavailable.load() }, "unreadable settings unexpectedly loaded")
        try manager.moveItem(at: unavailable.file, to: unavailable.directory.appendingPathComponent("placeholder"))
        try future.write(to: unavailable.file)
        try unavailable.update(["theme": "paper"])
        try check(try Data(contentsOf: unavailable.file) == future, "failed read allowed subsequent overwrite")

        let linkedHome = home.appendingPathComponent("linked-home", isDirectory: true)
        let linkedConfigRoot = linkedHome.appendingPathComponent(".config", isDirectory: true)
        let outsideConfig = home.appendingPathComponent("outside-config", isDirectory: true)
        try manager.createDirectory(at: linkedConfigRoot, withIntermediateDirectories: true)
        try manager.createDirectory(at: outsideConfig, withIntermediateDirectories: true)
        let outsideSettings = Settings(home: outsideConfig)
        try outsideSettings.load()
        let preservedExternalConfig = try Data(contentsOf: outsideSettings.file)
        try manager.createSymbolicLink(at: linkedConfigRoot.appendingPathComponent("tabbymark", isDirectory: true),
                                       withDestinationURL: outsideSettings.directory)
        let linkedSettings = Settings(home: linkedHome)
        try mustFail({ try linkedSettings.load() }, "followed an application settings directory symlink")
        try check(try Data(contentsOf: outsideSettings.file) == preservedExternalConfig,
                  "settings directory symlink changed the external config")

        let hardlinkHome = home.appendingPathComponent("hardlink-home", isDirectory: true)
        try manager.createDirectory(at: hardlinkHome, withIntermediateDirectories: true)
        let hardlinked = Settings(home: hardlinkHome)
        try hardlinked.load()
        let companion = hardlinked.directory.appendingPathComponent("unrelated.json")
        try manager.linkItem(at: hardlinked.file, to: companion)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: hardlinked.file.path)
        try mustFail({ try Settings(home: hardlinkHome).load() }, "accepted a shared configuration hard link")
        try check(try mode(hardlinked.file) == 0o644 && Data(contentsOf: companion) == Data(contentsOf: hardlinked.file),
                  "shared configuration hard link was modified")
        print("Files, encoding, conflicts, paths, configuration and rollback passed.")
    }
}
