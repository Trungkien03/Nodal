import Testing
import NodalCore
@testable import NodalCRDT

@Test func mergeIsCommutativeAndIdempotent() {
    let r1 = ReplicaID(), r2 = ReplicaID()
    let a = LWWRegister("A", at: Timestamp(wallTime: 10, counter: 0, replica: r1))
    let b = LWWRegister("B", at: Timestamp(wallTime: 10, counter: 1, replica: r2))

    var ab = a; ab.merge(b)
    var ba = b; ba.merge(a)
    #expect(ab == ba)
    #expect(ab.value == "B")

    var twice = ab; twice.merge(b)
    #expect(twice == ab)
}

@Test func equalTimeAndCounterIsBrokenByReplica() {
    let r1 = ReplicaID(), r2 = ReplicaID()
    let a = LWWRegister(1, at: Timestamp(wallTime: 10, counter: 0, replica: r1))
    let b = LWWRegister(2, at: Timestamp(wallTime: 10, counter: 0, replica: r2))
    var ab = a; ab.merge(b)
    var ba = b; ba.merge(a)
    #expect(ab == ba)
}
