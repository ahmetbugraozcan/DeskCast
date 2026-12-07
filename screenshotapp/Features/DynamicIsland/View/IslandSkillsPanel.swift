import SwiftUI

// MARK: - Skills

/// Every agent skill on this Mac with a dot per agent it's installed for.
/// Clicking a row opens it in the manager window, which has the details.
struct SkillsPanelView: View {
    @ObservedObject var model: SkillsViewModel

    var body: some View {
        VStack(spacing: 8) {
            agentFilters

            if model.skills.isEmpty {
                if model.hasScanned {
                    IslandEmptyState(
                        systemImage: "wand.and.sparkles",
                        title: AppLocalization.string("island.skills.empty"),
                        message: AppLocalization.string("island.skills.emptyMessage")
                    )
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if model.filteredSkills.isEmpty {
                IslandEmptyState(
                    systemImage: "line.3.horizontal.decrease.circle",
                    title: AppLocalization.string("island.skills.noMatches")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(model.filteredSkills) { skill in
                            SkillRow(skill: skill) { model.openManager(selecting: skill.id) }
                        }
                    }
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.never)
                .islandScrollFade()
            }

            HStack {
                Text(AppLocalization.formatted("island.skills.total", model.skills.count))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(IslandPalette.tertiaryText)
                Spacer()
                IslandChipButton(
                    title: AppLocalization.string("island.skills.manage"),
                    systemImage: "rectangle.and.text.magnifyingglass"
                ) { model.openManager() }
            }
        }
        .activatesIslandPanel(model)
    }

    /// One chip per agent with its skill count; tapping filters the list.
    private var agentFilters: some View {
        HStack(spacing: 6) {
            ForEach(SkillAgent.allCases) { agent in
                let isOn = model.agentFilter == agent
                Button {
                    model.agentFilter = isOn ? nil : agent
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(agent.tint).frame(width: 7, height: 7)
                        Text(agent.displayName)
                            .lineLimit(1)
                        Text("\(model.count(for: agent))")
                            .monospacedDigit()
                            .foregroundStyle(isOn ? .black.opacity(0.55) : IslandPalette.tertiaryText)
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isOn ? .black : .white.opacity(0.85))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Capsule().fill(isOn ? Color.white : Color.white.opacity(0.1)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .animation(.easeOut(duration: 0.15), value: isOn)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct SkillRow: View {
    let skill: AgentSkill
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(skill.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !skill.summary.isEmpty {
                        Text(skill.summary)
                            .font(.system(size: 10))
                            .foregroundStyle(IslandPalette.tertiaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    ForEach(SkillAgent.allCases) { agent in
                        Circle()
                            .fill(skill.isInstalled(in: agent) ? agent.tint : IslandPalette.track)
                            .frame(width: 8, height: 8)
                            .help(agent.displayName)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(installedSummary))
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color(white: 0.16) : IslandPalette.card)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(IslandScaleButtonStyle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }

    private var installedSummary: String {
        let names = skill.installs.map(\.agent.displayName).joined(separator: ", ")
        return "\(skill.name): \(names)"
    }
}
