import Foundation
import Testing
@testable import NodalCore

@Test func identifiersRoundTripThroughJSON() throws {
    let id = CanvasID()
    let decoded = try JSONDecoder().decode(CanvasID.self, from: JSONEncoder().encode(id))
    #expect(decoded == id)
}
