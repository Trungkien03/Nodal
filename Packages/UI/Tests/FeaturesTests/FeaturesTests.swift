import Testing
@testable import Features

@MainActor
@Test func rootViewBuilds() {
    _ = RootView().body
}
