// swift-tools-version: 6.3
import PackageDescription

let package = Package(
	name: "comm-protocol-pq",
	platforms: [.macOS(.v26), .iOS(.v26)],
	products: [
		.library(name: "CommProtocol", targets: ["CommProtocol"]),
		.library(name: "CommProtocolAtproto", targets: ["CommProtocolAtproto"]),
		.library(name: "CommProtocolMLS", targets: ["CommProtocolMLS"]),
	],
	dependencies: [
		.package(url: "https://github.com/apple/swift-crypto.git", from: "5.1.0"),
		.package(
			url: "https://github.com/germ-network/swift-sequencehash.git",
			.upToNextMinor(from: "0.1.0")
		),
		// 0.1.0 writes integer coding keys as text.
		.package(url: "https://github.com/nnabeyang/swift-cbor.git", from: "0.2.0"),
	],
	targets: [
		.target(
			name: "CommProtocol",
			dependencies: [
				.product(name: "Crypto", package: "swift-crypto"),
				.product(name: "SequenceHashing", package: "swift-sequencehash"),
				.product(name: "SwiftCbor", package: "swift-cbor"),
			]
		),
		.target(name: "CommProtocolAtproto", dependencies: ["CommProtocol"]),
		.target(name: "CommProtocolMLS", dependencies: ["CommProtocol"]),
		.target(name: "VectorSupport", path: "Tests/VectorSupport"),
		.testTarget(
			name: "CommProtocolTests",
			dependencies: [
				"CommProtocol",
				"VectorSupport",
				.product(name: "Crypto", package: "swift-crypto"),
				.product(name: "SwiftCbor", package: "swift-cbor"),
			]
		),
		.testTarget(name: "VectorSupportTests", dependencies: ["VectorSupport"]),
	],
	swiftLanguageModes: [.v6]
)
