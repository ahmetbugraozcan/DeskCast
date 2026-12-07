import Foundation
import Testing
@testable import screenshotapp

struct AgentSkillTests {
    // MARK: Front matter

    @Test func readsQuotedAndPlainFields() {
        let text = """
        ---
        name: "socratic-tutor"
        description: "Teaches with 'questions'. Say \\"teach me\\"."
        ---
        # Body
        """
        let fields = SkillFrontmatter.parse(text)
        #expect(fields.name == "socratic-tutor")
        #expect(fields.description == "Teaches with 'questions'. Say \"teach me\".")
        #expect(SkillFrontmatter.body(of: text) == "# Body")
    }

    @Test func readsFoldedAndLiteralBlocksAndSkipsNestedKeys() {
        let text = """
        ---
        name: demo
        description: >
          First line
          second line
        metadata:
          name: not-this-one
          type: x
        ---
        Text
        """
        let fields = SkillFrontmatter.parse(text)
        #expect(fields.name == "demo")
        #expect(fields.description == "First line second line")
    }

    @Test func handlesMissingFrontmatter() {
        let text = "# Just a heading\n"
        #expect(SkillFrontmatter.parse(text) == SkillFrontmatter.Fields())
        #expect(SkillFrontmatter.body(of: text) == "# Just a heading")
        #expect(SkillFrontmatter.parse("---\nname: broken\n").name == nil)
    }

    @Test func handlesWindowsLineEndings() {
        let fields = SkillFrontmatter.parse("---\r\nname: crlf\r\ndescription: ok\r\n---\r\nBody\r\n")
        #expect(fields.name == "crlf")
        #expect(fields.description == "ok")
    }

    // MARK: Scanning and linking

    @Test func mergesLinksIntoOneSkillAndInstallsAndRemovesLinks() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "SkillTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let fileManager = FileManager.default

        // One real skill in the shared store, linked into Claude's folder.
        let shared = home.appending(path: ".agents/skills/tutor")
        try fileManager.createDirectory(at: shared, withIntermediateDirectories: true)
        try "---\nname: tutor\ndescription: Teaches.\n---\nBody".write(
            to: shared.appending(path: "SKILL.md"), atomically: true, encoding: .utf8
        )
        let claudeRoot = home.appending(path: ".claude/skills")
        try fileManager.createDirectory(at: claudeRoot, withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(at: claudeRoot.appending(path: "tutor"), withDestinationURL: shared)

        // A folder without SKILL.md isn't a skill.
        try fileManager.createDirectory(
            at: home.appending(path: ".codex/skills/not-a-skill"), withIntermediateDirectories: true
        )

        let scanner = SkillScanner(home: home)
        let skills = scanner.scan()
        let skill = try #require(skills.first)
        #expect(skills.count == 1)
        #expect(skill.name == "tutor")
        #expect(skill.summary == "Teaches.")
        #expect(skill.install(for: .claude)?.isSymlink == true)
        #expect(skill.install(for: .codex)?.isSymlink == false) // the shared store is Codex's
        #expect(skill.install(for: .antigravity) == nil)
        #expect(scanner.document(for: skill)?.contains("Body") == true)

        // Install for Antigravity, then remove that link again.
        let linker = SkillLinkService(home: home)
        try linker.link(skill, to: .antigravity)
        let linked = try #require(scanner.scan().first)
        let install = try #require(linked.install(for: .antigravity))
        #expect(install.isSymlink)
        #expect(throws: SkillLinkError.alreadyExists) { try linker.link(linked, to: .antigravity) }

        try linker.unlink(install)
        #expect(scanner.scan().first?.install(for: .antigravity) == nil)

        // A real folder is never removed.
        let realInstall = try #require(linked.install(for: .codex))
        #expect(throws: SkillLinkError.notALink) { try linker.unlink(realInstall) }
        #expect(fileManager.fileExists(atPath: shared.appending(path: "SKILL.md").path))
    }

    @Test func matchesNamesAndDescriptionsIgnoringCaseAndAccents() {
        let skill = AgentSkill(
            id: "/x", name: "Mobile-Parity", summary: "Karşılaştır iOS ve Android",
            directory: URL(fileURLWithPath: "/x"), installs: [], fileCount: 1, modified: nil
        )
        #expect(skill.matches(""))
        #expect(skill.matches("parity"))
        #expect(skill.matches("karsilastir"))
        #expect(!skill.matches("windows"))
    }
}
