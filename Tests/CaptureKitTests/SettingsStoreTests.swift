import Foundation
import Testing
@testable import CaptureKit

@MainActor
final class SettingsStoreTests {
    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suite)!
    }

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    @Test func emptySuiteGivesDefaults() {
        #expect(SettingsStore(defaults: defaults).settings == CaptureSettings())
    }

    @Test func updatePersists() {
        let store = SettingsStore(defaults: defaults)
        store.update {
            $0.corners[.topLeft] = nil
            $0.corners[.topRight] = .copy
            $0.closesAfterExport = false
            $0.hideDelay = .never
            $0.timeoutAction = .saveAndCopy
        }
        #expect(defaults.string(forKey: "previewCornerTopLeft") == "none")
        #expect(defaults.string(forKey: "previewCornerTopRight") == "copy")
        #expect(defaults.object(forKey: "previewCloseAfterExport") as? Bool == false)
        #expect(defaults.integer(forKey: "previewHideAfter") == -1)
        #expect(defaults.string(forKey: "previewTimeoutAction") == "saveAndCopy")
        #expect(SettingsStore(defaults: defaults).settings == store.settings)
    }

    @Test func writesOnlyChangedKeys() {
        SettingsStore(defaults: defaults).update { $0.hideDelay = .immediately }
        #expect(defaults.object(forKey: "previewHideAfter") as? Int == 0)
        #expect(defaults.object(forKey: "previewCornerTopLeft") == nil)
        #expect(defaults.object(forKey: "previewCloseAfterExport") == nil)
        #expect(defaults.object(forKey: "previewTimeoutAction") == nil)
    }

    @Test func unreadableValuesGiveDefaults() {
        defaults.set("explode", forKey: "previewCornerTopLeft")
        defaults.set(3, forKey: "previewCornerBottomRight")
        defaults.set("maybe", forKey: "previewCloseAfterExport")
        defaults.set("soon", forKey: "previewHideAfter")
        defaults.set("", forKey: "previewTimeoutAction")
        #expect(SettingsStore(defaults: defaults).settings == CaptureSettings())
    }

    @Test func observerFiresOncePerChange() {
        let store = SettingsStore(defaults: defaults)
        var received: [CaptureSettings] = []
        let observation = store.observe { received.append($0) }
        store.update { $0.timeoutAction = .copy }
        #expect(received == [store.settings])
        store.update { $0.timeoutAction = .copy }
        #expect(received.count == 1)
        observation.cancel()
        store.update { $0.timeoutAction = .discard }
        #expect(received.count == 1)
    }

    @Test func observerCancelledDuringDeliveryIsSkipped() {
        let store = SettingsStore(defaults: defaults)
        var second: SettingsObservation?
        var secondFired = false
        let first = store.observe { _ in second?.cancel() }
        second = store.observe { _ in secondFired = true }
        store.update { $0.hideDelay = .never }
        #expect(!secondFired)
        first.cancel()
    }
}
