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
            $0.timeoutAction = CustomAction.saveAndCopy.actionID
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
        #expect(defaults.object(forKey: "customActions") == nil)
    }

    @Test func unreadableValuesGiveDefaults() {
        defaults.set(["save"], forKey: "previewCornerTopLeft")
        defaults.set(3, forKey: "previewCornerBottomRight")
        defaults.set("maybe", forKey: "previewCloseAfterExport")
        defaults.set("soon", forKey: "previewHideAfter")
        defaults.set("", forKey: "previewTimeoutAction")
        defaults.set("all of them", forKey: "customActions")
        #expect(SettingsStore(defaults: defaults).settings == CaptureSettings())
    }

    @Test func aReferenceToAMissingActionCountsAsDeleted() {
        defaults.set("gone", forKey: "previewCornerTopLeft")
        defaults.set("gone", forKey: "previewTimeoutAction")
        let settings = SettingsStore(defaults: defaults).settings
        #expect(settings.corners == CornerActions(topLeft: nil))
        #expect(settings.timeoutAction == .save)
    }

    @Test func theOldSaveAndCopyChoiceBecomesTheSeededAction() throws {
        defaults.set("saveAndCopy", forKey: "previewTimeoutAction")
        let settings = SettingsStore(defaults: defaults).settings
        #expect(settings.customActions == [.saveAndCopy])
        #expect(settings.timeoutAction == CustomAction.saveAndCopy.actionID)
        #expect(settings.resolvedTimeoutAction.exports == [.save, .copy])
    }

    @Test func customActionsPersistInOrder() {
        let store = SettingsStore(defaults: defaults)
        let cut = CustomAction(name: "Cut", symbolName: "scissors", copies: true, discards: true)
        store.update {
            $0.customActions.insert(cut, at: 0)
            $0.customActions[1].name = ""
            $0.customActions[1].copies = false
            $0.corners[.topRight] = cut.actionID
        }
        let reopened = SettingsStore(defaults: defaults).settings
        #expect(reopened == store.settings)
        #expect(reopened.customActions.first == cut && reopened.corners.topRight == cut.actionID)
    }

    @Test func deletingAnActionClearsItsUsesAndItStaysDeleted() {
        let store = SettingsStore(defaults: defaults)
        let id = CustomAction.saveAndCopy.actionID
        store.update {
            $0.corners = CornerActions(topLeft: id, topRight: .copy, bottomLeft: id, bottomRight: nil)
            $0.timeoutAction = id
        }
        var received: [CaptureSettings] = []
        let observation = store.observe { received.append($0) }
        store.update { $0.customActions.removeAll() }
        #expect(received.count == 1)
        for settings in [store.settings, received[0], SettingsStore(defaults: defaults).settings] {
            #expect(settings.customActions.isEmpty && settings.timeoutAction == .save)
            #expect(settings.corners == CornerActions(topLeft: nil, topRight: .copy, bottomLeft: nil, bottomRight: nil))
        }
        observation.cancel()
    }

    @Test func damagedCustomActionsAreSkippedOrFilledIn() {
        let stored: [Any] = [
            7, ["name": "No id"], ["id": "", "name": "Blank id"], ["id": "discard", "name": "Taken id", "save": true],
            ["id": "none"], ["id": "a", "name": 3, "symbol": 4, "save": "yes", "copy": true],
            ["id": "a", "name": "Twin"], ["id": "b", "name": "Fine", "symbol": "star", "discard": true, "extra": 1],
        ]
        defaults.set(stored, forKey: "customActions")
        defaults.set("b", forKey: "previewTimeoutAction")
        let settings = SettingsStore(defaults: defaults).settings
        #expect(settings.customActions == [
            CustomAction(id: "a", name: "", copies: true),
            CustomAction(id: "b", name: "Fine", symbolName: "star", discards: true),
        ])
        #expect(settings.timeoutAction == .custom("b"))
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
