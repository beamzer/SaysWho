import AppKit
import SwiftUI

@main
struct SaysWhoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("SaysWho", id: "main") {
            ContentView(model: AppModel.shared, player: AppModel.shared.player)
                .frame(minWidth: 1000, minHeight: 620)
        }
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open…") { AppModel.shared.showOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { AppModel.shared.save() }
                    .keyboardShortcut("s")
            }
            CommandMenu("Playback") {
                Button("Play / Pause (Space)") { AppModel.shared.togglePlaySelected() }
                Button("Back 5 Seconds") { AppModel.shared.player.skip(-5) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Forward 5 Seconds") { AppModel.shared.player.skip(5) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Divider()
                Button("Show All Turns") { AppModel.shared.filterLabel = nil }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Space = play/pause, unless you are typing in a text field.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 49,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  !(NSApp.keyWindow?.firstResponder is NSText),
                  NSApp.keyWindow?.attachedSheet == nil,
                  MainActor.assumeIsolated({ AppModel.shared.project != nil && !AppModel.shared.showRetranscribe })
            else { return event }
            MainActor.assumeIsolated { AppModel.shared.togglePlaySelected() }
            return nil
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        MainActor.assumeIsolated { AppModel.shared.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppModel.shared.confirmDiscardChanges() } ? .terminateNow : .terminateCancel
    }
}
