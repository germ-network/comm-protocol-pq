import Testing

@testable import CommProtocol

struct ProtocolSuiteTests {
	@Test("Suites 0 and 1 have the registry's numbers, algorithms and claim tags")
	func matchesTheRegistry() {
		#expect(ProtocolSuite(rawValue: 0) == .suite0)
		#expect(ProtocolSuite(rawValue: 1) == .suite1)
		#expect(ProtocolSuite(rawValue: 2) == nil)

		#expect(ProtocolSuite.suite0.signatureSchemes.map(\.rawValue) == [0x0807])
		#expect(ProtocolSuite.suite1.signatureSchemes.map(\.rawValue) == [0x0905])
		#expect(SignatureScheme(rawValue: 0x0904) == nil)

		#expect(ProtocolSuite.suite0.claimTags.map(\.rawValue) == [1])
		#expect(ProtocolSuite.suite1.claimTags.map(\.rawValue) == [1])
		#expect(ClaimTag(rawValue: 0) == nil)
		#expect(ClaimTag(rawValue: 2) == nil)
	}
}
