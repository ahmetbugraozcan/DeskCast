import SwiftUI

// MARK: - Skills manager window

/// The detailed view: search and filter the skills on the left, and for the
/// selected one its description, where it's installed (with a switch per
/// agent), its location and its full `SKILL.md`.
struct SkillsManagerView: View {
    @ObservedObject var model: SkillsViewModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 300)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 460)
        .task { model.reload() }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(AppLocalization.string("skills.manager.search"), text: $model.query)
                    .textFieldStyle(.plain)
                Button {
                    model.reload()
                } label: {
                    if model.isScanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .help(AppLocalization.string("skills.manager.refresh"))
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Picker("", selection: $model.agentFilter) {
                Text(AppLocalization.string("skills.manager.all")).tag(SkillAgent?.none)
                ForEach(SkillAgent.allCases) { agent in
                    Text(agent.displayName).tag(SkillAgent?.some(agent))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if model.filteredSkills.isEmpty {
                Spacer()
                Text(AppLocalization.string(model.hasScanned ? "skills.manager.noMatches" : "island.skills.scanning"))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List(model.filteredSkills, selection: $model.selectedID) { skill in
                    SidebarRow(skill: skill).tag(skill.id)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }

            Text(AppLocalization.formatted("island.skills.total", model.skills.count))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let skill = model.selectedSkill {
            SkillDetailView(model: model, skill: skill)
                .id(skill.id)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "wand.and.sparkles")
                    .font(.system(size: 34))
                    .foregroundStyle(.tertiary)
                Text(AppLocalization.string("skills.manager.noSelection"))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SidebarRow: View {
    let skill: AgentSkill

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(skill.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                if !skill.summary.isEmpty {
                    Text(skill.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForEach(SkillAgent.allCases) { agent in
                    Circle()
                        .fill(skill.isInstalled(in: agent) ? agent.tint : Color.secondary.opacity(0.25))
                        .frame(width: 7, height: 7)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

private struct SkillDetailView: View {
    @ObservedObject var model: SkillsViewModel
    let skill: AgentSkill

    @State private var document: String?
    @State private var didLoadDocument = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                installSection
                metadataSection
                documentSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: skill.id) {
            didLoadDocument = false
            document = await model.loadDocument(for: skill)
            didLoadDocument = true
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(skill.name)
                .font(.title.weight(.semibold))
                .textSelection(.enabled)
            if !skill.summary.isEmpty {
                Text(skill.summary)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(AppLocalization.string("skills.manager.reveal"), systemImage: "folder") {
                    model.reveal(skill)
                }
                Button(AppLocalization.string("skills.manager.openFile"), systemImage: "doc.text") {
                    model.openDocument(skill)
                }
                Button(AppLocalization.string("skills.manager.copyPath"), systemImage: "doc.on.doc") {
                    model.copyPath(skill)
                }
            }
            .controlSize(.small)
            .padding(.top, 4)
        }
    }

    private var installSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("skills.manager.installedIn")
            VStack(spacing: 0) {
                ForEach(Array(SkillAgent.allCases.enumerated()), id: \.element.id) { index, agent in
                    if index > 0 { Divider() }
                    agentRow(agent)
                }
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func agentRow(_ agent: SkillAgent) -> some View {
        let install = skill.install(for: agent)
        // A real folder is the skill itself, so it can't be switched off here.
        let canToggle = install?.isSymlink ?? true

        return HStack(spacing: 10) {
            Circle().fill(agent.tint).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.displayName).fontWeight(.medium)
                Text(status(of: install))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { install != nil },
                set: { model.setInstalled(skill, in: agent, to: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .disabled(!canToggle)
            .help(canToggle ? "" : AppLocalization.string("skills.manager.cannotUnlink"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func status(of install: AgentSkill.Install?) -> String {
        guard let install else { return AppLocalization.string("skills.manager.notInstalled") }
        let place = install.entryURL.deletingLastPathComponent().path
            .replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let kind = AppLocalization.string(install.isSymlink ? "skills.manager.link" : "skills.manager.folder")
        return "\(kind) · \(place)"
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("skills.manager.details")
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    label("skills.manager.location")
                    Text(skill.directory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .textSelection(.enabled)
                }
                GridRow {
                    label("skills.manager.files")
                    Text("\(skill.fileCount)")
                }
                if let modified = skill.modified {
                    GridRow {
                        label("skills.manager.modified")
                        Text(modified.formatted(date: .abbreviated, time: .shortened))
                    }
                }
            }
            .font(.callout)
        }
    }

    private var documentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("skills.manager.instructions")
            Group {
                if let document {
                    Text(SkillFrontmatter.body(of: document))
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if didLoadDocument {
                    Text(AppLocalization.string("skills.manager.unreadable")).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func sectionTitle(_ key: String) -> some View {
        Text(AppLocalization.string(key))
            .font(.headline)
    }

    private func label(_ key: String) -> some View {
        Text(AppLocalization.string(key)).foregroundStyle(.secondary)
    }
}
