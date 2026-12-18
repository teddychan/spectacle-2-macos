import Testing
import Foundation
@testable import Spectacle2

// The General pane's switches and gap stepper write through SettingsModel. Each test gets its own
// UserDefaults suite, never the app's, removed afterwards, and a stub in place of the login item,
// so a test run never registers the test runner to launch at login.

/// Every value the model asked the login item to take.
private final class LoginItemCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Bool] = []
    var values: [Bool] { lock.withLock { stored } }
    func record(_ enabled: Bool) { lock.withLock { stored.append(enabled) } }
}

@MainActor
private func withSuite(_ name: String, _ body: (String) throws -> Void) rethrows {
    let suiteName = "com.dragonapp.spectacle-2.tests.settings.\(name).\(UUID().uuidString)"
    UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
    try body(suiteName)
}

@MainActor
private func model(_ suiteName: String, _ calls: LoginItemCalls = LoginItemCalls()) -> SettingsModel {
    SettingsModel(suiteName: suiteName, setLoginItem: { calls.record($0) })
}

@MainActor
@Test func aFreshSuiteGivesTheDefaultSettings() {
    withSuite("defaults") { suite in
        let settings = model(suite)
        #expect(settings.launchAtLogin == false)
        #expect(settings.showInMenuBar == true)
        #expect(settings.gapSize == 0)
        #expect(settings.skipGapTopEdge == false)
        #expect(settings.dragSnapEnabled == true)
    }
}

@MainActor
@Test func everyGeneralSettingPersistsToTheNextLaunch() throws {
    try withSuite("persist") { suite in
        let first = model(suite)
        first.launchAtLogin = true
        first.showInMenuBar = false
        first.gapSize = 10
        first.skipGapTopEdge = true
        first.dragSnapEnabled = false

        let relaunched = model(suite)
        #expect(relaunched.launchAtLogin == true)
        #expect(relaunched.showInMenuBar == false)
        #expect(relaunched.gapSize == 10)
        #expect(relaunched.skipGapTopEdge == true)
        #expect(relaunched.dragSnapEnabled == false)

        // What `defaults read` shows: one JSON blob under settings.v1.
        let data = try #require(UserDefaults(suiteName: suite)?.data(forKey: "settings.v1"))
        let stored = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(stored.dragSnapEnabled == false)
        #expect(stored.gapSize == 10)
    }
}

@MainActor
@Test func turningASwitchOffAndBackOnLeavesItOn() {
    withSuite("roundTrip") { suite in
        let settings = model(suite)
        settings.dragSnapEnabled = false
        settings.dragSnapEnabled = true
        #expect(model(suite).dragSnapEnabled == true)
    }
}

@MainActor
@Test func gapSizeIsKeptBetweenZeroAndAHundred() {
    withSuite("gapClamp") { suite in
        let settings = model(suite)
        settings.gapSize = -4
        #expect(settings.gapSize == 0)
        settings.gapSize = 250
        #expect(settings.gapSize == 100)
        #expect(model(suite).gapSize == 100)
    }
}

@MainActor
@Test func menuBarAndDragSnapChangesReachTheirOwners() {
    withSuite("hooks") { suite in
        let settings = model(suite)
        var menuBar: [Bool] = []
        var dragSnap: [Bool] = []
        settings.onShowInMenuBarChange = { menuBar.append($0) }
        settings.onDragSnapEnabledChange = { dragSnap.append($0) }

        settings.showInMenuBar = false
        settings.dragSnapEnabled = false
        settings.showInMenuBar = true

        #expect(menuBar == [false, true])
        #expect(dragSnap == [false])
    }
}

@MainActor
@Test func launchAtLoginRegistersAndUnregistersTheLoginItem() {
    withSuite("loginItem") { suite in
        let calls = LoginItemCalls()
        let settings = model(suite, calls)
        settings.launchAtLogin = true
        settings.launchAtLogin = false
        #expect(calls.values == [true, false])
    }
}

@MainActor
@Test func launchReconcilesTheLoginItemWithTheSavedSetting() async {
    let suiteName = "com.dragonapp.spectacle-2.tests.settings.reconcile.\(UUID().uuidString)"
    UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
    model(suiteName).launchAtLogin = true

    let calls = LoginItemCalls()
    _ = model(suiteName, calls)
    #expect(calls.values.isEmpty)           // off the launch path
    await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    #expect(calls.values == [true])
}
