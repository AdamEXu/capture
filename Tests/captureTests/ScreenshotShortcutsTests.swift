import Testing
@testable import capture

@MainActor
struct ScreenshotShortcutsTests {
    @Test func coversTheSystemScreenshotShortcuts() {
        #expect(ScreenshotShortcuts.all.map(\.id) == [28, 29, 30, 31, 184])
        #expect(ScreenshotShortcuts.all.map(\.keys) == ["⇧⌘3", "⌃⇧⌘3", "⇧⌘4", "⌃⇧⌘4", "⇧⌘5"])
    }
}
