import DeckCore
import SwiftUI

enum ProfileStatus {
    case running, signedOut, closed

    var label: String {
        switch self {
        case .running: return "Running"
        case .signedOut: return "Not signed in"
        case .closed: return "Closed"
        }
    }
}

extension AppModel {
    func status(_ p: Profile) -> ProfileStatus {
        isRunning(p) ? .running : (isFresh(p) ? .signedOut : .closed)
    }
}

enum Deck {
    static let cardRatio: CGFloat = 0.8
    static let cardRadius: CGFloat = 26
    static let live = Color(red: 0.36, green: 0.94, blue: 0.56)
}

/// The primary call to action: glass on macOS 26, the standard prominent style before that.
struct PrimaryAction: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

// MARK: card

/// A profile's colour, with its initial set huge and tone-on-tone, bleeding off the corner.
/// Sized by whatever frame it's given, so it serves the full card and the small previews.
struct ProfileArt: View {
    let color: ProfileColor
    let initial: String

    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [color.light, color.deep], startPoint: .top, endPoint: .bottom)
                Text(initial)
                    .font(.system(size: g.size.width * 1.22, weight: .black, design: .rounded))
                    .foregroundStyle(.black.opacity(0.17))
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: g.size.width * 0.2, y: g.size.width * 0.16)
                LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
        }
    }
}

struct StatusChip: View {
    let status: ProfileStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status == .running ? Deck.live : Color.white.opacity(0.55))
                .frame(width: 7, height: 7)
                .opacity(dim ? 0.3 : 1)
            Text(status.label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.black.opacity(0.26), in: Capsule())
        .task(id: status) {
            dim = false
            guard status == .running, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { dim = true }
        }
    }
}

struct ProfileTile: View {
    @EnvironmentObject var model: AppModel
    let profile: Profile
    @State private var hover = false
    @State private var confirmRemove = false

    private var status: ProfileStatus { model.status(profile) }
    private var running: Bool { status == .running }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Deck.cardRadius, style: .continuous) }

    var body: some View {
        ProfileArt(color: profile.color, initial: profile.initial)
            .aspectRatio(Deck.cardRatio, contentMode: .fit)
            .overlay {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        StatusChip(status: status)
                        Spacer(minLength: 4)
                        actionsMenu
                    }
                    Spacer(minLength: 8)
                    Text(profile.name)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let cmd = profile.codeCommand {
                        Text(cmd)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                            .padding(.top, 2)
                    }
                    openButton.padding(.top, 12)
                }
                .padding(14)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .shadow(color: running ? profile.color.swiftUI.opacity(0.5) : .black.opacity(0.22), radius: running ? 22 : 10, y: running ? 6 : 5)
            .scaleEffect(hover ? 1.025 : 1)
            .animation(.spring(duration: 0.25), value: hover)
            .onHover { hover = $0 }
            .contentShape(shape)
            .onTapGesture { open() }
            .confirmationDialog("Remove \(profile.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove and keep its data") { Task { await model.remove(profile, trashData: false) } }
                Button("Remove and move data to Trash", role: .destructive) { Task { await model.remove(profile, trashData: true) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The account itself isn't affected. Chats live with the account and come back when you sign in again.")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(profile.name), \(status.label)")
    }

    private func open() { Task { await model.launch(profile) } }

    private var openButton: some View {
        Button(action: open) {
            Text(running ? "Show" : "Open")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(running ? Color.white : profile.color.deep)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(running ? Color.white.opacity(0.22) : Color.white, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var actionsMenu: some View {
        Menu {
            Menu("Color") {
                ForEach(ProfileColor.allCases, id: \.self) { c in
                    Button {
                        model.setColor(profile, c)
                    } label: {
                        Label(c.rawValue.capitalized, systemImage: c == profile.color ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
            }
            Button(profile.codeCommand == nil ? "Add terminal command (claude-\(profile.id))" : "Remove terminal command") {
                model.toggleCommand(profile)
            }
            if let launcher = model.launcherURL(profile) {
                Button("Show Dock launcher in Finder") { model.reveal(launcher) }
                Button("Remove Dock launcher") { model.removeLauncher(profile) }
            } else {
                Button("Create Dock launcher") { model.addLauncher(profile) }
            }
            Divider()
            Button("Show data in Finder") { model.reveal(model.paths.dataDir(profile.id)) }
            Button("Show Claude Code config in Finder") { model.reveal(model.paths.codeConfigDir(profile.id)) }
            Divider()
            Button("Remove…", role: .destructive) { confirmRemove = true }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(.black.opacity(0.26), in: Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Actions for \(profile.name)")
    }
}

/// Your regular Claude, first in the grid. It can be opened or brought forward and nothing else:
/// no menu, no recolouring, no removal.
struct DefaultClaudeTile: View {
    @EnvironmentObject var model: AppModel
    @State private var hover = false

    private var running: Bool { model.defaultRunning }
    private var color: ProfileColor { .orange }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Deck.cardRadius, style: .continuous) }

    var body: some View {
        ProfileArt(color: color, initial: "C")
            .aspectRatio(Deck.cardRatio, contentMode: .fit)
            .overlay {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        StatusChip(status: running ? .running : .closed)
                        Spacer(minLength: 4)
                    }
                    Spacer(minLength: 8)
                    Text("Claude")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Your regular account")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.78))
                        .padding(.top, 2)
                    Button(action: open) {
                        Text(running ? "Show" : "Open")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(running ? Color.white : color.deep)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(running ? Color.white.opacity(0.22) : Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                }
                .padding(14)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .shadow(color: running ? color.swiftUI.opacity(0.5) : .black.opacity(0.22), radius: running ? 22 : 10, y: running ? 6 : 5)
            .scaleEffect(hover ? 1.025 : 1)
            .animation(.spring(duration: 0.25), value: hover)
            .onHover { hover = $0 }
            .contentShape(shape)
            .onTapGesture { open() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Claude, your regular account, \(running ? "running" : "closed")")
    }

    private func open() { Task { await model.openDefaultClaude() } }
}

struct NewProfileTile: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 42, height: 42)
                    .background(.quaternary, in: Circle())
                Text("New profile").font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(hover ? .primary : .secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(Deck.cardRatio, contentMode: .fit)
            .overlay(
                RoundedRectangle(cornerRadius: Deck.cardRadius, style: .continuous)
                    .strokeBorder(.secondary.opacity(hover ? 0.7 : 0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

/// Small square monogram for the menu bar panel.
struct Monogram: View {
    let profile: Profile
    var size: CGFloat = 30

    var body: some View {
        Text(profile.initial)
            .font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [profile.color.light, profile.color.deep], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}
