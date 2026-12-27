#if LOOM_CAPTURE
import Foundation
import LoomCore
import LoomRenderer

final class MissedFrames: CheckKind {
    static let name = "missed-frames"
    static let budget = 30_000.0
    static let weights = (step: 0.3, evaluation: 0.4, layout: 3.5, text: 0.3, paint: 7.0)

    private var worst: [Int: CheckFinding] = [:]

    func start(_ screen: Screen) {
        screen.runtime.profiler = screen.runtime.profiler ?? LoomProfiler()
        screen.session.engine.watch = screen.session.engine.watch ?? LayoutWatch()
        screen.painter.watch = screen.painter.watch ?? DrawingWatch()
        screen.runtime.profiler?.reset()
        _ = screen.session.engine.watch?.take()
    }

    func see(_ frame: CheckFrame) -> [CheckFinding] {
        let screen = frame.screen
        guard let profiler = screen.runtime.profiler, let layout = screen.session.engine.watch, let drawing = screen.painter.watch else { return [] }
        let document = screen.runtime.document
        let sites = document.symbols?.nodeSites
        func line(_ node: Int32) -> Int { sites?[node]?.line ?? 0 }
        var work: [Int: CheckWork] = [:]
        for spent in profiler.spent(document) {
            let at = spent.node.map(line) ?? spent.site?.line ?? 0
            work[at, default: CheckWork()].steps += spent.steps
            work[at, default: CheckWork()].evaluations += spent.evaluations
        }
        profiler.reset()
        let counted = layout.take()
        for (node, count) in counted.measures { work[line(node), default: CheckWork()].layouts += count }
        for (node, count) in counted.texts { work[line(node), default: CheckWork()].shapings += count }
        for (node, count) in drawing.painted { work[line(node), default: CheckWork()].paints += count }
        let costs = work.mapValues(Self.cost)
        let total = costs.values.reduce(0, +)
        guard total > Self.budget, let top = costs.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return [] }
        let mine = work[top.key] ?? CheckWork()
        let name = frame.items.first { $0.line == top.key }?.name ?? "document"
        let finding = CheckFinding(kind: Self.name, line: top.key, element: name, data: frame.data, step: frame.step, frame: frame.index,
                                   message: Self.message(mine, total: total, share: top.value / total),
                                   values: ["cost": total.rounded(), "budget": Self.budget, "share": (top.value / total * 100).rounded(),
                                            "steps": Double(mine.steps), "evaluations": Double(mine.evaluations), "layouts": Double(mine.layouts),
                                            "texts": Double(mine.shapings), "painted": Double(mine.paints)])
        if total > worst[top.key]?.values["cost"] ?? 0 { worst[top.key] = finding }
        return []
    }

    func finish() -> [CheckFinding] {
        defer { worst = [:] }
        return worst.values.sorted { $0.line < $1.line }
    }

    private static func message(_ work: CheckWork, total: Double, share: Double) -> String {
        let parts = [(work.steps, "expression steps"), (work.layouts, "layouts"), (work.shapings, "texts measured"), (work.paints, "views painted")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        let evaluating = Double(work.steps) * weights.step + Double(work.evaluations) * weights.evaluation
        let hint: String
        switch [evaluating, Double(work.layouts) * weights.layout, Double(work.paints) * weights.paint].enumerated().max(by: { $0.element < $1.element })?.offset {
        case 0: hint = "compute it once from the data, not again in every frame"
        case 1: hint = "let fewer views change their size or position"
        default: hint = "draw fewer views at a time, the rows of a List outside the window are not drawn"
        }
        return "one frame needs about \(Int((total / 1000).rounded())) ms of work, more than the \(Int(budget / 1000)) ms allowed; \(Int((share * 100).rounded()))% of it is in this view (\(parts)): \(hint)"
    }

    private static func cost(_ work: CheckWork) -> Double {
        Double(work.steps) * weights.step + Double(work.evaluations) * weights.evaluation + Double(work.layouts) * weights.layout
            + Double(work.shapings) * weights.text + Double(work.paints) * weights.paint
    }
}
#endif
