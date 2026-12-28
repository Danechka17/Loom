import Foundation
import LoomCompiler
@testable import LoomCore
import XCTest

final class RowPinPlanTests: XCTestCase {
    private func rows(_ heights: [CGFloat], origin: CGFloat = 0, keys: [Int]? = nil) -> LoomPinRows {
        var offsets: [CGFloat] = [], y: CGFloat = 0
        for height in heights {
            offsets.append(y)
            y += height
        }
        let keys = keys ?? Array(heights.indices)
        let indices = Dictionary(uniqueKeysWithValues: keys.enumerated().map { (Value.int($1), $0) })
        return LoomPinRows(offsets: offsets, heights: heights, origin: origin, indices: indices)
    }

    private func spec(_ fields: [String: Value]) throws -> LoomRowPinSpec {
        try XCTUnwrap(LoomRowPinSpec(.record(LoomRecord(fields))))
    }

    private func scrollView(_ scroll: Element, _ offset: CGFloat, content: CGFloat, list: LoomPinRows) -> LoomRowPinScrollView {
        scroll.scrollOffset.y = offset
        scroll.contentSize = CGSize(width: 200, height: content)
        return LoomRowPinScrollView(scroll: scroll, rows: list)
    }

    private func place(_ plan: LoomRowPinPlan, _ item: LoomRowPinPlan.Item, _ offset: CGFloat, scale: CGFloat, glide: [CGFloat] = []) -> LoomRowPinPlan.Placement {
        plan.placement(item, at: offset, scale: scale, heldAlong: [offset] + glide.map { offset + $0 }, awayAt: offset)
    }

    func testPlacementAlongAPathHoldsAwayAtItsEnd() throws {
        let pin = try spec(["from": .int(1), "to": .int(2), "line": .double(0.3)])
        let plan = LoomRowPinPlan([(pin, 10)], rows: rows([20.3, 20, 100, 45, 45]), viewport: 80)
        let item = try XCTUnwrap(plan.items[0])
        XCTAssertEqual(plan.placement(item, at: 0, scale: 2, heldAlong: [0, 70], awayAt: 0).heldAway, false)
        XCTAssertEqual(plan.placement(item, at: 0, scale: 2, heldAlong: [0, 70], awayAt: 70).heldAway, true)
        XCTAssertNil(plan.placement(item, at: 0, scale: 2, heldAlong: [0], awayAt: 0).heldAway)
        XCTAssertEqual(plan.shift(place(plan, item, 0, scale: 2), origin: 100, own: 7, rowTop: 3), place(plan, item, 0, scale: 2).shift + 90)
    }

    func testHeldChangesAreSortedRemovedFirstAndRememberedWithoutAHandler() throws {
        var state = LoomRowPinHeldState()
        XCTAssertEqual(state.update(["b": false, "a": true]).map { "\($0.id) \($0.held) \($0.away)" }, ["a true true", "b true false"])
        XCTAssertEqual(state.update(["b": false, "a": true]), [])
        XCTAssertEqual(state.update(["a": false]).map { "\($0.id) \($0.held) \($0.away)" }, ["b false false", "a true false"])
        let document = try LoomCompiler.compile("""
        state log = []
        on rowPinHeld(id, held, away) { log = log + ["\\(id) \\(held) \\(away)"] }
        Rect()
        """)
        let runtime = LoomRuntime(document: document, trust: .app)
        var reported = LoomRowPinHeldState()
        XCTAssertTrue(LoomRowPinHeldState.report(reported.update(["z": false, "a": true]), to: runtime))
        XCTAssertEqual(runtime.value(of: "log")?.asList?.compactMap(\.asString), ["a true true", "z true false"])
        XCTAssertTrue(LoomRowPinHeldState.report(reported.update(["a": false]), to: runtime))
        XCTAssertEqual(runtime.value(of: "log")?.asList?.compactMap(\.asString), ["a true true", "z true false", "z false false", "a true false"])
        XCTAssertFalse(LoomRowPinHeldState.report(reported.update(["a": false]), to: runtime))
        let plain = LoomRuntime(document: try LoomCompiler.compile("Rect()"), trust: .app)
        var silent = LoomRowPinHeldState()
        XCTAssertFalse(LoomRowPinHeldState.report(silent.update(["a": true]), to: plain))
        XCTAssertEqual(silent.update(["a": true]), [])
        XCTAssertEqual(silent.update([:]).map(\.id), ["a"])
    }

    func testScrollStateCountsOnlyReaderMovementAndRestsOnce() throws {
        let scroll = Element(node: 0, kind: .scroll, scope: .empty)
        scroll.frame = CGRect(x: 0, y: 0, width: 200, height: 300)
        let base = rows([CGFloat](repeating: 50, count: 40))
        let prepended = rows([CGFloat](repeating: 50, count: 41), keys: [-1] + Array(0 ..< 40))
        var moving = LoomRowPinScrollState()
        XCTAssertNil(moving.moved(to: scrollView(scroll, 0, content: 2000, list: base), handler: true, at: 0))
        XCTAssertEqual(moving.moved(to: scrollView(scroll, 50, content: 2000, list: base), handler: true, at: 0)?.starts, true)
        XCTAssertEqual(moving.moved(to: scrollView(scroll, 90, content: 2000, list: base), handler: true, at: 1)?.starts, false)
        XCTAssertTrue(moving.moving)
        XCTAssertEqual(try XCTUnwrap(moving.restDelay(at: 1.05)), 0.15, accuracy: 0.0001)
        XCTAssertNil(moving.restDelay(at: 1.2))
        XCTAssertTrue(moving.rested())
        XCTAssertFalse(moving.moving)
        XCTAssertFalse(moving.rested())
        var still = LoomRowPinScrollState()
        XCTAssertNil(still.moved(to: scrollView(scroll, 0, content: 2000, list: base), handler: true, at: 0))
        XCTAssertNil(still.moved(to: scrollView(scroll, 0, content: 2500, list: base), handler: true, at: 0))
        XCTAssertNil(still.moved(to: scrollView(scroll, 0, content: 2500, list: prepended), handler: true, at: 0))
        var sameDistance = LoomRowPinScrollState()
        XCTAssertNil(sameDistance.moved(to: scrollView(scroll, 0, content: 2000, list: base), handler: true, at: 0))
        XCTAssertNil(sameDistance.moved(to: scrollView(scroll, 50, content: 2050, list: base), handler: true, at: 0))
        var kept = LoomRowPinScrollState()
        XCTAssertNil(kept.moved(to: scrollView(scroll, 0, content: 2050, list: base), handler: true, at: 0))
        XCTAssertNil(kept.moved(to: scrollView(scroll, 50, content: 2050, list: prepended), handler: true, at: 0))
        XCTAssertEqual(kept.moved(to: scrollView(scroll, 80, content: 2050, list: base), handler: true, at: 0)?.starts, true)
        var silent = LoomRowPinScrollState()
        XCTAssertNil(silent.moved(to: scrollView(scroll, 0, content: 2000, list: base), handler: true, at: 0))
        XCTAssertNil(silent.moved(to: scrollView(scroll, 100, content: 2000, list: base), handler: false, at: 0))
        XCTAssertFalse(silent.moving)
        XCTAssertNil(silent.moved(to: scrollView(scroll, 100, content: 2000, list: base), handler: true, at: 0))
        XCTAssertEqual(silent.moved(to: scrollView(scroll, 150, content: 2000, list: base), handler: true, at: 0)?.starts, true)
        silent.reset()
        XCTAssertTrue(silent.moving)
        XCTAssertNil(silent.moved(to: scrollView(scroll, 200, content: 2000, list: base), handler: true, at: 0))
    }

    func testCollectFindsTheRootAndPinsBelowTransparentParents() throws {
        let root = Element(node: 0, kind: .zstack, scope: .empty)
        root.frame = CGRect(x: 0, y: 10, width: 200, height: 300)
        root.updateStyle { $0.rowPin = .record(LoomRecord(["from": .int(0), "id": .string("root")])) }
        let group = Element(node: 1, kind: .group, scope: .empty)
        group.frame = CGRect(x: 0, y: 40, width: 200, height: 300)
        group.parent = root
        let stack = Element(node: 2, kind: .vstack, scope: .empty)
        stack.frame = CGRect(x: 0, y: 20, width: 200, height: 300)
        stack.parent = group
        let pin = Element(node: 3, kind: .rect, scope: .empty)
        pin.frame = CGRect(x: 0, y: 5, width: 30, height: 20)
        pin.parent = stack
        pin.updateStyle { $0.rowPin = .record(LoomRecord(["from": .int(1), "to": .int(2), "id": .string("pin")])) }
        let plain = Element(node: 4, kind: .rect, scope: .empty)
        plain.parent = stack
        stack.children = [pin, plain]
        group.children = [stack]
        root.children = [group]
        var entries: [LoomRowPinEntry] = [(element: pin, spec: try spec(["from": .int(9)]), top: 99)]
        LoomRowPinPlan.collect(in: root, into: &entries)
        XCTAssertEqual(entries.map { $0.spec.id }, ["root", "pin"])
        XCTAssertEqual(entries.map { $0.top }, [0, 30])
        XCTAssertTrue(entries[0].element === root)
        XCTAssertTrue(entries[1].element === pin)
    }

    func testRowCacheFindsListRowsKeysAndFollowsKeyChanges() throws {
        let document = try LoomCompiler.compile("""
        state rows = range(20)
        state salt = 0
        ScrollView { List(spacing: 0) { for row in rows key row + salt { Rect().frame(height: 50).fillWidth() }.rowHeight(50) } }.fillWidth().fillHeight()
        """)
        let session = LoomLayoutSession(document: document, measurer: FixedMeasurer(), trust: .app, visibleRowsOnly: true)
        let size = CGSize(width: 200, height: 300)
        let root = session.layout(in: size)
        let scroll = try XCTUnwrap(root.firstScrollDescendant)
        var cache = LoomRowPinRowCache()
        XCTAssertNil(cache.rows(of: Element(node: 0, kind: .scroll, scope: .empty), in: session.runtime))
        let first = try XCTUnwrap(cache.rows(of: scroll, in: session.runtime))
        XCTAssertEqual(first.offsets.count, 20)
        XCTAssertEqual(LoomRowPinState().list(scroll: scroll, in: session.runtime)?.rows.offsets, first.offsets)
        XCTAssertNil(LoomRowPinState().list(scroll: nil, in: session.runtime))
        XCTAssertEqual(first.heights, Array(repeating: CGFloat(50), count: 20))
        XCTAssertEqual(first.index(of: .int(7)), 7)
        XCTAssertEqual(first.offsets[7], 350)
        let items = (0 ..< 20).map { Value.int($0) }
        session.runtime.set("rows", .list([items[7]] + items.enumerated().filter { $0.offset != 7 }.map(\.element)))
        _ = session.layout(in: size)
        let swapped = try XCTUnwrap(cache.rows(of: scroll, in: session.runtime))
        XCTAssertEqual(swapped.index(of: .int(7)), 0)
        XCTAssertEqual(swapped.index(of: .int(0)), 1)
        XCTAssertEqual(swapped.offsets[0], 0)
        session.runtime.set("salt", .int(10))
        _ = session.layout(in: size)
        cache.reset()
        let salted = try XCTUnwrap(cache.rows(of: scroll, in: session.runtime))
        XCTAssertNil(salted.index(of: .int(0)))
        XCTAssertEqual(salted.index(of: .int(17)), 0)
        XCTAssertEqual(salted.index(of: .int(10)), 1)
        cache.reset()
        let kept = try XCTUnwrap(cache.rows(of: scroll, in: session.runtime))
        XCTAssertEqual(kept.index(of: .int(17)), 0)
        XCTAssertEqual(kept.index(of: .int(16)), 7)
        XCTAssertEqual(kept.offsets[7], 350)
    }

    func testRowPinTopSkipsTransparentParentsAndFirstScrollHonoursFits() throws {
        let root = Element(node: 0, kind: .zstack, scope: .empty)
        root.frame = CGRect(x: 0, y: 10, width: 100, height: 100)
        let stack = Element(node: 1, kind: .vstack, scope: .empty)
        stack.frame = CGRect(x: 0, y: 20, width: 100, height: 80)
        stack.parent = root
        let group = Element(node: 2, kind: .group, scope: .empty)
        group.frame = CGRect(x: 0, y: 33, width: 100, height: 80)
        group.parent = stack
        let conditional = Element(node: 3, kind: .conditional, scope: .empty)
        conditional.frame = CGRect(x: 0, y: 44, width: 100, height: 80)
        conditional.parent = group
        let leaf = Element(node: 4, kind: .rect, scope: .empty)
        leaf.frame = CGRect(x: 0, y: 7, width: 100, height: 10)
        leaf.parent = conditional
        XCTAssertEqual(leaf.rowPinTop, 30)
        let fits = Element(node: 5, kind: .fits, scope: .empty)
        let rect = Element(node: 6, kind: .rect, scope: .empty)
        let scroll = Element(node: 7, kind: .scroll, scope: .empty)
        rect.parent = fits
        scroll.parent = fits
        fits.children = [rect, scroll]
        fits.fitsChoice = 0
        XCTAssertNil(fits.firstScrollDescendant)
        fits.fitsChoice = 1
        XCTAssertTrue(fits.firstScrollDescendant === scroll)
    }

    func testReleaseFallsBackToOldRowsWhenThePinWasNotPlaced() throws {
        let pin = try spec(["from": .int(1), "to": .int(2)])
        let oldRows = rows([20, 30, 50])
        let plan = LoomRowPinPlan([(pin, 10)], rows: rows([20, 30, 60]), viewport: 100)
        let item = try XCTUnwrap(plan.items[0])
        let end = item.pin.placed(at: 30)
        let fromRows = try XCTUnwrap(end.release(from: nil, rows: oldRows, spec: pin, height: 10, viewport: 100, offset: 0, previousTop: nil, to: 0))
        let start = try XCTUnwrap(pin.pin(in: oldRows, height: 10, viewport: 100)?.placed(at: 0))
        let expected = try XCTUnwrap(end.release(from: start, previousTop: nil, to: 0))
        XCTAssertEqual(fromRows.progress, expected.progress)
        XCTAssertEqual(fromRows.values, expected.values)
        let known = LoomSpanPin(start: 50, end: 150, height: 10, line: 0)
        let fromKnown = try XCTUnwrap(end.release(from: known, rows: oldRows, spec: pin, height: 10, viewport: 100, offset: 0, previousTop: 12, to: 0))
        let expectedKnown = try XCTUnwrap(end.release(from: known, previousTop: 12, to: 0))
        XCTAssertEqual(fromKnown.progress, expectedKnown.progress)
        XCTAssertEqual(fromKnown.values, expectedKnown.values)
        XCTAssertNil(end.release(from: nil, rows: nil, spec: pin, height: 10, viewport: 100, offset: 0, previousTop: nil, to: 0))
    }

    func testRowPinStatePrunesRemovedPinsResetsScrollAndControlsHopsAndRelease() throws {
        let state = LoomRowPinState()
        let scroll = Element(node: 0, kind: .scroll, scope: .empty)
        scroll.frame = CGRect(x: 0, y: 0, width: 200, height: 300)
        scroll.contentSize = CGSize(width: 200, height: 2000)
        let list = rows([CGFloat](repeating: 50, count: 40))

        let root = Element(node: 1, kind: .zstack, scope: .empty)
        let leader0 = Element(node: 2, kind: .rect, scope: .empty)
        leader0.frame = CGRect(x: 0, y: 0, width: 200, height: 20)
        leader0.updateStyle { $0.rowPin = .record(LoomRecord(["id": .string("d0"), "from": .int(0), "to": .int(9), "line": .int(8)])) }
        let leader1 = Element(node: 3, kind: .rect, scope: .empty)
        leader1.frame = CGRect(x: 0, y: 0, width: 200, height: 20)
        leader1.updateStyle { $0.rowPin = .record(LoomRecord(["id": .string("d1"), "from": .int(10), "to": .int(19), "line": .int(8)])) }
        let topic = Element(node: 4, kind: .rect, scope: .empty)
        topic.frame = CGRect(x: 0, y: 0, width: 200, height: 20)
        topic.updateStyle { $0.rowPin = .record(LoomRecord(["id": .string("topic"), "from": .int(2), "until": .null, "line": .int(8), "level": .int(1)])) }
        for child in [leader0, leader1, topic] {
            child.parent = root
            root.children.append(child)
        }

        state.collect(in: root)
        scroll.scrollOffset.y = 440
        _ = state.place(scroll: scroll, rows: list, scale: 1, heldAlong: [440], awayAt: 440, allowHop: true)
        XCTAssertEqual(state.shift(for: topic, following: true), 28)
        XCTAssertNil(state.shift(for: topic, following: false))

        scroll.scrollOffset.y = 460
        var hops: [CGFloat] = []
        _ = state.place(scroll: scroll, rows: list, scale: 1, heldAlong: [460], awayAt: 460, allowHop: true) { _, step in
            if step.element === topic, let hop = step.hop { hops.append(hop) }
        }
        XCTAssertEqual(hops, [-32])

        scroll.scrollOffset.y = 440
        hops = []
        _ = state.place(scroll: scroll, rows: list, scale: 1, heldAlong: [440], awayAt: 440, allowHop: false) { _, step in
            if step.element === topic, let hop = step.hop { hops.append(hop) }
        }
        XCTAssertEqual(hops, [])

        state.hold(list: LoomRowPinList(scroll: scroll, rows: list))
        scroll.scrollOffset.y = 460
        _ = state.place(scroll: scroll, rows: list, scale: 1, heldAlong: [460], awayAt: 460, allowHop: true) { _, step in
            if step.element === topic, let hop = step.hop { hops.append(hop) }
        }
        XCTAssertEqual(hops, [])
        let released = state.release(duration: 1, canAnimate: true)
        XCTAssertTrue(released.contains { $0.element === topic && $0.values == [-32, 0] })
        XCTAssertNil(state.before)

        state.hold(list: LoomRowPinList(scroll: scroll, rows: list))
        XCTAssertEqual(state.release(duration: 1, canAnimate: false).count, 0)
        XCTAssertNil(state.before)

        state.hold(list: LoomRowPinList(scroll: scroll, rows: list))
        XCTAssertEqual(state.release(duration: 0, canAnimate: true).count, 0)
        XCTAssertNil(state.before)

        topic.updateStyle { $0.rowPin = .null }
        state.collect(in: root)
        XCTAssertNil(state.placed[ObjectIdentifier(topic)])

        _ = state.scrollState.moved(to: LoomRowPinScrollView(scroll: scroll, rows: list), handler: true, at: 0)
        state.resetSource()
        XCTAssertTrue(state.placed.isEmpty)
        scroll.scrollOffset.y = 500
        XCTAssertNil(state.scrollState.moved(to: LoomRowPinScrollView(scroll: scroll, rows: list), handler: true, at: 0))
    }

    func testPlacementSnapsTheRestingRowAndScrollSeparatelyUntilPinned() throws {
        let pin = try spec(["from": .int(1), "to": .int(2), "line": .double(0.3)])
        let plan = LoomRowPinPlan([(pin, 10)], rows: rows([20.3, 20, 100]), viewport: 80)
        let item = try XCTUnwrap(plan.items[0])
        let resting = place(plan, item, 0.1, scale: 2)
        XCTAssertEqual(resting.shift, 20.5)
        XCTAssertNil(resting.heldAway)
        let future = place(plan, item, 0.1, scale: 2, glide: [0, 30])
        XCTAssertEqual(future.heldAway, false)
        let pinned = place(plan, item, 30.3, scale: 2)
        XCTAssertEqual(pinned.shift, 0.5)
        XCTAssertEqual(pinned.heldAway, true)
        XCTAssertNil(place(plan, item, 150, scale: 2).heldAway)
    }

    func testStackedPlacementAndReleaseFollowTheActualLeader() throws {
        let first = try spec(["from": .int(0), "to": .int(2)])
        let next = try spec(["from": .int(1), "to": .int(2), "level": .int(1)])
        let plan = LoomRowPinPlan([(first, 30), (next, 24)], rows: rows([30, 24, 500]), viewport: 400)
        let item = try XCTUnwrap(plan.items[1])
        let placed = place(plan, item, 100, scale: 1)
        XCTAssertEqual(placed.leader, 0)
        XCTAssertEqual(placed.top, 130)
        XCTAssertEqual(placed.shift, 30)
        let rest = item.pin.placed(at: 100)
        let leaving = try XCTUnwrap(rest.release(from: rest, previousTop: placed.shift, to: 0))
        XCTAssertEqual(leaving.progress, [0, 1])
        XCTAssertEqual(leaving.values, [30, 0])
        let entering = try XCTUnwrap(rest.release(from: rest, previousTop: nil, to: 30))
        XCTAssertEqual(entering.values, [-30, 0])
        XCTAssertNil(rest.release(from: rest, previousTop: 0.25, to: 0))
    }

    func testUnstackedReleaseKeepsIntermediateCrossings() throws {
        let start = LoomSpanPin(start: 20, end: 100, height: 10, line: 0)
        let end = start.placed(at: 40)
        let move = try XCTUnwrap(end.release(from: start, previousTop: nil, to: 0))
        XCTAssertEqual(move.progress, [0, 0.5, 1])
        XCTAssertEqual(move.values, [20, 0, 0])
    }

    func testASpecNeedsAFirstRowAndSpansOneRowWithoutALastOne() throws {
        XCTAssertNil(LoomRowPinSpec(.null))
        XCTAssertNil(LoomRowPinSpec(.record(["to": .int(3)])))
        let one = try spec(["from": .int(2)])
        XCTAssertEqual(one.reach, .row(.int(2)))
        XCTAssertEqual(one.edge, .top)
        let pin = try XCTUnwrap(one.pin(in: rows([10, 20, 30, 40], origin: 5), height: 8, viewport: 100))
        XCTAssertEqual(pin, LoomSpanPin(start: 35, end: 65, height: 8, line: 0))
        XCTAssertNil(try spec(["from": .int(9)]).pin(in: rows([10]), height: 8, viewport: 100))
    }

    func testASectionEndsWhereTheNextOneBeginsOrWithTheList() throws {
        let list = rows([10, 20, 30, 40], origin: 5)
        XCTAssertEqual(try spec(["from": .int(0), "until": .int(2)]).pin(in: list, height: 8, viewport: 100)?.end, 35)
        XCTAssertEqual(try spec(["from": .int(2), "until": .null]).pin(in: list, height: 8, viewport: 100)?.end, 105)
        XCTAssertNil(try spec(["from": .int(2), "until": .int(1)]).pin(in: list, height: 8, viewport: 100))
        XCTAssertNil(try spec(["from": .int(2), "until": .int(7)]).pin(in: list, height: 8, viewport: 100))
        XCTAssertNil(try spec(["from": .int(2), "to": .int(1)]).pin(in: list, height: 8, viewport: 100))
    }

    func testABottomPinHoldsAboveTheViewportBottomInsideItsInsets() throws {
        let photo = try spec(["from": .int(1), "to": .int(3), "edge": .string("bottom"), "line": .double(12), "top": .double(3), "bottom": .double(7)])
        let pin = try XCTUnwrap(photo.pin(in: rows([100, 50, 50, 50, 100]), height: 36, viewport: 200))
        XCTAssertEqual(pin, LoomSpanPin(start: 103, end: 243, height: 36, line: 152))
        XCTAssertEqual(pin.top(at: 0), 152)
        XCTAssertEqual(pin.top(at: 100), 207)
        XCTAssertEqual(pin.top(at: -100), 103)
    }

    func testALowerLevelLeadsAndIsHeldOnlyWhileItIsAwayFromItsRow() throws {
        let list = rows([30, 24, 500])
        let date = try spec(["from": .int(0), "to": .int(2)])
        let topic = try spec(["from": .int(1), "to": .int(2), "level": .int(1)])
        let photo = try spec(["from": .int(0), "to": .int(1), "edge": .string("bottom"), "line": .double(12)])
        let plan = LoomRowPinPlan([(date, 30), (topic, 24), (photo, 36)], rows: list, viewport: 400)
        let items = try plan.items.map { try XCTUnwrap($0) }
        XCTAssertEqual(items[1].leaders, [0])
        XCTAssertEqual(items.prefix(2).map { plan.isHeld($0, at: 0) }, [false, false])
        XCTAssertEqual(plan.top(items[1], at: 0), 30)
        XCTAssertEqual(items.prefix(2).map { plan.top($0, at: 100) - 100 }, [0, 30])
        XCTAssertEqual(items.prefix(2).map { plan.isHeld($0, at: 100) }, [true, true])
    }

    func testAGlideFollowsTheHeldTopAtEverySample() throws {
        let list = rows([30, 400, 30, 400, 30, 400])
        let specs = try [0, 2, 4].map { (try spec(["from": .int($0), "to": .int($0 + 1), "line": .double(10)]), CGFloat(30)) }
        let plan = LoomRowPinPlan(specs, rows: list, viewport: 300)
        let times = (0 ... 20).map { Double($0) / 20 }, offsets = (0 ... 20).map { CGFloat($0) * 40 }
        let items = plan.items.compactMap { $0 }
        XCTAssertEqual(items.map { plan.glide($0, times: times, offsets: offsets, from: 0).times.count - times.count }, [1, 1, 0])
        for item in items {
            let glide = plan.glide(item, times: times, offsets: offsets, from: 0)
            let base = plan.top(item, at: 0)
            for (time, value) in zip(glide.times, glide.values) {
                let offset = CGFloat(time) * 800
                XCTAssertEqual(base + value, plan.top(item, at: offset) - offset, accuracy: 0.001)
            }
        }
    }

    func testTheWindowCoversTheViewportAndMovesOncePerScreenful() throws {
        let list = rows([CGFloat](repeating: 50, count: 200))
        XCTAssertEqual(list.rows(from: 100, to: 200), 2 ... 3)
        XCTAssertEqual(list.rows(from: 90, to: 201), 1 ... 4)
        XCTAssertEqual(list.rows(from: -500, to: -100), 0 ... 0)
        XCTAssertEqual(list.rows(from: 99_000, to: 99_300), 199 ... 199)
        XCTAssertNil(rows([]).rows(from: 0, to: 100))
        var window = LoomRowPinWindow()
        var moves = 0
        for offset in stride(from: CGFloat(0), through: 6000, by: 10) {
            if window.moved(over: list, at: offset, viewport: 300) != nil { moves += 1 }
            let shown = try XCTUnwrap(list.rows(from: offset, to: offset + 300)), near = try XCTUnwrap(window.rows)
            XCTAssertTrue(near.lowerBound <= shown.lowerBound && near.upperBound >= shown.upperBound)
        }
        XCTAssertLessThanOrEqual(moves, 28)
        XCTAssertNotNil(window.moved(over: rows([CGFloat](repeating: 50, count: 201)), at: 6000, viewport: 300))
    }

    func testAMoveTurnsWhereTheChatPhotoTurnedAndEndsAtRest() {
        func today(_ from: [CGFloat], _ to: [CGFloat], _ size: CGFloat, _ progress: CGFloat) -> CGFloat {
            let span = zip(from, to).map { $1 + ($0 - $1) * (1 - progress) }
            func bottom(_ span: [CGFloat]) -> CGFloat { min(span[1], max(span[0] + size, span[2])) }
            return bottom(span) - bottom(to)
        }
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 200 {
            func span() -> [CGFloat] {
                let top = CGFloat.random(in: -200 ... 400, using: &generator)
                return [top, top + CGFloat.random(in: 36 ... 500, using: &generator), CGFloat.random(in: 200 ... 400, using: &generator)]
            }
            let from = span(), to = span(), size: CGFloat = 36
            func pin(_ span: [CGFloat]) -> LoomSpanPin { LoomSpanPin(start: span[0], end: span[1], height: size, line: span[2] - size) }
            let move = LoomSpanPin.move(from: pin(from), to: pin(to))
            XCTAssertEqual(move.progress, move.progress.sorted())
            XCTAssertEqual(move.values.last ?? .nan, 0, accuracy: 0.001)
            for (progress, value) in zip(move.progress, move.values) { XCTAssertEqual(value, today(from, to, size, progress), accuracy: 0.001) }
            for (left, right) in zip(zip(move.progress, move.values), zip(move.progress, move.values).dropFirst()) {
                let middle = (left.0 + right.0) / 2
                XCTAssertEqual((left.1 + right.1) / 2, today(from, to, size, middle), accuracy: 0.01)
            }
        }
    }
}
