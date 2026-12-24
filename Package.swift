// swift-tools-version: 6.3
import PackageDescription

let package = Package(
	name: "comm-protocol-pq",
	platforms: [.macOS(.v26), .iOS(.v26)],
	products: [
		.library(name: "CommProtocol", targets: ["CommProtocol"]),
		.library(name: "CommProtocolAtproto", targets: ["CommProtocolAtproto"]),
		.library(name: "CommProtocolAttachments", targets: ["CommProtocolAttachments"]),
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
		.package(
			url: "https://github.com/germ-network/AtprotoTypes.git",
			.upToNextMinor(from: "0.13.0")
		),
		.package(
			url: "https://github.com/germ-network/AtprotoClient.git",
			.upToNextMinor(from: "0.16.0")
		),
		// Declares the content types that every AtprotoTypes endpoint names.
		.package(
			url: "https://github.com/germ-network/GermConvenience.git",
			.upToNextMinor(from: "0.16.0")
		),
		// Has SlimMLS and ciphersuite 0x0021 together, before a release has either.
		.package(
			url: "https://github.com/germ-network/swift-mls.git",
			revision: "b84e0aedbdcec3ba9fb174a7e1b157d24b6daa13"
		),
		// Has SEAL-attachment, before a release does.
		.package(
			url: "https://github.com/germ-network/swift-raae.git",
			revision: "846c4739346d2295bebc99001e855aef0d8c06e7"
		),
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
		.target(
			name: "CommProtocolAtproto",
			dependencies: [
				"CommProtocol",
				.product(name: "AtprotoTypes", package: "AtprotoTypes"),
				.product(name: "AtprotoTypesVerify", package: "AtprotoTypes"),
				.product(name: "AtprotoClient", package: "AtprotoClient"),
				.product(name: "GermConvenience", package: "GermConvenience"),
			]
		),
		// Apart from CommProtocol because swift-raae links BoringSSL on every platform.
		.target(
			name: "CommProtocolAttachments",
			dependencies: [
				"CommProtocol",
				.product(name: "Crypto", package: "swift-crypto"),
				.product(name: "RAAE", package: "swift-raae"),
				.product(name: "SEAL", package: "swift-raae"),
			]
		),
		.target(
			name: "CommProtocolMLS",
			dependencies: [
				"CommProtocol",
				.product(name: "Crypto", package: "swift-crypto"),
				.product(name: "MLSCodec", package: "swift-mls"),
				.product(name: "MLSCrypto", package: "swift-mls"),
				.product(name: "MLSProfileSlim", package: "swift-mls"),
			]
		),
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
		.testTarget(
			name: "CommProtocolAtprotoTests",
			dependencies: [
				"CommProtocolAtproto",
				.product(name: "AtprotoTypesVerifyMocks", package: "AtprotoTypes"),
				.product(name: "GermConvenienceHTTP", package: "GermConvenience"),
				.product(name: "Crypto", package: "swift-crypto"),
			]
		),
		.testTarget(
			name: "CommProtocolAttachmentsTests",
			dependencies: [
				"CommProtocolAttachments",
				"VectorSupport",
				.product(name: "Crypto", package: "swift-crypto"),
				.product(name: "RAAE", package: "swift-raae"),
				.product(name: "SEAL", package: "swift-raae"),
			]
		),
		.testTarget(
			name: "CommProtocolMLSTests",
			dependencies: [
				"CommProtocolMLS",
				"VectorSupport",
				.product(name: "Crypto", package: "swift-crypto"),
				.product(name: "MLSCodec", package: "swift-mls"),
				.product(name: "MLSCrypto", package: "swift-mls"),
				.product(name: "MLSProfileSlim", package: "swift-mls"),
			]
		),
		.testTarget(name: "VectorSupportTests", dependencies: ["VectorSupport"]),
	],
	swiftLanguageModes: [.v6]
)
