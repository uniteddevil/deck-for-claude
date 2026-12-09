import DeckCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var showNew = false
    @State private var showAutoFixInfo = false

    private let columns = [GridItem(.adaptive(minimum: 168, maximum: 210), spacing: 18, alignment: .top)]

    private var runningCount: Int { model.profiles.filter { model.isRunning($0) }.count + (model.defaultRunning ? 1 : 0) }
    private var totalCount: Int { model.profiles.count + (model.defaultInstalled ? 1 : 0) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                if !model.routeLinks && !model.profiles.isEmpty {
                    LinkRoutingBanner().padding(.horizontal, 28).padding(.bottom, 16)
                }
                if !model.findings.isEmpty {
                    HealthBanner().padding(.horizontal, 28).padding(.bottom, 16)
                }
                if model.profiles.isEmpty {
                    EmptyState(showNew: $showNew).padding(.top, 36)
                } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        if model.defaultInstalled { DefaultClaudeTile() }
                        ForEach(model.profiles) { ProfileTile(profile: $0) }
                        NewProfileTile { showNew = true }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 8)
                    .padding(.bottom, 12)
                }
            }
            footer
        }
        .sheet(isPresented: $showNew) { NewProfileView().environmentObject(model) }
        .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .alert("Sign in carefully", isPresented: Binding(get: { model.signInWarning != nil }, set: { if !$0 { model.signInWarning = nil } }),
               presenting: model.signInWarning) { p in
            Button("Open \(p.name)") { Task { await model.launch(p, confirmed: true) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Claude's sign-in link goes to whichever Claude macOS picks, so the first login can land in the wrong one. Turn on “Route sign-in links” at the bottom of this window, or quit your other Claude windows (⌘Q) first.")
        }
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Profiles")
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.5)
                if !model.profiles.isEmpty {
                    Text(runningCount == 0 ? "None open" : "\(runningCount) of \(totalCount) open")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !model.profiles.isEmpty {
                Button { showNew = true } label: {
                    Label("New profile", systemImage: "plus")
                }
                .controlSize(.large)
                .modifier(PrimaryAction())
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 40)
        .padding(.bottom, 18)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Toggle("Fix wrong-account relaunches", isOn: $model.autoRehome)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .fixedSize()
                Toggle("Route sign-in links", isOn: $model.routeLinks)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .fixedSize()
                    .padding(.leading, 10)
                Button { showAutoFixInfo.toggle() } label: {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("About these settings")
                .popover(isPresented: $showAutoFixInfo, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("**Fix wrong-account relaunches.** When Claude updates itself, it restarts on your default account. Deck for Claude notices within a few seconds and moves the profile back.")
                        Text("**Route sign-in links.** Google and connector sign-ins return through a claude:// link, and macOS always sends it to your regular Claude. While a profile is open, Deck for Claude catches the link and hands it to the Claude you were just using. When no profile is open, links go straight to your regular Claude again.")
                    }
                    .font(.system(size: 12.5))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 290)
                    .padding(14)
                }
                Spacer(minLength: 12)
                if let last = model.log.first {
                    Text(last)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(-1)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 11)
        }
    }
}

// MARK: empty

struct EmptyState: View {
    @Binding var showNew: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spread = false

    private struct Fan { let color: ProfileColor; let letter: String; let angle: Double; let dx: CGFloat; let dy: CGFloat }
    private let fan = [
        Fan(color: .blue, letter: "P", angle: -12, dx: -128, dy: 18),
        Fan(color: .purple, letter: "C", angle: 12, dx: 128, dy: 18),
        Fan(color: .orange, letter: "W", angle: 0, dx: 0, dy: 0),
    ]

    var body: some View {
        VStack(spacing: 30) {
            ZStack {
                ForEach(Array(fan.enumerated()), id: \.offset) { _, f in
                    ProfileArt(color: f.color, initial: f.letter)
                        .frame(width: 118, height: 148)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                        .rotationEffect(.degrees(spread ? f.angle : 0))
                        .offset(x: spread ? f.dx : 0, y: spread ? f.dy : 0)
                }
            }
            .frame(height: 190)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Run every Claude account at once")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.4)
                    .multilineTextAlignment(.center)
                Text("Each profile keeps its own login, chats and settings, and they can all be open together.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            Button { showNew = true } label: {
                Label("Create your first profile", systemImage: "plus")
            }
            .controlSize(.large)
            .modifier(PrimaryAction())
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .onAppear {
            if reduceMotion { spread = true } else { withAnimation(.spring(duration: 0.8, bounce: 0.3).delay(0.15)) { spread = true } }
        }
    }
}

// MARK: link routing

struct LinkRoutingBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sign-ins open the wrong Claude").font(.system(size: 13, weight: .semibold))
                Text("Google and connector sign-ins always come back to your regular Claude. Turn on link routing to send them to the profile you started from.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Turn on") { model.routeLinks = true }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1))
    }
}

// MARK: health

struct HealthBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.findings.enumerated()), id: \.element.id) { i, f in
                if i > 0 { Divider().padding(.leading, 40) }
                FindingRow(finding: f)
            }
        }
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 1))
    }

    /// Amber only when something is actually wrong; notes stay neutral.
    private var tint: Color { model.findings.allSatisfy { $0.severity == .info } ? .secondary : .orange }
}

struct FindingRow: View {
    @EnvironmentObject var model: AppModel
    let finding: Finding

    private var tint: Color { finding.severity == .problem ? .red : finding.severity == .warning ? .orange : .secondary }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: finding.severity == .problem ? "exclamationmark.octagon.fill"
                  : finding.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(tint)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title).font(.system(size: 13, weight: .semibold))
                Text(finding.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if case .allowIconChanges = finding.fix {
                Button("Hide") { model.hideIconNotice() }
                    .controlSize(.small)
                    .buttonStyle(.borderless)
                Button("Open Settings") { Task { await model.apply(finding) } }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
            } else if finding.fix != nil {
                Button("Fix") { Task { await model.apply(finding) } }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: new profile

struct NewProfileView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var o = NewProfileOptions()
    @FocusState private var nameFocused: Bool

    private var importAvailable: Bool { model.code.defaultDataExists() }
    private var connectorNames: [String] { model.code.defaultConnectorNames() }
    private var slug: String { slugify(o.name) }
    private var previewInitial: String {
        o.name.trimmingCharacters(in: .whitespaces).isEmpty ? "" : Profile(id: "preview", name: o.name, color: o.color).initial
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New profile").font(.system(size: 22, weight: .bold)).tracking(-0.3)

            HStack(alignment: .top, spacing: 24) {
                preview
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Name").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                        TextField("Work, Personal, Client", text: $o.name)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: nameFocused ? 2 : 0))
                            .focused($nameFocused)
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Color").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                        HStack(spacing: 9) {
                            ForEach(ProfileColor.allCases, id: \.self) { c in
                                Button { o.color = c } label: {
                                    Circle().fill(c.swiftUI)
                                        .frame(width: 24, height: 24)
                                        .overlay(Circle().strokeBorder(Color.primary, lineWidth: o.color == c ? 2 : 0).padding(-4))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(c.rawValue.capitalized)
                                .accessibilityAddTraits(o.color == c ? .isSelected : [])
                            }
                        }
                        .padding(4)
                    }
                    Spacer(minLength: 0)
                }
            }

            VStack(spacing: 0) {
                OptionRow(title: "Terminal command",
                          detail: "Adds claude-\(slug.isEmpty ? "name" : slug) so Claude Code in Terminal uses this account.",
                          isOn: $o.installCommand)
                Divider().padding(.leading, 14)
                OptionRow(title: "Copy my Claude Code setup",
                          detail: "Settings, CLAUDE.md, skills, commands and agents. Not your history.",
                          isOn: $o.seedCode, enabled: o.installCommand)
                Divider().padding(.leading, 14)
                OptionRow(title: "Copy my Desktop connectors\(connectorNames.isEmpty ? "" : " (\(connectorNames.count))")",
                          detail: connectorNames.isEmpty ? "Your regular Claude has no connectors to copy."
                              : "Brings over the connectors set up in your regular Claude.",
                          isOn: $o.copyConnectors, enabled: !connectorNames.isEmpty)
                Divider().padding(.leading, 14)
                OptionRow(title: "Import my Desktop history",
                          detail: "Copies your regular Claude's data and leaves the original alone. Quit it first.",
                          isOn: $o.importHistory, enabled: importAvailable)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
                Button {
                    Task { if await model.create(o) { dismiss() } }
                } label: {
                    if model.busy { ProgressView().controlSize(.small) } else { Text("Create profile") }
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .modifier(PrimaryAction())
                .disabled(slug.isEmpty || model.busy)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onAppear { nameFocused = true }
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return ProfileArt(color: o.color, initial: previewInitial)
            .frame(width: 120, height: 150)
            .overlay(alignment: .bottomLeading) {
                Text(o.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Name" : o.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(o.name.isEmpty ? 0.6 : 1))
                    .lineLimit(2)
                    .padding(13)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .shadow(color: o.color.swiftUI.opacity(0.4), radius: 16, y: 6)
            .animation(.easeOut(duration: 0.2), value: o.color)
            .accessibilityHidden(true)
    }
}

struct OptionRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var enabled = true

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .opacity(enabled ? 1 : 0.45)
        .disabled(!enabled)
    }
}
