import Foundation
import Testing

@testable import VectorSupport

struct VectorFileTests {
	private struct Record: Decodable {
		let name: String
		let ref: HexData
	}

	@Test("An area's records decode from its JSON file, hex fields as bytes")
	func loadsAreaFile() throws {
		let directory = FileManager.default.temporaryDirectory
			.appending(path: UUID().uuidString, directoryHint: .isDirectory)
		try FileManager.default.createDirectory(
			at: directory, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: directory) }
		try Data(#"[{"name": "a", "ref": "00ff"}, {"name": "b", "ref": "1a"}]"#.utf8)
			.write(to: directory.appending(path: "area.json"))

		let records = try VectorFile.load("area", as: [Record].self, from: directory)

		#expect(records.map(\.name) == ["a", "b"])
		#expect(records.map(\.ref.bytes) == [Data([0x00, 0xff]), Data([0x1a])])
	}

	@Test("Vectors are read from test-vectors at the package root")
	func directoryIsAtPackageRoot() {
		let directory = VectorFile.directory
		#expect(directory.lastPathComponent == "test-vectors")
		let manifest = directory.deletingLastPathComponent().appending(
			path: "Package.swift")
		#expect(FileManager.default.fileExists(atPath: manifest.path))
	}

	@Test("A missing area throws")
	func missingAreaThrows() {
		#expect(throws: CocoaError.self) {
			try VectorFile.load("no-such-area", as: [Record].self)
		}
	}
}
