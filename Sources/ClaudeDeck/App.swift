import DeckCore
import SwiftUI

/// Receives claude:// links (macOS delivers them here once Deck for Claude owns the scheme).
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var handler: (([URL]) -> Void)?
    /// Links that arrive before the model exists, e.g. the launch that a link itself caused.
    static var pending: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        if let h = Self.handler { h(urls) } else { Self.pending += urls }
    }
}

@main
struct ClaudeDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Deck for Claude", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 620, minHeight: 600)
                .deckWindow()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 800, height: 640)

        MenuBarExtra {
            MenuPanel().environmentObject(model)
        } label: {
            Image(nsImage: Badge.menuBar(model.frontmost))
        }
        .menuBarExtraStyle(.window)
    }
}

extension View {
    /// Frosted window background; the title bar is hidden, so the top strip stays draggable.
    @ViewBuilder func deckWindow() -> some View {
        if #available(macOS 15, *) {
            self.containerBackground(.regularMaterial, for: .window)
        } else {
            self
        }
    }
}

struct MenuPanel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 2) {
            if model.profiles.isEmpty {
                Text("No profiles yet")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            if model.defaultInstalled {
                PanelRow(mark: Profile(id: "default", name: "Claude", color: .orange), title: "Claude",
                         status: model.defaultRunning ? .running : .closed) { await model.openDefaultClaude() }
            }
            ForEach(model.profiles) { p in
                PanelRow(mark: p, title: p.name, status: model.status(p)) { await model.launch(p) }
            }

            if let worst = model.findings.first(where: { $0.severity != .info }) {
                Divider().padding(.vertical, 4)
                Label(worst.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }

            Divider().padding(.vertical, 4)
            PanelButton(title: "Open Deck for Claude", systemImage: "square.grid.2x2") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            PanelButton(title: "Quit Deck for Claude", systemImage: "power") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(8)
        .frame(width: 280)
    }
}

private struct PanelRow: View {
    let mark: Profile
    let title: String
    let status: ProfileStatus
    let action: () async -> Void
    @State private var hover = false

    var body: some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 10) {
                Monogram(profile: mark)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13.5, weight: .medium))
                    Text(status.label).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
                if status == .running {
                    Circle().fill(Deck.live).frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover ? Color.primary.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct PanelButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hover ? Color.primary.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
