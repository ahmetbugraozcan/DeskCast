import Foundation
import SwiftUI

/// The coding agents whose skill folders DeskCast reads.
enum SkillAgent: String, CaseIterable, Identifiable {
    case claude
    case codex
    case antigravity

    var id: String { rawValue }

    /// Product names aren't localized.
    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    var tint: Color {
        switch self {
        case .claude: IslandPalette.claude
        case .codex: IslandPalette.codex
        case .antigravity: Color(red: 0.62, green: 0.45, blue: 0.95)
        }
    }

    /// Folders the agent loads skills from. The first one is where DeskCast
    /// creates new links. Codex also reads the shared `~/.agents/skills` store.
    func roots(home: URL) -> [URL] {
        switch self {
        case .claude:
            [home.appending(path: ".claude/skills", directoryHint: .isDirectory)]
        case .codex:
            [
                home.appending(path: ".codex/skills", directoryHint: .isDirectory),
                home.appending(path: ".agents/skills", directoryHint: .isDirectory)
            ]
        case .antigravity:
            [home.appending(path: ".gemini/config/skills", directoryHint: .isDirectory)]
        }
    }
}

/// One skill (a folder with a `SKILL.md`) and every agent folder it appears in.
/// Symbolic links are resolved, so a skill linked into three agents is one row.
struct AgentSkill: Identifiable, Equatable {
    struct Install: Equatable {
        let agent: SkillAgent
        /// The entry inside the agent's folder (a link or the real folder).
        let entryURL: URL
        let isSymlink: Bool
    }

    /// The resolved folder path.
    let id: String
    let name: String
    let summary: String
    let directory: URL
    let installs: [Install]
    let fileCount: Int
    let modified: Date?

    var skillFileURL: URL { directory.appending(path: "SKILL.md") }

    func install(for agent: SkillAgent) -> Install? {
        installs.first { $0.agent == agent }
    }

    func isInstalled(in agent: SkillAgent) -> Bool {
        install(for: agent) != nil
    }

    /// Case- and accent-insensitive match on the name and description, with
    /// Turkish ı folded to i (the same folding the clipboard search uses).
    func matches(_ query: String) -> Bool {
        let key = ClipboardHistoryViewModel.searchKey(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty else { return true }
        return ClipboardHistoryViewModel.searchKey(name).contains(key)
            || ClipboardHistoryViewModel.searchKey(summary).contains(key)
    }
}

/// Reads the YAML front matter of a `SKILL.md`. Only `name` and `description`
/// matter here, so this is a small parser, not a YAML one.
enum SkillFrontmatter {
    struct Fields: Equatable {
        var name: String?
        var description: String?
    }

    static func parse(_ text: String) -> Fields {
        guard let lines = frontmatterLines(in: text) else { return Fields() }
        var fields = Fields()
        var index = 0
        while index < lines.count {
            let line = lines[index]
            index += 1
            guard let key = topLevelKey(of: line) else { continue }

            // Indented lines after a key belong to its value.
            var continuation: [String] = []
            while index < lines.count, isContinuation(lines[index]) {
                continuation.append(lines[index].trimmingCharacters(in: .whitespaces))
                index += 1
            }
            guard key.name == "name" || key.name == "description" else { continue }
            let value = resolvedValue(inline: key.value, continuation: continuation)
            if key.name == "name" {
                fields.name = value
            } else {
                fields.description = value
            }
        }
        return fields
    }

    /// The text after the front matter.
    static func body(of text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard let closing = closingFenceRange(in: normalized) else {
            return normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(normalized[closing.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Helpers

    private static func frontmatterLines(in text: String) -> [String]? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n"), let closing = closingFenceRange(in: normalized) else { return nil }
        let start = normalized.index(normalized.startIndex, offsetBy: 4)
        guard start <= closing.lowerBound else { return [] }
        return normalized[start..<closing.lowerBound].components(separatedBy: "\n")
    }

    /// The `---` line that ends the front matter (including its newline).
    private static func closingFenceRange(in text: String) -> Range<String.Index>? {
        guard text.hasPrefix("---\n") else { return nil }
        let searchStart = text.index(text.startIndex, offsetBy: 4)
        if let range = text.range(of: "\n---\n", range: searchStart..<text.endIndex) {
            // Keep the newline that ends the last field inside the front matter.
            return text.index(after: range.lowerBound)..<range.upperBound
        }
        if text.hasSuffix("\n---") {
            let lower = text.index(text.endIndex, offsetBy: -3)
            return lower..<text.endIndex
        }
        return nil
    }

    private static func topLevelKey(of line: String) -> (name: String, value: String)? {
        guard let first = line.first, !first.isWhitespace, first != "#",
              let colon = line.firstIndex(of: ":") else { return nil }
        let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : (name, value)
    }

    private static func isContinuation(_ line: String) -> Bool {
        guard let first = line.first else { return true }
        return first.isWhitespace
    }

    private static func resolvedValue(inline: String, continuation: [String]) -> String? {
        let block = inline.hasPrefix(">") || inline.hasPrefix("|")
        let result: String
        if block {
            let separator = inline.hasPrefix(">") ? " " : "\n"
            result = continuation.filter { !$0.isEmpty }.joined(separator: separator)
        } else if inline.isEmpty {
            result = continuation.filter { !$0.isEmpty }.joined(separator: " ")
        } else {
            result = unquoted(inline)
        }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func unquoted(_ value: String) -> String {
        guard value.count >= 2, let quote = value.first, quote == "\"" || quote == "'", value.last == quote else {
            return value
        }
        let inner = String(value.dropFirst().dropLast())
        if quote == "'" {
            return inner.replacingOccurrences(of: "''", with: "'")
        }
        return inner
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
