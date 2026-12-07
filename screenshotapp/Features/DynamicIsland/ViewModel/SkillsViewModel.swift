import AppKit
import Combine

/// Shows the manager window for the skills list.
@MainActor
protocol SkillsPresenting: AnyObject {
    func showManager()
}

/// The island's Skills panel and the Skills manager window share this model,
/// so both always show the same list. It scans only while one of them is open.
@MainActor
final class SkillsViewModel: ObservableObject, IslandPanelActivating {
    @Published private(set) var skills: [AgentSkill] = []
    @Published private(set) var isScanning = false
    @Published private(set) var hasScanned = false
    @Published var query = ""
    @Published var agentFilter: SkillAgent?
    @Published var selectedID: String?
    @Published var errorMessage: String?

    weak var presenter: SkillsPresenting?

    private let scanner: SkillScanning
    private let linker: SkillLinking
    private var scanTask: Task<Void, Never>?

    init(scanner: SkillScanning = SkillScanner(), linker: SkillLinking = SkillLinkService()) {
        self.scanner = scanner
        self.linker = linker
    }

    // MARK: Derived state

    var filteredSkills: [AgentSkill] {
        skills.filter { skill in
            (agentFilter.map(skill.isInstalled(in:)) ?? true) && skill.matches(query)
        }
    }

    var selectedSkill: AgentSkill? {
        skills.first { $0.id == selectedID }
    }

    func count(for agent: SkillAgent) -> Int {
        skills.filter { $0.isInstalled(in: agent) }.count
    }

    /// Skills installed for only some of the agents.
    var partialCount: Int {
        skills.filter { $0.installs.count < SkillAgent.allCases.count }.count
    }

    // MARK: Loading

    func setActive(_ active: Bool) {
        if active { reload() }
    }

    func reload() {
        scanTask?.cancel()
        isScanning = true
        let scanner = scanner
        scanTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) { scanner.scan() }.value
            guard !Task.isCancelled, let self else { return }
            skills = result
            isScanning = false
            hasScanned = true
            if let selectedID, !result.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
        }
    }

    func loadDocument(for skill: AgentSkill) async -> String? {
        let scanner = scanner
        return await Task.detached(priority: .userInitiated) { scanner.document(for: skill) }.value
    }

    // MARK: Actions

    func openManager(selecting id: String? = nil) {
        if let id { selectedID = id }
        presenter?.showManager()
    }

    /// Links the skill into the agent's folder, or removes that link.
    func setInstalled(_ skill: AgentSkill, in agent: SkillAgent, to installed: Bool) {
        do {
            if installed {
                try linker.link(skill, to: agent)
            } else if let install = skill.install(for: agent) {
                try linker.unlink(install)
            }
            errorMessage = nil
        } catch {
            errorMessage = AppLocalization.formatted(
                "skills.error.failed", agent.displayName, error.localizedDescription
            )
        }
        reload()
    }

    func reveal(_ skill: AgentSkill) {
        NSWorkspace.shared.activateFileViewerSelecting([skill.skillFileURL])
    }

    func openDocument(_ skill: AgentSkill) {
        NSWorkspace.shared.open(skill.skillFileURL)
    }

    func copyPath(_ skill: AgentSkill) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(skill.directory.path, forType: .string)
    }
}
