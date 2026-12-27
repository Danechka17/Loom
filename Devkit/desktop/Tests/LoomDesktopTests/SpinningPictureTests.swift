@testable import LoomRenderer
import LoomCompiler
import LoomCore
import XCTest

final class SpinningPictureTests: XCTestCase {
    private let frame = 1.0 / 60
    private let size = CGSize(width: 100, height: 100)

    private func hand(_ extra: String = "", at x: Int = 40) -> String {
        "Image(\"\").background(\"#ff3b30\").frame(width: 20, height: 60).offset(x: \(x), y: 10).anchor(x: 0.5, y: 0.5).keyframes(rotation: [0, 360], times: [0, 1], duration: 2, repeat: true, curve: \"linear\"\(extra))"
    }

    private func stage(_ content: String...) throws -> PaintStage {
        try PaintStage("state on = true\nZStack(alignment: .topLeading) { \(content.joined(separator: "; ")) }.frame(width: 100, height: 100)", size)
    }

    private func newest() -> ((Double) -> Double?)? { RenderWindows.parts.values.first?.max { $0.key < $1.key }?.value }

    func testTheHostTurnsAPictureWithoutTheScreen() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let stage = try stage(hand()), bare = try self.stage()
        _ = try stage.shot(0, 0.5)
        XCTAssertEqual([stage.painter.wake, stage.painter.paced], [nil, nil])
        let step = try XCTUnwrap(newest())
        let turned = try paintedData(size) { _ in
            bare.frame(0)
            XCTAssertEqual(step(0.25), self.frame)
        }
        XCTAssertEqual(turned, try self.stage(hand()).shot(0, 0.75))
    }

    func testAStepShowsWhatAFullFrameShows() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let stage = try stage(hand(", since: 0.2")), bare = try self.stage()
        _ = try stage.shot(0, 0.5)
        let step = try XCTUnwrap(newest())
        for later in [0.01, 0.4, 0.9, 1.5, 7.3] {
            let turned = try paintedData(size) { _ in
                bare.frame(0)
                XCTAssertEqual(step(later), self.frame)
            }
            XCTAssertEqual(turned, try self.stage(hand(", since: 0.2")).shot(0, 0.5 + later), "\(later)")
        }
    }

    func testAPictureThatTurnsForEverAsksNoFrame() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        for time in [0.5, 0.7, 3] {
            let stage = try stage(hand())
            _ = try stage.shot(0, time)
            XCTAssertEqual([stage.painter.wake, stage.painter.paced], [nil, nil], "\(time)")
        }
    }

    func testAPictureThatAlsoFadesIsDrawnByTheScreen() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let faded = "Image(\"\").background(\"#ff3b30\").frame(width: 20, height: 60).anchor(x: 0.5, y: 0.5).keyframes(rotation: [0, 360], opacity: [1, 0.5], duration: 2, repeat: true, curve: \"linear\")"
        let stage = try stage(faded)
        _ = try stage.shot(0, 0.5)
        XCTAssertEqual(stage.painter.wake, frame)
        XCTAssertTrue(RenderWindows.parts.isEmpty)
    }

    func testAPictureThatTurnsOutOfSightAsksNothing() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let stage = try stage(hand(at: 900))
        _ = try stage.shot(0, 0.5)
        XCTAssertEqual([stage.painter.wake, stage.painter.paced], [nil, nil])
        XCTAssertNil(newest())
    }

    func testReducedMotionKeepsThePictureStill() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let stage = try stage(hand())
        stage.painter.reducesMotion = true
        _ = try stage.shot(0, 0.5)
        XCTAssertEqual([stage.painter.wake, stage.painter.paced], [nil, nil])
        XCTAssertNil(newest())
    }

    func testNothingTurnsOnceThePictureIsGone() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let stage = try PaintStage("state on = true\nZStack(alignment: .topLeading) { if on { \(hand()) } }.frame(width: 100, height: 100)", size)
        _ = try stage.shot(0, 0.5)
        XCTAssertNotNil(newest())
        RenderWindows.parts = [:]
        stage.set("on", .bool(false))
        _ = try stage.shot(0.7)
        XCTAssertEqual([stage.painter.wake, stage.painter.paced], [nil, nil])
        XCTAssertNil(newest())
    }
}
