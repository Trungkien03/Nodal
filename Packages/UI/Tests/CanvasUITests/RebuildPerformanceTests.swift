import Foundation
import Geometry
import Metal
import NodalCore
import NodalCRDT
import QuartzCore
import RenderEngine
import Testing
@testable import CanvasUI

/// Chi phí dựng lại scene khi state đổi (mỗi bước kéo chuột, mỗi op nhận về).
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct RebuildPerformanceTests {
    static func bigState(nodes: Int) -> CanvasState {
        let canvas = CanvasID()
        var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        var key: String?
        var previous: ObjectID?
        for i in 0 ..< nodes {
            let id = ObjectID()
            key = FractionalIndex.between(key, nil)
            b.create(id, .mindmapNode)
            b.set(id, .frame, .doubles([Double(i % 70) * 240, Double(i / 70) * 120, 180, 56]))
            b.set(id, .title, .string("Ý tưởng \(i)"))
            b.set(id, .orderKey, .string(key!))
            if i % 4 != 0, let previous { b.set(id, .parent, .object(previous)) }
            previous = id
        }
        var state = CanvasState(canvas: canvas)
        state.apply(b.operations)
        return state
    }

    static func measure(_ runs: Int = 10, _ body: () -> Void) -> Double {
        body() // làm nóng cache
        let start = CACurrentMediaTime()
        for _ in 0 ..< runs { body() }
        return (CACurrentMediaTime() - start) / Double(runs) * 1000
    }

    /// Ngân sách (bản tối ưu, M2): dựng lại khi state đổi ≤ 40 ms; mỗi bước kéo ≤ 8 ms (một frame 120 Hz).
    /// Ở bản debug chỉ in số đo, không kiểm tra ngân sách.
    @Test func rebuildAndDragFiveThousandNodes() throws {
        let state = Self.bigState(nodes: 5_000)
        let renderer = try #require(CanvasRenderer())
        var scene = SceneBuilder()
        let rebuild = Self.measure {
            scene.rebuild(state, selection: [])
            renderer.setDisplayList(scene.list)
        }
        let dragged = Set(scene.ids.prefix(3))
        var step = 0.0
        let drag = Self.measure(30) {
            step += 1
            renderer.setDisplayList(scene.applyingDrag(Point(step, step), to: dragged))
        }
        print("Dựng lại 5.000 nút: \(String(format: "%.1f", rebuild)) ms · mỗi bước kéo: \(String(format: "%.1f", drag)) ms")
        #if !DEBUG
        #expect(rebuild <= 40)
        #expect(drag <= 8)
        #endif
    }

    @Test func dragMovesShapeAndItsConnectors() {
        let state = Self.bigState(nodes: 8)
        var scene = SceneBuilder()
        scene.rebuild(state, selection: [])
        let id = scene.ids[1] // có cha là ids[0]
        let moved = scene.applyingDrag(Point(100, 0), to: [id])
        #expect(moved.shapes[1].frame.origin.x == scene.list.shapes[1].frame.origin.x + 100)
        #expect(moved.shapes[0].frame == scene.list.shapes[0].frame)
        #expect(moved.connectors[0].points.last!.x == scene.list.connectors[0].points.last!.x + 100)
    }
}
