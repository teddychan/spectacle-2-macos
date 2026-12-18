import Testing
import AppKit
import Carbon.HIToolbox
import DragonKit
import SpectacleCore
@testable import Spectacle2

// Global hot keys are suspended exactly while a shortcut recorder is recording. The controller
// tests use a stub instead of HotKeyManager, so no real Carbon hot key is ever claimed; the
// recorder tests use an offscreen window that is never shown.

/// Records what `register` / `unregisterAll` leave registered, in place of Carbon.
private final class StubHotKeys: HotKeyRegistering {
    var registered: [WindowAction: Shortcut] = [:]
    var claimedElsewhere: Set<WindowAction> = []

    func register(_ map: [WindowAction: Shortcut]) -> Set<WindowAction> {
        registered = map.filter { !claimedElsewhere.contains($0.key) }
        return claimedElsewhere.intersection(map.keys)
    }
    func unregisterAll() { registered = [:] }
}

@MainActor
private func makeController() -> (WindowActionController, StubHotKeys) {
    let hotKeys = StubHotKeys()
    return (WindowActionController(makeHotKeys: { _ in hotKeys }), hotKeys)
}

/// Every `.spectacleShortcutRecordingChanged` value posted while it is alive.
private final class RecordingChanges: @unchecked Sendable {
    private(set) var values: [Bool] = []
    private var token: NSObjectProtocol?

    init() {
        token = NotificationCenter.default.addObserver(
            forName: .spectacleShortcutRecordingChanged, object: nil, queue: nil
        ) { [unowned self] note in self.values.append((note.object as? Bool) ?? false) }
    }
    func stop() { token.map(NotificationCenter.default.removeObserver) }
}

@MainActor
private func makeWindowWithRecorder() -> (NSWindow, ShortcutRecorderField.RecorderButton) {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 300, height: 100),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let recorder = ShortcutRecorderField.RecorderButton(frame: NSRect(x: 10, y: 10, width: 200, height: 28))
    window.contentView!.addSubview(recorder)
    return (window, recorder)
}

@MainActor
@Test func mapChangedWhileRecordingIsRegisteredOnlyWhenRecordingEnds() {
    let (controller, hotKeys) = makeController()
    controller.start(with: DefaultShortcuts.map)
    controller.setRecording(true)
    #expect(hotKeys.registered.isEmpty)

    var changed = DefaultShortcuts.map
    changed[.leftHalf] = Shortcut(keyCode: UInt16(kVK_ANSI_K), modifiers: [.control, .option])
    controller.updateShortcuts(changed)        // e.g. Restore Defaults clicked mid-recording
    #expect(hotKeys.registered.isEmpty)

    controller.setRecording(false)
    #expect(hotKeys.registered == changed)
}

@MainActor
@Test func updateShortcutsReportsConflictsWhenNotRecording() {
    let (controller, hotKeys) = makeController()
    hotKeys.claimedElsewhere = [.center]
    controller.start(with: DefaultShortcuts.map)

    #expect(controller.updateShortcuts(DefaultShortcuts.map) == [.center])
}

@MainActor
@Test func recorderRemovedFromItsWindowWhileRecordingEndsRecording() {
    let changes = RecordingChanges()
    defer { changes.stop() }
    let (window, recorder) = makeWindowWithRecorder()
    defer { window.close() }

    recorder.performClick(nil)
    #expect(changes.values == [true])

    recorder.removeFromSuperview()             // SwiftUI replacing the Shortcuts pane
    #expect(changes.values == [true, false])
}

@MainActor
@Test func captureEndsRecordingBeforeReportingTheShortcut() throws {
    let changes = RecordingChanges()
    defer { changes.stop() }
    let (window, recorder) = makeWindowWithRecorder()
    defer { window.close() }
    var changesWhenReported: [Bool] = []
    var reported: Shortcut?
    recorder.onCapture = { sc in reported = sc; changesWhenReported = changes.values }

    recorder.performClick(nil)
    let event = try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "\u{0B}",
        charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(kVK_ANSI_K)))
    recorder.keyDown(with: event)

    // The pane applies the new map from onCapture; hot keys must already be back on by then, so
    // that it registers and its conflict set is real.
    #expect(reported == Shortcut(keyCode: UInt16(kVK_ANSI_K), modifiers: [.control, .option]))
    #expect(changesWhenReported == [true, false])
}

// The recorder's own key handling: Esc cancels, Delete clears, a key without a modifier is
// refused and recording goes on. Keys are delivered straight to `keyDown`, as the window would.

@MainActor
private func key(_ keyCode: Int, _ modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
    try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
        isARepeat: false, keyCode: UInt16(keyCode)))
}

private let centerDefault = Shortcut(keyCode: UInt16(kVK_ANSI_C), modifiers: [.option, .command])

@MainActor
@Test func recorderShowsItsShortcutAndRecordingWhileItRecords() {
    let (window, recorder) = makeWindowWithRecorder()
    defer { window.close() }
    recorder.shortcut = centerDefault
    #expect(recorder.title == centerDefault.displayString)

    recorder.performClick(nil)
    #expect(recorder.title == L("app.shortcuts.recorder.recording"))

    recorder.performClick(nil)                 // a second click stops recording
    #expect(recorder.title == centerDefault.displayString)

    recorder.shortcut = nil
    #expect(recorder.title == L("app.shortcuts.recorder.record"))
}

@MainActor
@Test func escapeCancelsRecordingAndKeepsTheShortcut() throws {
    let changes = RecordingChanges()
    defer { changes.stop() }
    let (window, recorder) = makeWindowWithRecorder()
    defer { window.close() }
    recorder.shortcut = centerDefault
    var captured = 0
    recorder.onCapture = { _ in captured += 1 }

    recorder.performClick(nil)
    recorder.keyDown(with: try key(kVK_Escape, in: window))

    #expect(changes.values == [true, false])
    #expect(captured == 0)
    #expect(recorder.shortcut == centerDefault)
}

@MainActor
@Test func deleteClearsTheShortcutAndEndsRecording() throws {
    let changes = RecordingChanges()
    defer { changes.stop() }
    let (window, recorder) = makeWindowWithRecorder()
    defer { window.close() }
    recorder.shortcut = centerDefault
    var reported: [Shortcut?] = []
    recorder.onCapture = { reported.append($0) }

    recorder.performClick(nil)
    recorder.keyDown(with: try key(kVK_Delete, in: window))

    #expect(changes.values == [true, false])
    #expect(reported == [nil])
    #expect(recorder.shortcut == nil)
}

@MainActor
@Test func aKeyWithoutAModifierIsRefusedAndRecordingGoesOn() throws {
    let changes = RecordingChanges()
    defer { changes.stop() }
    let (window, recorder) = makeWindowWithRecorder()
    defer { window.close() }
    var captured = 0
    recorder.onCapture = { _ in captured += 1 }

    recorder.performClick(nil)
    recorder.keyDown(with: try key(kVK_ANSI_K, in: window))
    #expect(captured == 0)
    #expect(changes.values == [true])          // still recording

    recorder.keyDown(with: try key(kVK_ANSI_K, [.shift, .command], in: window))
    #expect(captured == 1)
    #expect(recorder.shortcut == Shortcut(keyCode: UInt16(kVK_ANSI_K), modifiers: [.shift, .command]))
    #expect(changes.values == [true, false])
}

@Test func recorderKeepsOnlyTheFourShortcutModifiers() {
    let mods = ShortcutRecorderField.RecorderButton.modifierFlags(
        from: [.command, .option, .control, .shift, .capsLock, .function, .numericPad])
    #expect(mods == [.command, .option, .control, .shift])
    #expect(ShortcutRecorderField.RecorderButton.modifierFlags(from: [.capsLock, .function]).isEmpty)
}
