import Foundation

/// Finds the skills installed for each agent.
protocol SkillScanning: Sendable {
    func scan() -> [AgentSkill]
    /// The full text of a skill's `SKILL.md` (capped), or nil when unreadable.
    func document(for skill: AgentSkill) -> String?
}

/// Creates and removes the symbolic links that install a skill for an agent.
protocol SkillLinking: Sendable {
    func link(_ skill: AgentSkill, to agent: SkillAgent) throws
    func unlink(_ install: AgentSkill.Install) throws
}

enum SkillLinkError: LocalizedError, Equatable {
    case alreadyExists
    /// The entry is a real folder, which is never deleted from here.
    case notALink
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .alreadyExists: AppLocalization.string("skills.error.exists")
        case .notALink: AppLocalization.string("skills.error.notALink")
        case .failed(let message): message
        }
    }
}

/// Reads agent skill folders (`~/.claude/skills`, `~/.codex/skills`,
/// `~/.agents/skills`, `~/.gemini/config/skills`). It never writes.
struct SkillScanner: SkillScanning {
    var home: URL = FileManager.default.homeDirectoryForCurrentUser

    private static let maxDocumentBytes = 200_000
    private static let maxCountedFiles = 500

    func scan() -> [AgentSkill] {
        struct Entry {
            var directory: URL
            var installs: [AgentSkill.Install] = []
        }
        var entries: [String: Entry] = [:]
        let fileManager = FileManager.default

        for agent in SkillAgent.allCases {
            for root in agent.roots(home: home) {
                let children = (try? fileManager.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
                for child in children {
                    let resolved = child.resolvingSymlinksInPath().standardizedFileURL
                    var isDirectory: ObjCBool = false
                    guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory), isDirectory.boolValue,
                          fileManager.fileExists(atPath: resolved.appending(path: "SKILL.md").path) else { continue }

                    var entry = entries[resolved.path] ?? Entry(directory: resolved)
                    // Codex reads two folders: the first match for an agent wins.
                    if !entry.installs.contains(where: { $0.agent == agent }) {
                        entry.installs.append(.init(agent: agent, entryURL: child, isSymlink: Self.isSymlink(child)))
                    }
                    entries[resolved.path] = entry
                }
            }
        }

        return entries
            .map { path, entry in makeSkill(id: path, directory: entry.directory, installs: entry.installs) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func document(for skill: AgentSkill) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: skill.skillFileURL) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maxDocumentBytes) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Helpers

    private func makeSkill(id: String, directory: URL, installs: [AgentSkill.Install]) -> AgentSkill {
        let fileURL = directory.appending(path: "SKILL.md")
        let document = Self.head(of: fileURL) ?? ""
        let fields = SkillFrontmatter.parse(document)
        let modified = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

        return AgentSkill(
            id: id,
            name: fields.name ?? directory.lastPathComponent,
            summary: fields.description ?? "",
            directory: directory,
            installs: installs.sorted { $0.agent.rawValue < $1.agent.rawValue },
            fileCount: countFiles(in: directory),
            modified: modified
        )
    }

    private static func head(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 64_000) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
    }

    private func countFiles(in directory: URL) -> Int {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var count = 0
        for case let url as URL in enumerator {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                count += 1
                if count >= Self.maxCountedFiles { break }
            }
        }
        return count
    }
}

struct SkillLinkService: SkillLinking {
    var home: URL = FileManager.default.homeDirectoryForCurrentUser

    func link(_ skill: AgentSkill, to agent: SkillAgent) throws {
        let fileManager = FileManager.default
        guard let root = agent.roots(home: home).first else { return }
        let destination = root.appending(path: skill.directory.lastPathComponent)

        // `fileExists` follows links, so also ask about a dangling link.
        if fileManager.fileExists(atPath: destination.path)
            || (try? fileManager.destinationOfSymbolicLink(atPath: destination.path)) != nil {
            throw SkillLinkError.alreadyExists
        }
        do {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            try fileManager.createSymbolicLink(at: destination, withDestinationURL: skill.directory)
        } catch {
            throw SkillLinkError.failed(error.localizedDescription)
        }
    }

    func unlink(_ install: AgentSkill.Install) throws {
        // Only links are removed. A real folder is the skill itself.
        guard install.isSymlink,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: install.entryURL.path)) != nil else {
            throw SkillLinkError.notALink
        }
        do {
            try FileManager.default.removeItem(at: install.entryURL)
        } catch {
            throw SkillLinkError.failed(error.localizedDescription)
        }
    }
}
