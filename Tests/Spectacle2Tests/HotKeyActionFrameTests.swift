import Testing
import AppKit
import SpectacleCore
@testable import Spectacle2

// Every window action fired the way a global hot key fires it: through the handler that
// `WindowActionController.start` hands the hot-key layer, with a stub in place of Carbon (no real
// hot key is claimed) and a simulated window and screens in place of Accessibility and NSScreen.
//
// The screen is a 1512×757 visible frame at y 55 (Cocoa coordinates) and the window starts at the
// neutral frame 97,116 520×330, so every expected frame below is the one a window on that screen
// lands on in the running app.

private let visibleFrame = CGRect(x: 0, y: 55, width: 1512, height: 757)
private let neutral = CGRect(x: 97, y: 116, width: 520, height: 330)
/// A second display to the right, for Next and Previous Display.
private let secondVisibleFrame = CGRect(x: 1512, y: 0, width: 1920, height: 1055)

/// A window that takes every frame it is given, on one or two screens.
private final class FakeWindows: WindowAccessing {
    let window = AXUIElementCreateApplication(getpid())
    var frame = neutral
    var screens = [visibleFrame]

    var isTrusted: Bool { true }
    func focusedWindow() -> AXUIElement? { window }
    func windowUnderCursor(atCocoaPoint _: CGPoint) -> AXUIElement? { window }
    func frame(of _: AXUIElement) -> CGRect? { frame }
    func setFrame(_ r: CGRect, of _: AXUIElement) { frame = r }
    func sourceVisibleFrame(for rect: CGRect) -> CGRect {
        screens.first { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) } ?? screens[0]
    }
    func destinationVisibleFrame(for rect: CGRect, direction: Int) -> CGRect {
        let source = sourceVisibleFrame(for: rect)
        guard screens.count > 1, let i = screens.firstIndex(of: source) else { return source }
        return screens[(i + direction + screens.count) % screens.count]
    }
}

/// Keeps the handler the controller registers, so a test can press a hot key without Carbon.
private final class CapturedHotKeys: HotKeyRegistering {
    let fire: @Sendable (WindowAction) -> Void
    init(_ fire: @escaping @Sendable (WindowAction) -> Void) { self.fire = fire }
    func register(_ map: [WindowAction: Shortcut]) -> Set<WindowAction> { [] }
    func unregisterAll() {}
}

@MainActor
private final class Rig {
    let windows = FakeWindows()
    let controller: WindowActionController
    private var hotKeys: CapturedHotKeys?

    init(gap: CGFloat = 0) {
        var captured: CapturedHotKeys?
        controller = WindowActionController(makeHotKeys: { fire in
            let hk = CapturedHotKeys(fire)
            captured = hk
            return hk
        }, windows: windows)
        controller.gapProvider = { (gap, false) }
        controller.start(with: DefaultShortcuts.map)
        hotKeys = captured
    }

    /// Presses the action's hot key and returns where the window ended up.
    @discardableResult
    func press(_ action: WindowAction) -> CGRect {
        hotKeys!.fire(action)
        return windows.frame
    }

    func reset() { windows.frame = neutral }
}

private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

/// Each action pressed repeatedly from the neutral frame, and the frame after each press.
private let pressSequences: [(WindowAction, [CGRect])] = [
    // Halves: ½ → ⅔ → ⅓.
    (.leftHalf, [rect(0, 55, 756, 757), rect(0, 55, 1008, 757), rect(0, 55, 504, 757)]),
    (.rightHalf, [rect(756, 55, 756, 757), rect(504, 55, 1008, 757), rect(1008, 55, 504, 757)]),
    (.topHalf, [rect(0, 434, 1512, 378), rect(0, 308, 1512, 504), rect(0, 560, 1512, 252)]),
    (.bottomHalf, [rect(0, 55, 1512, 379), rect(0, 55, 1512, 505), rect(0, 55, 1512, 253)]),
    // Corners: quarter → ⅔ width → ⅓ width. The odd point of the 757 height goes to the bottom.
    (.upperLeft, [rect(0, 434, 756, 378), rect(0, 434, 1008, 378), rect(0, 434, 504, 378)]),
    (.upperRight, [rect(756, 434, 756, 378), rect(504, 434, 1008, 378), rect(1008, 434, 504, 378)]),
    (.lowerLeft, [rect(0, 55, 756, 379), rect(0, 55, 1008, 379), rect(0, 55, 504, 379)]),
    (.lowerRight, [rect(756, 55, 756, 379), rect(504, 55, 1008, 379), rect(1008, 55, 504, 379)]),
    // Center keeps the size; Fullscreen fills the visible frame. Pressing again changes nothing.
    (.center, [rect(496, 269, 520, 330), rect(496, 269, 520, 330)]),
    (.fullscreen, [visibleFrame, visibleFrame]),
    // Next Third steps through the columns, then the rows.
    (.nextThird, [rect(0, 55, 504, 757), rect(504, 55, 504, 757), rect(1008, 55, 504, 757),
                  rect(0, 560, 1512, 252), rect(0, 308, 1512, 252), rect(0, 55, 1512, 253),
                  rect(0, 55, 504, 757)]),
    (.previousThird, [rect(0, 55, 504, 757), rect(0, 55, 1512, 253), rect(0, 308, 1512, 252)]),
    // The fixed thirds land on the same tile every time.
    (.leftThird, [rect(0, 55, 504, 757), rect(0, 55, 504, 757)]),
    (.centerThird, [rect(504, 55, 504, 757), rect(504, 55, 504, 757)]),
    (.rightThird, [rect(1008, 55, 504, 757), rect(1008, 55, 504, 757)]),
    (.leftTwoThirds, [rect(0, 55, 1008, 757), rect(0, 55, 1008, 757)]),
    (.centerTwoThirds, [rect(252, 55, 1008, 757), rect(252, 55, 1008, 757)]),
    (.rightTwoThirds, [rect(504, 55, 1008, 757), rect(504, 55, 1008, 757)]),
    // 30 pt larger or smaller each way, centre kept.
    (.makeLarger, [rect(82, 101, 550, 360), rect(67, 86, 580, 390)]),
    (.makeSmaller, [rect(112, 131, 490, 300)]),
]

@MainActor
@Test(arguments: pressSequences.map(\.0))
func everyActionsHotKeyMovesTheWindowToItsTile(_ action: WindowAction) {
    let expected = pressSequences.first { $0.0 == action }!.1
    let rig = Rig()
    let landed = expected.indices.map { _ in rig.press(action) }
    #expect(landed == expected, "\(action): \(landed)")
}

@MainActor
@Test func everyActionHasAHotKeyFrameCheck() {
    let covered = Set(pressSequences.map(\.0))
    let elsewhere: Set<WindowAction> = [.nextDisplay, .previousDisplay, .undo, .redo]
    #expect(covered.union(elsewhere) == Set(WindowAction.allCases))
}

@MainActor
@Test func makeSmallerBackFromMakeLargerReturnsToTheStartFrame() {
    let rig = Rig()
    rig.press(.makeLarger)
    #expect(rig.press(.makeSmaller) == neutral)
}

@MainActor
@Test func undoAndRedoHotKeysWalkBackAndForthThroughMoves() {
    let rig = Rig()
    let left = rig.press(.leftHalf)
    let center = rig.press(.center)

    #expect(rig.press(.undo) == left)
    #expect(rig.press(.undo) == neutral)
    #expect(rig.press(.undo) == neutral)       // nothing left to undo
    #expect(rig.press(.redo) == left)
    #expect(rig.press(.redo) == center)
    #expect(rig.press(.redo) == center)        // nothing left to redo
}

@MainActor
@Test func gapSettingIsAppliedToTheHotKeysTile() {
    let rig = Rig(gap: 10)
    #expect(rig.press(.leftHalf) == rect(10, 65, 741, 737))
    rig.reset()
    #expect(rig.press(.fullscreen) == rect(10, 65, 1492, 737))
    rig.reset()
    #expect(rig.press(.center) == rect(496, 269, 520, 330))   // the gap leaves Center alone
}

@MainActor
@Test func nextAndPreviousDisplayCentreTheWindowOnTheOtherDisplay() {
    let rig = Rig()
    rig.windows.screens = [visibleFrame, secondVisibleFrame]

    #expect(rig.press(.nextDisplay) == rect(2212, 363, 520, 330))
    #expect(rig.press(.nextDisplay) == rect(496, 269, 520, 330))    // wraps to the first
    #expect(rig.press(.previousDisplay) == rect(2212, 363, 520, 330))
}

@MainActor
@Test func displayMovesCentreTheWindowWhenThereIsOneDisplay() {
    // The status menu disables these items with one display; the hot key still fires and
    // centres the window on the display it is on.
    let rig = Rig()
    #expect(rig.press(.nextDisplay) == rect(496, 269, 520, 330))
    rig.reset()
    #expect(rig.press(.previousDisplay) == rect(496, 269, 520, 330))
}

@MainActor
@Test func aHotKeyWithNoFocusedWindowMovesNothing() throws {
    final class NoWindow: WindowAccessing {
        var lookups = 0
        var isTrusted: Bool { true }
        func focusedWindow() -> AXUIElement? { lookups += 1; return nil }
        func windowUnderCursor(atCocoaPoint _: CGPoint) -> AXUIElement? { nil }
        func frame(of _: AXUIElement) -> CGRect? { nil }
        func setFrame(_: CGRect, of _: AXUIElement) { Issue.record("moved a window that isn't there") }
        func sourceVisibleFrame(for _: CGRect) -> CGRect { visibleFrame }
        func destinationVisibleFrame(for _: CGRect, direction _: Int) -> CGRect { visibleFrame }
    }
    var fire: (@Sendable (WindowAction) -> Void)?
    let windows = NoWindow()
    let controller = WindowActionController(makeHotKeys: { f in fire = f; return CapturedHotKeys(f) },
                                            windows: windows)
    controller.start(with: DefaultShortcuts.map)
    let press = try #require(fire)
    withExtendedLifetime(controller) {
        for action in WindowAction.allCases { press(action) }
    }
    // Every press reached the controller and looked for a window to move.
    #expect(windows.lookups == WindowAction.allCases.count)
}
