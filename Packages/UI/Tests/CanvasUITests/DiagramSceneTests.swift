import Foundation
import Geometry
import Metal
import NodalCore
import NodalCRDT
import RenderEngine
import Testing
@testable import CanvasUI

/// Sơ đồ có connector định tuyến (spike S4) trong SceneBuilder.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct DiagramSceneTests {
    /// `nodes` nút xếp lưới có xê dịch, `edges` connector nối các nút gần nhau; nút 0 là "hub" có thêm 10 connector.
    static func diagram(nodes: Int, edges: Int) -> (state: CanvasState, ids: [ObjectID]) {
        let canvas = CanvasID()
        var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        var key: String?
        var ids: [ObjectID] = []
        let columns = Int(Double(nodes).squareRoot().rounded(.up))
        for i in 0 ..< nodes {
            let id = ObjectID()
            key = FractionalIndex.between(key, nil)
            b.create(id, .shape(stencil: "rect"))
            let jitter = Double((i * 37) % 60) - 30
            b.set(id, .frame, .doubles([Double(i % columns) * 260 + jitter, Double(i / columns) * 160 - jitter / 2, 150, 56]))
            b.set(id, .title, .string("Bước \(i)"))
            b.set(id, .orderKey, .string(key!))
            ids.append(id)
        }
        var pairs: [(Int, Int)] = (1 ... 10).map { (0, $0 * 2 % nodes) }
        var k = 0
        while pairs.count < edges + 10 {
            let a = (k * 7919) % nodes, step = [1, columns, columns + 1, 2][k % 4]
            pairs.append((a, (a + step) % nodes))
            k += 1
        }
        for (a, c) in pairs where a != c {
            let id = ObjectID()
            key = FractionalIndex.between(key, nil)
            b.create(id, .edge)
            b.set(id, .source, .object(ids[a]))
            b.set(id, .target, .object(ids[c]))
            b.set(id, .orderKey, .string(key!))
        }
        var state = CanvasState(canvas: canvas)
        state.apply(b.operations)
        return (state, ids)
    }

    @Test func edgesAreRoutedAroundNodesWithArrows() {
        let (state, _) = Self.diagram(nodes: 30, edges: 20)
        var scene = SceneBuilder()
        scene.rebuild(state, selection: [])
        let routed = scene.list.connectors.filter(\.endArrow)
        #expect(routed.count == 30)
        let frames = scene.list.shapes.map(\.frame)
        for c in routed {
            for (a, b) in zip(c.points, c.points.dropFirst()) {
                #expect(abs(a.x - b.x) < 1e-6 || abs(a.y - b.y) < 1e-6)
                let lo = Point(min(a.x, b.x), min(a.y, b.y)), hi = Point(max(a.x, b.x), max(a.y, b.y))
                let crossed = frames.filter { lo.x < $0.maxX && hi.x > $0.minX && lo.y < $0.maxY && hi.y > $0.minY }
                #expect(crossed.isEmpty)
            }
        }
    }

    @Test func deletingNodeHidesItsEdgesAndUndoRestores() throws {
        var (state, ids) = Self.diagram(nodes: 6, edges: 0)
        var b = OperationBuilder(canvas: state.canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 10_000)
        let before = state.liveObjects.filter { state.edgeEnds(of: $0) != nil }.count
        let tx = try Transaction.perform(DeleteObjects([ids[0]]), on: &state, builder: &b)
        #expect(state.liveObjects.filter { state.kind(of: $0) == .edge }.isEmpty)
        _ = try Transaction.perform(tx.inverse(), on: &state, builder: &b)
        #expect(state.liveObjects.filter { state.edgeEnds(of: $0) != nil }.count == before)
    }

    /// Tiêu chí S4 trong app: kéo nút "hub" có ~12 connector trên sơ đồ 500 nút / 210 connector.
    /// Ngân sách (bản tối ưu): mỗi bước kéo ≤ 8 ms (120 Hz), dựng lại toàn bộ ≤ 40 ms.
    @Test func dragHubInLargeDiagram() throws {
        let (state, ids) = Self.diagram(nodes: 500, edges: 200)
        let renderer = try #require(CanvasRenderer())
        var scene = SceneBuilder()
        let rebuild = RebuildPerformanceTests.measure {
            scene.rebuild(state, selection: [])
            renderer.setDisplayList(scene.list)
        }
        var step = 0.0
        let drag = RebuildPerformanceTests.measure(30) {
            step += 3
            renderer.setDisplayList(scene.applyingDrag(Point(step, step / 2), to: [ids[0]]))
        }
        print("Sơ đồ 500 nút / 210 connector: dựng lại \(String(format: "%.1f", rebuild)) ms · mỗi bước kéo hub: \(String(format: "%.2f", drag)) ms")
        #if !DEBUG
        #expect(rebuild <= 40)
        #expect(drag <= 8)
        #endif
    }
}
