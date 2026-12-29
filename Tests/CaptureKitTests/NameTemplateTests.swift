import Foundation
import Testing
@testable import CaptureKit

struct NameTemplateTests {
    private let date = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 28, hour: 14, minute: 30, second: 5).date!

    private func values(app: String? = "Safari") -> NameValues {
        NameValues(date: date, app: app, pixelSize: CGSize(width: 1200, height: 800))
    }

    private func name(_ template: String, app: String? = "Safari") -> String {
        NameTemplate(template).path(for: values(app: app), counter: 7).joined(separator: "/")
    }

    @Test func theDefaultGivesTheOriginalNames() {
        #expect(NameTemplate.default.path(for: values(), counter: 1) == ["Capture 2026-12-28 at 14.30.05"])
    }

    @Test func partsRoundTrip() {
        let parts: [NameTemplate.Part] = [.token(.app), .text(" / {odd} {"), .token(.date), .token(.counter), .text("}")]
        let template = NameTemplate(parts: parts)
        #expect(template.text == "{app} / {odd} {{date}{counter}}")
        #expect(template.parts == parts)
        #expect(template.uses(.counter) && !template.uses(.size))
        #expect(NameTemplate("").parts.isEmpty)
    }

    @Test func tokens() {
        #expect(name("{app}/{date} {time} {size} {counter}") == "Safari/2026-12-28 14.30.05 1200x800 007")
        #expect(NameTemplate("{app}/{date} {counter}").example(as: .jpeg, date: date) == "Safari/2026-12-28 001.jpg")
    }

    @Test(arguments: [
        ("AC/DC", "AC-DC"), ("../../etc", "-..-etc"), ("..", "Desktop"), ("/", "-"), (".hidden", "hidden"), ("a:b\u{0}\n", "a-b"), ("", "Desktop"),
    ])
    func anAppNameNeverMakesFolders(app: String, expected: String) {
        #expect(name("{app}", app: app) == expected)
        #expect(name("x/{app}/y", app: app) == "x/\(expected)/y")
    }

    @Test func aMissingAppHasAName() {
        #expect(name("{app}", app: nil) == "Desktop")
    }

    @Test(arguments: [
        ("../../a", "a"), ("/etc/a", "etc/a"), ("a/../../b", "a/b"), ("a/ .. /./b", "a/b"), ("a//b", "a/b"), (" a / b ", "a/b"), ("~/a", "~/a"),
    ])
    func aTemplateStaysInItsFolder(template: String, expected: String) {
        #expect(name(template) == expected)
    }

    @Test(arguments: ["", "  ", "/", "..", "...", "\n"])
    func anEmptyNameBecomesTheDefault(template: String) {
        #expect(name(template) == "Capture 2026-12-28 at 14.30.05")
        #expect(name("Shots/" + template) == "Shots/Capture 2026-12-28 at 14.30.05")
    }

    @Test func longNamesFitAFileName() {
        let long = name(String(repeating: "é👩‍👩‍👧", count: 200) + "{counter}")
        #expect(long.utf8.count <= 220 && long.hasPrefix("é👩‍👩‍👧"))
    }

    @Test func combiningMarksDoNotHideASeparator() {
        #expect(name("{app}", app: "a/\u{338}b:\u{338}c").unicodeScalars.elementsEqual("a-\u{338}b-\u{338}c".unicodeScalars))
        let path = NameTemplate("../\u{338}../\u{338}../a").path(for: values(), counter: 1)
        #expect(path.count == 3 && path.allSatisfy { !$0.utf8.contains(UInt8(ascii: "/")) && $0 != ".." })
    }

    @Test func theExampleFollowsTheScale() {
        #expect(NameTemplate("{size}").example(as: .png) == "2560x1600.png")
        #expect(NameTemplate("{size}").example(as: .png, scale: .standard) == "1280x800.png")
    }
}
