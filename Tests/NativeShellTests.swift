#if NATIVE_SHELL
import XCTest
@testable import PocketDev

final class NativeShellTests: XCTestCase {
    func testPipelineAndRedirection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try "alpha\nbeta\n".write(to: root.appendingPathComponent("input.txt"), atomically: true, encoding: .utf8)
        let shell = NativeShellBackend(root: root)
        let output = try await shell.execute("cat input.txt | grep alpha > out.txt")
        XCTAssertFalse(output.contains("[exit "))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("out.txt"), encoding: .utf8), "alpha\n")
    }
}
#endif
