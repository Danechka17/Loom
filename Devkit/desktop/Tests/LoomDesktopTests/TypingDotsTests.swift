@testable import LoomRenderer
import LoomCompiler
import LoomCore
import XCTest

final class TypingDotsTests: XCTestCase {
    private let frame = 1.0 / 60
    private let size = CGSize(width: 60, height: 40)

    private func dots(_ keyframes: String = "opacity: [0.3, 1, 0.3], scale: [0.8, 1.2, 0.8], duration: 0.9, repeat: true", wrapper: String = "ZStack(alignment: .topLeading) { %@ }") -> String {
        let row = "HStack(spacing: 4) { for i in range(3) key i { Circle().fill(\"#ff0000\").frame(width: 12, height: 12).keyframes(\(keyframes), phase: \"global\", offset: i * 0.15) } }.padding(14)"
        return wrapper.replacingOccurrences(of: "%@", with: row)
    }

    private func stage(_ source: String, retains: Bool = true, clear: Bool = false) throws -> PaintStage {
        let stage = try PaintStage(source + ".frame(width: 60, height: 40)", size, paper: clear ? Ink(0, 0, 0, 0) : nil)
        stage.painter.isActive = { true }
        stage.painter.retainsLoops = retains
        return stage
    }

    private func left(_ stage: PaintStage) throws -> Double? {
        _ = try stage.shot(0, 0)
        return stage.painter.wake ?? stage.painter.paced
    }

    private func steps() -> [(Double) -> Double?] {
        RenderWindows.parts.values.flatMap { $0 }.sorted { $0.key < $1.key }.map(\.value)
    }

    func testDotsThatTheHostPlaysLookAsTheyDidWhenTheScreenDrewThem() throws {
        for time in [0.0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.9, 1.3, 2.05] {
            XCTAssertEqual(try stage(dots()).shot(0, time), try stage(dots(), retains: false).shot(0, time), "\(time)")
        }
    }

    func testDotsThatMoveAndFadeLookAsTheyDidToo() throws {
        let moving = "opacity: [0.3, 1, 0.3], y: [0, -4, 0], x: [0, 2, 0], duration: 0.7, repeat: true"
        for time in [0.0, 0.2, 0.45, 0.6, 1.1] {
            XCTAssertEqual(try stage(dots(moving)).shot(0, time), try stage(dots(moving), retains: false).shot(0, time), "\(time)")
        }
    }

    func testDotsInAFadedViewLookAsTheyDidToo() throws {
        let wrapper = "ZStack(alignment: .topLeading) { %@ }.opacity(0.6)"
        for time in [0.0, 0.3, 0.6, 1.1] {
            XCTAssertEqual(try stage(dots(wrapper: wrapper)).shot(0, time), try stage(dots(wrapper: wrapper), retains: false).shot(0, time), "\(time)")
        }
    }

    func testAStepOfTheHostShowsTheDotsOfItsTime() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let stage = try stage(dots(), clear: true)
        _ = try stage.shot(0, 0.2)
        let played = steps().suffix(3)
        XCTAssertEqual(played.count, 3)
        for later in [0.05, 0.3, 0.7, 1.4] {
            let shown = try paintedData(size) { _ in played.forEach { XCTAssertEqual($0(later), self.frame) } }
            XCTAssertEqual(shown, try self.stage(dots(), retains: false, clear: true).shot(0, 0.2 + later), "\(later)")
        }
    }

    func testAStepAsksToComeBackWhenTheMotionRests() throws {
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        let shine = try stage("Rect().fill(\"#ff0000\").frame(width: 12, height: 12).keyframes(x: [0, 40, 40], times: [0, 0.35, 1], duration: 2, curve: \"linear\", repeat: true)")
        _ = try shine.shot(0, 0)
        let rest = try XCTUnwrap(steps().last)
        for (later, wait) in [(0.5, frame), (0.75, 1.25), (1.9, 0.1), (3, 1)] {
            XCTAssertEqual(try XCTUnwrap(rest(later)), wait, accuracy: 1e-9, "\(later)")
        }
    }

    func testTheScreenAsksForNoFrameWhileTheHostPlaysTheDots() throws {
        XCTAssertNil(try left(try stage(dots())))
        XCTAssertEqual(try left(try stage(dots(), retains: false)), frame)
    }

    func testDotsThatOtherMotionTouchesAreDrawnByTheScreen() throws {
        let wrapper = "ZStack(alignment: .topLeading) { %@ }.keyframes(opacity: [0.5, 1], duration: 1, repeat: true)"
        XCTAssertEqual(try left(try stage(dots(wrapper: wrapper))), frame)
    }

    func testMotionThatChangesMoreThanPlaceScaleAndOpacityIsDrawnByTheScreen() throws {
        XCTAssertEqual(try left(try stage(dots("opacity: [0.3, 1, 0.3], rotation: [0, 90, 0], duration: 0.9, repeat: true"))), frame)
        XCTAssertEqual(try left(try stage(dots("opacity: [0.3, 1, 0.3], blur: [0, 2, 0], duration: 0.9, repeat: true"))), frame)
    }

    func testDotsAskForNothingWhileTheyAreOutOfSight() throws {
        let hidden = try stage(dots().replacingOccurrences(of: ".padding(14)", with: ".padding(14).offset(y: 400)"))
        XCTAssertNil(try left(hidden))
    }

    func testReducedMotionDrawsTheSameDots() throws {
        let still = try stage(dots()), held = try stage(dots(), retains: false)
        still.painter.reducesMotion = true
        held.painter.reducesMotion = true
        XCTAssertEqual(try still.shot(0, 0.4), try held.shot(0, 0.4))
    }

    func testOnlyTheLatestPartsStayInTheWindow() {
        let window: UInt32 = 90_001
        hold(RenderWindows.parts, [:]) { RenderWindows.parts = $0 }
        for part in 1...5000 { RenderWindows.keep({ _ in nil }, as: UInt32(part), in: window) }
        let kept = RenderWindows.parts[window] ?? [:]
        XCTAssertLessThanOrEqual(kept.count, 2049)
        XCTAssertNotNil(kept[5000])
        XCTAssertNil(kept[1])
    }
}
