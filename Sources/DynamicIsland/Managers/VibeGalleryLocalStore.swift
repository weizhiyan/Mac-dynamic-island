import Foundation

struct VibeGalleryMediaItem: Codable, Equatable {
    let id: String
    let kind: String
    let file: String
    let name: String
}

struct VibeGalleryProject: Codable, Equatable {
    let id: String
    let name: String
    let summary: String
    let description: String
    let domain: String
    let language: String
    let tools: [String]
    let tags: [String]
    let color: String
    let sourcePath: String?
    let launchUrl: String?
    let launchFile: String?
    var pinned: Bool
    var archived: Bool
    let updatedAt: String
    let media: [VibeGalleryMediaItem]
}

struct VibeGalleryCatalog: Codable {
    let version: Int
    var projects: [VibeGalleryProject]
}

struct VibeGalleryLoadResult: Codable {
    let folderPath: String
    let folderExists: Bool
    let hasCatalogFile: Bool
    let projectCount: Int
    let projects: [VibeGalleryProject]
}

enum VibeGalleryPromptTemplate {
    static func prompt(forFolderPath folderPath: String) -> String {
        let trimmed = folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? "~/VibeCoding" : trimmed
        return """
        请帮我整理「Mac 灵动岛 · Vibe Coding 展柜」的本地作品目录，并在指定路径生成标准的 `vibe-catalog.json` 文件。

        【目标目录】
        \(target)

        【你的任务】
        1. 扫描 `\(target)` 下的一级子文件夹（忽略隐藏目录、`node_modules`、`.git`）。
        2. 阅读每个项目里的 README、代码入口或配置文件，提炼出清晰的中文项目名称、1 句话简介、详细介绍、使用的编程语言与 AI/开发工具。
        3. 自动查找项目里的截图/效果图（`.png` / `.jpg` / `.webp`），把相对路径写入 `media` 数组。
        4. 如果项目有在线访问地址或本地 HTML/应用入口，填入 `launchUrl` 或 `launchFile`；把项目目录的绝对路径或相对路径填入 `sourcePath`。
        5. 将结果写入 `\(target)/vibe-catalog.json`（UTF-8 编码，标准 JSON）。

        【vibe-catalog.json 字段规范】
        ```json
        {
          "version": 1,
          "projects": [
            {
              "id": "唯一英文短标识",
              "name": "项目名称",
              "summary": "一句话亮点简介（建议 25 字以内）",
              "description": "更详细的背景、功能亮点与使用方式说明",
              "domain": "personal",
              "language": "Swift / TypeScript / Python 等",
              "tools": ["Cursor", "Claude", "Gemini"],
              "tags": ["工具", "AI"],
              "color": "blue",
              "sourcePath": "项目目录路径（相对目标目录或绝对路径）",
              "launchUrl": "可选：在线预览或 GitHub 链接",
              "launchFile": "可选：本地启动文件（如 index.html 或 .app）",
              "pinned": false,
              "archived": false,
              "updatedAt": "2026-01-01T12:00:00Z",
              "media": [
                {
                  "id": "cover-1",
                  "kind": "image",
                  "file": "子目录/preview.png",
                  "name": "主界面预览"
                }
              ]
            }
          ]
        }
        ```

        【字段取值约束】
        - `domain` 仅限 `"personal"`（个人作品）或 `"company"`（公司/团队项目）。
        - `color` 仅限 `"neutral"`、`"blue"`、`"purple"`、`"green"`、`"amber"`、`"pink"`。
        - `media[].file` 优先使用相对 `\(target)` 的路径，便于展柜直接预览。
        - 保留我已有 `vibe-catalog.json` 中手动修改过的 `pinned` 收藏状态和自定义文案，只增量更新新增或变动的项目。
        """
    }
}

final class VibeGalleryLocalStore {
    static let shared = VibeGalleryLocalStore()

    private let pinnedOverridesKey = "vibeGalleryLocalPinnedOverrides"
    private let fm = FileManager.default
    private let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif"]
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private init() {}

    func summaryStatus(for folderURL: URL) -> (exists: Bool, hasCatalog: Bool, count: Int) {
        let result = loadCatalog(folderURL: folderURL)
        return (result.folderExists, result.hasCatalogFile, result.projectCount)
    }

    func loadCatalog(folderURL: URL) -> VibeGalleryLoadResult {
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: folderURL.path, isDirectory: &isDir) && isDir.boolValue
        guard exists else {
            return VibeGalleryLoadResult(
                folderPath: folderURL.path,
                folderExists: false,
                hasCatalogFile: false,
                projectCount: 0,
                projects: []
            )
        }

        let catalogURL = folderURL.appendingPathComponent("vibe-catalog.json")
        if fm.fileExists(atPath: catalogURL.path),
           let data = try? Data(contentsOf: catalogURL),
           let decoded = decodeCatalog(data) {
            let visible = decoded.projects.filter { !$0.archived }
            return VibeGalleryLoadResult(
                folderPath: folderURL.path,
                folderExists: true,
                hasCatalogFile: true,
                projectCount: visible.count,
                projects: visible
            )
        }

        let scanned = scanSubfolders(in: folderURL)
        return VibeGalleryLoadResult(
            folderPath: folderURL.path,
            folderExists: true,
            hasCatalogFile: false,
            projectCount: scanned.count,
            projects: scanned
        )
    }

    /// 切换项目收藏状态：有 catalog 文件则写回 JSON，否则保存在本地 UserDefaults 覆盖表。
    func togglePinned(projectID: String, in folderURL: URL) -> Bool {
        let catalogURL = folderURL.appendingPathComponent("vibe-catalog.json")
        if fm.fileExists(atPath: catalogURL.path),
           let data = try? Data(contentsOf: catalogURL),
           var catalog = decodeCatalog(data),
           let idx = catalog.projects.firstIndex(where: { $0.id == projectID }) {
            catalog.projects[idx].pinned.toggle()
            let newState = catalog.projects[idx].pinned
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let encoded = try? encoder.encode(catalog) {
                try? encoded.write(to: catalogURL, options: .atomic)
            }
            return newState
        }

        var overrides = pinnedOverrides()
        let next = !(overrides[projectID] ?? false)
        overrides[projectID] = next
        UserDefaults.standard.set(overrides, forKey: pinnedOverridesKey)
        return next
    }

    /// 安全解析相对目录或绝对路径到文件 URL；对媒体资源严格限制在 folderURL 内部。
    func resolveMediaURL(relativePath: String, in folderURL: URL) -> URL? {
        let cleaned = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let rootStandardized = folderURL.standardizedFileURL.resolvingSymlinksInPath()
        let candidate: URL
        if cleaned.hasPrefix("/") {
            candidate = URL(fileURLWithPath: cleaned)
        } else {
            candidate = rootStandardized.appendingPathComponent(cleaned)
        }
        let resolved = candidate.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.path.hasPrefix(rootStandardized.path + "/") || resolved.path == rootStandardized.path else {
            return nil
        }
        guard fm.fileExists(atPath: resolved.path) else { return nil }
        return resolved
    }

    func resolveActionURL(path: String, in folderURL: URL) -> URL? {
        let cleaned = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let expanded = NSString(string: cleaned).expandingTildeInPath
        let candidate = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : folderURL.appendingPathComponent(expanded)
        let resolved = candidate.standardizedFileURL
        guard fm.fileExists(atPath: resolved.path) else { return nil }
        return resolved
    }

    // MARK: - Private

    private func pinnedOverrides() -> [String: Bool] {
        UserDefaults.standard.dictionary(forKey: pinnedOverridesKey) as? [String: Bool] ?? [:]
    }

    private func decodeCatalog(_ data: Data) -> VibeGalleryCatalog? {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawProjects = raw["projects"] as? [[String: Any]] else {
            return nil
        }
        let version = raw["version"] as? Int ?? 1
        let projects: [VibeGalleryProject] = rawProjects.enumerated().compactMap { idx, item in
            let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return nil }
            let id = (item["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "proj-\(idx + 1)"
            let summary = (item["summary"] as? String) ?? ""
            let description = (item["description"] as? String) ?? summary
            let domainRaw = (item["domain"] as? String)?.lowercased() ?? "personal"
            let domain = (domainRaw == "company") ? "company" : "personal"
            let language = (item["language"] as? String) ?? ""
            let tools = item["tools"] as? [String] ?? []
            let tags = item["tags"] as? [String] ?? []
            let colorRaw = (item["color"] as? String)?.lowercased() ?? "neutral"
            let validColors: Set<String> = ["neutral", "blue", "purple", "green", "amber", "pink"]
            let color = validColors.contains(colorRaw) ? colorRaw : "neutral"
            let sourcePath = (item["sourcePath"] as? String)?.nonEmpty
            let launchUrl = (item["launchUrl"] as? String)?.nonEmpty
            let launchFile = (item["launchFile"] as? String)?.nonEmpty
            let pinned = item["pinned"] as? Bool ?? false
            let archived = item["archived"] as? Bool ?? false
            let updatedAt = (item["updatedAt"] as? String)?.nonEmpty ?? ""
            let rawMedia = item["media"] as? [[String: Any]] ?? []
            let media: [VibeGalleryMediaItem] = rawMedia.enumerated().compactMap { mIdx, m in
                guard let file = (m["file"] as? String)?.nonEmpty else { return nil }
                return VibeGalleryMediaItem(
                    id: (m["id"] as? String)?.nonEmpty ?? "\(id)-m\(mIdx)",
                    kind: (m["kind"] as? String)?.nonEmpty ?? "image",
                    file: file,
                    name: (m["name"] as? String)?.nonEmpty ?? URL(fileURLWithPath: file).lastPathComponent
                )
            }
            return VibeGalleryProject(
                id: id,
                name: name,
                summary: summary,
                description: description,
                domain: domain,
                language: language,
                tools: tools,
                tags: tags,
                color: color,
                sourcePath: sourcePath,
                launchUrl: launchUrl,
                launchFile: launchFile,
                pinned: pinned,
                archived: archived,
                updatedAt: updatedAt,
                media: media
            )
        }
        return VibeGalleryCatalog(version: version, projects: projects)
    }

    private func scanSubfolders(in folderURL: URL) -> [VibeGalleryProject] {
        guard let entries = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let overrides = pinnedOverrides()
        let palette = ["blue", "purple", "green", "amber", "pink", "neutral"]
        var projects: [VibeGalleryProject] = []

        for url in entries {
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]),
                  values.isDirectory == true else { continue }
            let name = url.lastPathComponent
            if name == "node_modules" || name == ".git" || name.hasPrefix(".") { continue }

            let mtime = values.contentModificationDate ?? Date.distantPast
            let (summary, description) = readReadmeSummary(in: url)
            let language = detectLanguage(in: url)
            let launchFile = detectLaunchFile(in: url, rootURL: folderURL)
            let media = findFirstImage(in: url, rootURL: folderURL)
            let color = palette[abs(name.hashValue) % palette.count]
            let id = "local-\(name)"

            projects.append(VibeGalleryProject(
                id: id,
                name: name,
                summary: summary.isEmpty ? "本地目录自动识别项目" : summary,
                description: description.isEmpty ? "当前处于自动扫描模式。可在设置中复制 AI 提示词，自动生成更详细的项目说明、标签与分类。" : description,
                domain: "personal",
                language: language,
                tools: [],
                tags: language.isEmpty ? [] : [language],
                color: color,
                sourcePath: name,
                launchUrl: nil,
                launchFile: launchFile,
                pinned: overrides[id] ?? false,
                archived: false,
                updatedAt: isoFormatter.string(from: mtime),
                media: media
            ))
        }

        return projects.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private func readReadmeSummary(in projectURL: URL) -> (summary: String, description: String) {
        let candidates = ["README.md", "readme.md", "README.txt", "README"]
        for filename in candidates {
            let fileURL = projectURL.appendingPathComponent(filename)
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            let lines = text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { line in
                    !line.isEmpty
                    && !line.hasPrefix("![")
                    && !line.hasPrefix("<img")
                    && !line.hasPrefix("[![")
                    && !line.hasPrefix("---")
                }
                .map { line -> String in
                    var s = line
                    while s.hasPrefix("#") || s.hasPrefix(">") || s.hasPrefix("-") || s.hasPrefix("*") {
                        s.removeFirst()
                        s = s.trimmingCharacters(in: .whitespaces)
                    }
                    return s
                }
                .filter { !$0.isEmpty }

            guard !lines.isEmpty else { continue }
            let summary = String(lines.prefix(2).joined(separator: " · ").prefix(90))
            let desc = String(lines.prefix(6).joined(separator: "\n").prefix(420))
            return (summary, desc)
        }
        return ("", "")
    }

    private func detectLanguage(in projectURL: URL) -> String {
        let checks: [(String, String)] = [
            ("Package.swift", "Swift"),
            ("tsconfig.json", "TypeScript"),
            ("package.json", "JavaScript"),
            ("pyproject.toml", "Python"),
            ("requirements.txt", "Python"),
            ("Cargo.toml", "Rust"),
            ("go.mod", "Go"),
            ("index.html", "HTML")
        ]
        for (file, lang) in checks {
            if fm.fileExists(atPath: projectURL.appendingPathComponent(file).path) {
                return lang
            }
        }
        return ""
    }

    private func detectLaunchFile(in projectURL: URL, rootURL: URL) -> String? {
        let indexHTML = projectURL.appendingPathComponent("index.html")
        if fm.fileExists(atPath: indexHTML.path) {
            return "\(projectURL.lastPathComponent)/index.html"
        }
        return nil
    }

    private func findFirstImage(in projectURL: URL, rootURL: URL) -> [VibeGalleryMediaItem] {
        let searchDirs = [
            projectURL,
            projectURL.appendingPathComponent("screenshots"),
            projectURL.appendingPathComponent("images"),
            projectURL.appendingPathComponent("assets"),
            projectURL.appendingPathComponent("docs")
        ]
        for dir in searchDirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            if let img = items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
                .first(where: { imageExtensions.contains($0.pathExtension.lowercased()) }) {
                let rel = img.path.replacingOccurrences(of: rootURL.path + "/", with: "")
                return [VibeGalleryMediaItem(id: "auto-cover", kind: "image", file: rel, name: img.lastPathComponent)]
            }
        }
        return []
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
