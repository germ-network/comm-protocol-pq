import Foundation

/// The JSON test vectors in `test-vectors/` at the package root, one file per area.
public enum VectorFile {
	/// Found from this source file, so the vectors stay beside the spec instead of being
	/// bundled into a target. Tests must run on the machine that built them.
	static let directory = URL(filePath: #filePath)
		.deletingLastPathComponent()
		.deletingLastPathComponent()
		.deletingLastPathComponent()
		.appending(path: "test-vectors", directoryHint: .isDirectory)

	/// Decodes `test-vectors/<area>.json`.
	public static func load<T: Decodable>(_ area: String, as type: T.Type) throws -> T {
		try load(area, as: type, from: directory)
	}

	static func load<T: Decodable>(
		_ area: String, as type: T.Type, from directory: URL
	) throws -> T {
		let file = directory.appending(path: "\(area).json")
		return try JSONDecoder().decode(type, from: Data(contentsOf: file))
	}
}
