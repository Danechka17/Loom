#if os(Linux) && DEBUG
import Foundation
@testable import LoomTools
import XCTest

final class LiveSourceEventsTests: XCTestCase {
    func testAnEditAndANewFolderAreReportedWithTheirPaths() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("loom-source-events-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("packages/Demo/Sources/Demo/Loom")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let screen = directory.appendingPathComponent("screen.loom")
        try Data("Text(\"checkout\")".utf8).write(to: screen)
        let queue = DispatchQueue(label: "events")
        var reported: XCTestExpectation?
        var wanted = ""
        let events = LoomSourceEvents([root.appendingPathComponent("packages").path], on: queue) { paths, _ in
            if paths.contains(wanted) { reported?.fulfill() }
        }
        XCTAssertNotNil(events)
        for file in [screen, directory.appendingPathComponent("more"), directory.appendingPathComponent("more/next.loom")] {
            reported = expectation(description: file.lastPathComponent)
            wanted = file.path
            if file.pathExtension.isEmpty { try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false) } else { try Data("Text(\"changed\")".utf8).write(to: file) }
            wait(for: [reported!], timeout: 5)
            Thread.sleep(forTimeInterval: 0.2)
        }
    }
}
#endif
