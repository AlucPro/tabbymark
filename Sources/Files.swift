import Foundation

struct EditorError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum LocalFiles {
    static let manager = FileManager.default
    static let markdown = ["md", "markdown", "mdown", "mkd"]
    static let images = ["jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png",
                         "gif": "image/gif", "webp": "image/webp", "avif": "image/avif"]
    static let maxImageBytes = 20 * 1024 * 1024

    static func permitted(_ url: URL) -> Bool {
        url.isFileURL
    }

    static func isSymbolicLink(_ url: URL) -> Bool {
        (try? manager.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private static func checkAncestors(_ url: URL, includeLeaf: Bool) throws {
        guard permitted(url), !url.pathComponents.contains("..") else { throw EditorError("不支持此路径。") }
        let parts = includeLeaf ? Array(url.pathComponents.dropFirst()) : Array(url.pathComponents.dropFirst().dropLast())
        var cursor = URL(fileURLWithPath: "/", isDirectory: true)
        for component in parts {
            cursor.appendPathComponent(component)
            if cursor.path == "/var" || cursor.path == "/tmp" { continue } // macOS aliases to /private
            if isSymbolicLink(cursor) {
                throw EditorError("无法通过符号链接“\(cursor.path)”访问，请选择实际文件或目录。")
            }
        }
    }

    enum SymlinkKind {
        case none
        case internalMarkdown(URL)
        case externalMarkdown(URL)
    }

    private static func normalizeSystemAlias(_ url: URL) -> [String] {
        var parts = url.pathComponents
        if parts.count >= 3 && parts[1] == "private" && (parts[2] == "var" || parts[2] == "tmp") {
            parts.remove(at: 1)
        }
        return parts
    }

    private static func realURL(_ url: URL) -> URL? {
        guard let raw = realpath(url.path, nil) else { return nil }
        defer { free(raw) }
        return URL(fileURLWithPath: String(cString: raw))
    }

    // Classify a leaf Markdown symlink inside `root`.
    // Rejects intermediate symlink directories, hidden paths, packages, non-Markdown, and broken/cyclic links.
    static func classifySymlink(_ url: URL, in root: URL) -> SymlinkKind {
        guard permitted(url), contains(url, in: root),
              markdown.contains(url.pathExtension.lowercased()),
              isSymbolicLink(url) else { return .none }
        guard (try? checkAncestors(url, includeLeaf: false)) != nil else { return .none }
        guard let canonicalRoot = realURL(root),
              let resolved = realURL(url) else { return .none }
        guard permitted(resolved),
              markdown.contains(resolved.pathExtension.lowercased()),
              !isSymbolicLink(resolved),
              !resolved.lastPathComponent.hasPrefix(".") else { return .none }
        guard let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isHiddenKey, .isPackageKey]),
              values.isRegularFile == true, values.isDirectory != true,
              values.isHidden != true, values.isPackage != true else { return .none }
        if contains(resolved, in: canonicalRoot) {
            let relativeParts = normalizeSystemAlias(resolved).dropFirst(normalizeSystemAlias(canonicalRoot).count)
            guard !relativeParts.isEmpty, relativeParts.allSatisfy({ !$0.hasPrefix(".") }) else { return .none }
            var cursor = canonicalRoot
            for part in relativeParts {
                cursor.appendPathComponent(part)
                guard let info = try? cursor.resourceValues(forKeys: [.isHiddenKey, .isPackageKey]),
                      info.isHidden != true, info.isPackage != true else { return .none }
            }
            return .internalMarkdown(resolved)
        }
        return .externalMarkdown(resolved)
    }

    // Resolve a leaf Markdown symlink only when its real target stays strictly inside `root`.
    static func resolveMarkdownSymlink(_ url: URL, in root: URL) -> URL? {
        if case .internalMarkdown(let resolved) = classifySymlink(url, in: root) { return resolved }
        return nil
    }

    // Reject links before traversing them, including intermediate folder links.
    // When `allowLeafSymlinkIn` is supplied for a Markdown file, safe leaf symlinks (internal or read-only external) are allowed.
    static func check(_ url: URL, directory: Bool = false, mayCreate: Bool = false,
                      allowLeafSymlinkIn root: URL? = nil, allowExternal: Bool = false) throws {
        guard permitted(url), !url.pathComponents.contains("..") else { throw EditorError("不支持此路径。") }
        if !directory && !mayCreate, let root, isSymbolicLink(url) {
            switch classifySymlink(url, in: root) {
            case .internalMarkdown: return
            case .externalMarkdown where allowExternal: return
            default:
                throw EditorError("无法通过符号链接“\(url.path)”访问，请选择有效的 Markdown 文稿。")
            }
        }
        try checkAncestors(url, includeLeaf: true)
        if mayCreate && !manager.fileExists(atPath: url.path) { return }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
        guard directory ? values.isDirectory == true : values.isRegularFile == true else {
            throw EditorError(directory ? "无法打开这个目录。" : "无法打开这个文件。")
        }
    }

    static func resolveStorage(_ url: URL, in root: URL?) -> URL {
        if let root, isSymbolicLink(url) {
            switch classifySymlink(url, in: root) {
            case .internalMarkdown(let resolved), .externalMarkdown(let resolved):
                return resolved
            case .none:
                break
            }
        }
        return url
    }

    static func identity(_ url: URL, in root: URL? = nil) throws -> String {
        let target = resolveStorage(url, in: root)
        var info = stat()
        guard stat(target.path, &info) == 0 else { throw EditorError("文稿已移走或无法访问，请刷新目录。") }
        return "\(info.st_dev):\(info.st_ino)"
    }

    static func contains(_ file: URL, in root: URL) -> Bool {
        normalizeSystemAlias(file).starts(with: normalizeSystemAlias(root))
    }

    // Resolve only relative names inside a user-opened directory. Never give WebKit file access to it.
    static func relative(_ path: String, from base: URL, in root: URL) throws -> URL {
        guard !path.hasPrefix("/"), !path.contains("\u{0}"), contains(base, in: root) else {
            throw EditorError("路径超出了打开的目录。")
        }
        var target = base
        for part in path.split(separator: "/") where part != "." {
            if part == ".." {
                guard target.pathComponents.count > root.pathComponents.count else {
                    throw EditorError("路径超出了打开的目录。")
                }
                target.deleteLastPathComponent()
            } else {
                guard !part.hasPrefix(".") else { throw EditorError("不支持此目录。") }
                target.appendPathComponent(String(part), isDirectory: false)
            }
        }
        return target
    }

    // Compare the sidebar snapshot again after any modal confirmation.
    static func revision(_ url: URL) throws -> String {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw EditorError("文稿已移走或无法访问，请刷新目录。") }
        return "\(info.st_dev):\(info.st_ino):\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)"
    }

    static func sidebarItem(_ path: String, in root: URL, directory: Bool) throws -> URL {
        let parts = path.isEmpty ? [] : path.components(separatedBy: "/")
        guard (directory || !parts.isEmpty), parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else {
            throw EditorError("请选择当前目录中的文稿或文件夹。")
        }
        let item = try relative(path, from: root, in: root)
        let isLink = !directory && isSymbolicLink(item)
        try check(item, directory: directory, allowLeafSymlinkIn: directory ? nil : root, allowExternal: !directory)
        if !directory { try Document.validate(item) }
        var cursor = item
        while cursor.pathComponents.count > root.pathComponents.count {
            let values = try cursor.resourceValues(forKeys: [.isHiddenKey, .isPackageKey])
            guard values.isHidden != true, values.isPackage != true else { throw EditorError("无法操作隐藏文件或软件包。") }
            cursor.deleteLastPathComponent()
        }
        let parent = directory ? item : item.deletingLastPathComponent()
        guard manager.isWritableFile(atPath: parent.path), (isLink || manager.isWritableFile(atPath: item.path)) else {
            throw EditorError("文稿或目录只读，请检查写入权限。")
        }
        return item
    }

    static func destination(_ input: String, in folder: URL, suffix: String = "md") throws -> URL {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.hasSuffix("."),
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil else {
            throw EditorError("请输入有效的文件名，不能以点开头或包含路径分隔符。")
        }
        var target = folder.appendingPathComponent(name, isDirectory: false)
        if target.pathExtension.isEmpty { target.appendPathExtension(suffix) }
        try Document.validate(target)
        try check(target, mayCreate: true)
        return target
    }

    static func rename(_ source: URL, to target: URL) throws {
        guard renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw EditorError("已存在同名文稿，请换一个名字。") }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }

    static func children(of folder: URL, in root: URL? = nil, revisions: Bool = false) throws -> [[String: Any]] {
        try check(folder, directory: true)
        let boundary = root ?? folder
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isRegularFileKey]
        let urls = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        let entries = urls.compactMap { url -> (name: String, folder: Bool, symlink: Bool, external: Bool)? in
            let name = url.lastPathComponent
            guard permitted(url), !name.hasPrefix("."),
                  let info = try? url.resourceValues(forKeys: keys) else { return nil }
            if info.isSymbolicLink == true {
                switch classifySymlink(url, in: boundary) {
                case .internalMarkdown: return (name, false, true, false)
                case .externalMarkdown: return (name, false, true, true)
                case .none: return nil
                }
            }
            if info.isDirectory == true { return info.isPackage == true ? nil : (name, true, false, false) }
            return info.isRegularFile == true && markdown.contains(url.pathExtension.lowercased()) ? (name, false, false, false) : nil
        }
        return entries.sorted { a, b in
            if a.folder != b.folder { return a.folder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }.map { entry in
            var row: [String: Any] = ["name": entry.name, "folder": entry.folder]
            if entry.symlink { row["symlink"] = true }
            if entry.external { row["external"] = true }
            if revisions && !entry.folder { row["revision"] = try? revision(folder.appendingPathComponent(entry.name, isDirectory: false)) }
            return row
        }
    }

    static func sanitizeImageStem(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|()[]%#").union(.controlCharacters)
        let parts = raw.components(separatedBy: forbidden).joined(separator: "-")
        let trimmed = parts.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
            .replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
        let limited = String(trimmed.prefix(64))
        return limited.isEmpty ? "image" : limited
    }

    static func saveImage(data: Data, suggestedName: String, ext: String, nextTo documentURL: URL) throws -> (path: String, alt: String) {
        let lowerExt = ext.lowercased()
        guard images[lowerExt] != nil else {
            throw EditorError("仅支持 PNG、JPG、GIF、WebP 或 AVIF 图片。")
        }
        guard !data.isEmpty else { throw EditorError("图片内容为空。") }
        guard data.count <= maxImageBytes else {
            throw EditorError("图片超过 20 MB，暂不支持直接插入。")
        }
        let docDir = documentURL.deletingLastPathComponent()
        let assets = docDir.appendingPathComponent("assets", isDirectory: true)
        try check(assets, directory: true, mayCreate: true)
        if !manager.fileExists(atPath: assets.path) {
            try manager.createDirectory(at: assets, withIntermediateDirectories: true)
        }
        guard manager.isWritableFile(atPath: assets.path) else {
            throw EditorError("assets 目录不可写，请检查目录权限。")
        }
        let stem = sanitizeImageStem(suggestedName)
        var counter = 1
        while counter < 1000 {
            let suffix = counter == 1 ? "" : "-\(counter)"
            let filename = "\(stem)\(suffix).\(lowerExt)"
            let target = assets.appendingPathComponent(filename, isDirectory: false)
            if !manager.fileExists(atPath: target.path) {
                try data.write(to: target, options: .withoutOverwriting)
                let alt = stem == "image" || stem.hasPrefix("image-") ? "图片" : stem
                return ("assets/\(filename)", alt)
            }
            counter += 1
        }
        throw EditorError("assets 目录中同名图片过多，请先整理文件名。")
    }
}

struct Document {
    var url: URL?
    private var storageURL: URL?
    private var rootBoundary: URL?
    private(set) var readOnly = false
    private(set) var externalSymlink = false
    private(set) var resolvedPath: String?
    private(set) var text = ""
    private var original = Data()
    private var newLine = "\n"
    private var bom = false

    init() {}

    init(opening url: URL, in root: URL? = nil) throws {
        try Self.validate(url)
        try LocalFiles.check(url, allowLeafSymlinkIn: root, allowExternal: true)
        let isExternal: Bool
        if let root, case .externalMarkdown = LocalFiles.classifySymlink(url, in: root) {
            isExternal = true
        } else {
            isExternal = false
        }
        let target = LocalFiles.resolveStorage(url, in: root)
        let data = try Data(contentsOf: target)
        let hasBOM = data.starts(with: [0xEF, 0xBB, 0xBF])
        guard let content = String(data: data.dropFirst(hasBOM ? 3 : 0), encoding: .utf8),
              !content.contains("\u{0}") else { throw EditorError("仅支持 UTF-8 编码的 Markdown 文稿。") }
        self.url = url
        storageURL = target
        rootBoundary = root
        readOnly = isExternal
        externalSymlink = isExternal
        resolvedPath = isExternal ? target.path : nil
        original = data
        bom = hasBOM
        if content.contains("\r\n") { newLine = "\r\n" }
        else if content.contains("\r") { newLine = "\r" }
        text = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    mutating func didRename(to target: URL, in root: URL?) {
        url = target
        rootBoundary = root
        storageURL = LocalFiles.resolveStorage(target, in: root)
        if let root, case .externalMarkdown = LocalFiles.classifySymlink(target, in: root) {
            readOnly = true
            externalSymlink = true
            resolvedPath = storageURL?.path
        } else {
            readOnly = false
            externalSymlink = false
            resolvedPath = nil
        }
    }

    static func validate(_ url: URL) throws {
        guard LocalFiles.markdown.contains(url.pathExtension.lowercased()) else {
            throw EditorError("请选择 Markdown 文稿（.md、.markdown、.mdown 或 .mkd）。")
        }
    }

    func changed(_ draft: String) -> Bool { !readOnly && !text.utf8.elementsEqual(draft.utf8) }

    func diskChanged() -> Bool {
        guard let url else { return false }
        do {
            try LocalFiles.check(url, allowLeafSymlinkIn: rootBoundary, allowExternal: externalSymlink)
            let resolved = LocalFiles.resolveStorage(url, in: rootBoundary)
            if let storageURL, resolved.path != storageURL.path { return true }
            return try Data(contentsOf: resolved) != original
        } catch { return true }
    }

    private static func writeAtomically(_ data: Data, to url: URL, preservingPermissions permissions: Int?) throws {
        guard let permissions else {
            try data.write(to: url, options: .atomic)
            return
        }
        let parent = url.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(".tabbymark-save-\(UUID().uuidString)", isDirectory: false)
        let mode = mode_t(permissions & 0o777)
        let fd = Darwin.open(temp.path, O_WRONLY | O_CREAT | O_EXCL, mode)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var closed = false
        var renamed = false
        defer {
            if !closed { _ = Darwin.close(fd) }
            if !renamed { try? LocalFiles.manager.removeItem(at: temp) }
        }
        _ = fchmod(fd, mode)
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < raw.count {
                let n = Darwin.write(fd, base.advanced(by: written), raw.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                written += n
            }
        }
        closed = true
        guard Darwin.close(fd) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard Darwin.rename(temp.path, url.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        renamed = true
    }

    mutating func save(_ draft: String, to target: URL, replace: Bool = false) throws {
        guard !readOnly else {
            throw EditorError("外部软链接文稿为只读预览模式，无法保存或修改。")
        }
        let sameFile = url?.path == target.path
        let writeTarget: URL
        if sameFile, let existingStorage = storageURL, LocalFiles.isSymbolicLink(target) {
            try LocalFiles.check(target, allowLeafSymlinkIn: rootBoundary)
            let resolved = LocalFiles.resolveStorage(target, in: rootBoundary)
            if resolved.path != existingStorage.path {
                throw EditorError("磁盘上的软链接目标已更改。请另存为，或重新打开文稿。")
            }
            writeTarget = resolved
        } else {
            try LocalFiles.check(target, mayCreate: true)
            writeTarget = target
        }
        if sameFile && !changed(draft) && !replace { return }
        if sameFile && !replace && diskChanged() {
            throw EditorError("磁盘上的文稿已被更改或移走。请另存为，或重新打开磁盘版本。")
        }
        let overwriting = (sameFile || replace) && LocalFiles.manager.fileExists(atPath: writeTarget.path)
        var preservedPermissions: Int?
        if overwriting {
            let immutable = (try? writeTarget.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable) == true
            if immutable || !LocalFiles.manager.isWritableFile(atPath: writeTarget.path) {
                throw EditorError("文稿为只读文件，无法保存修改，请使用“另存为…”。")
            }
            if let perms = (try? LocalFiles.manager.attributesOfItem(atPath: writeTarget.path)[.posixPermissions]) as? NSNumber {
                preservedPermissions = perms.intValue
            }
        }
        var data = Data(bom ? [0xEF, 0xBB, 0xBF] : [])
        data.append(contentsOf: draft.replacingOccurrences(of: "\n", with: newLine).utf8)
        if overwriting {
            try Self.writeAtomically(data, to: writeTarget, preservingPermissions: preservedPermissions)
        } else {
            try data.write(to: writeTarget, options: .withoutOverwriting)
        }
        url = target
        storageURL = writeTarget
        original = data
        text = draft
    }
}
