import Testing
@testable import Interop

@Test func fileExtensions() {
    #expect(ExportFormat.markdown.fileExtension == "md")
    #expect(ExportFormat.svg.fileExtension == "svg")
}
