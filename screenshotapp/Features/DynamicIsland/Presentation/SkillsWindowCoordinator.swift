import AppKit
import SwiftUI

/// Owns the Skills manager window: one window, reused each time it opens.
@MainActor
final class SkillsWindowCoordinator: NSObject, SkillsPresenting, NSWindowDelegate {
    private let model: SkillsViewModel
    private let willShow: () -> Void
    private var window: NSWindow?

    init(model: SkillsViewModel, willShow: @escaping () -> Void = {}) {
        self.model = model
        self.willShow = willShow
    }

    func showManager() {
        willShow()
        NSApp.activate(ignoringOtherApps: true)

        let window = window ?? makeWindow()
        self.window = window
        model.reload()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // The hosting view keeps no state worth holding, so let it go.
        window?.contentView = nil
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 980, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = AppLocalization.string("skills.manager.title")
        window.isReleasedWhenClosed = false
        window.minSize = CGSize(width: 760, height: 460)
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: SkillsManagerView(model: model)
                .environment(\.locale, AppLocalization.currentLanguage.locale)
        )
        window.center()
        return window
    }
}
