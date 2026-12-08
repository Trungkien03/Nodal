import Testing
import NodalCore
@testable import NodalCRDT

@Test func tickIsStrictlyMonotonicEvenWhenWallClockGoesBack() {
    var clock = HybridLogicalClock(replica: ReplicaID())
    let a = clock.tick(now: 1_000)
    let b = clock.tick(now: 900)
    let c = clock.tick(now: 1_000)
    #expect(a < b && b < c)
}

@Test func observeMakesNextLocalTickLargerThanRemote() {
    var local = HybridLogicalClock(replica: ReplicaID())
    var remote = HybridLogicalClock(replica: ReplicaID())
    let r = remote.tick(now: 5_000)
    local.observe(r, now: 1_000)
    #expect(local.tick(now: 1_000) > r)
}
