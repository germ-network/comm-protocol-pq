import Testing

@testable import CommProtocol

struct BlueskyPolicyRecordTests {
	@Test("The follows policy admits the accounts its owner follows, and an unknown one nobody")
	func admitsFollowedAccounts() {
		#expect(BlueskyPolicyRecord(policy: "follows").admitsAccount(followedByOwner: true))
		#expect(
			!BlueskyPolicyRecord(policy: "follows").admitsAccount(
				followedByOwner: false))
		#expect(
			!BlueskyPolicyRecord(policy: "Follows").admitsAccount(followedByOwner: true)
		)
		#expect(
			!BlueskyPolicyRecord(policy: "everyone").admitsAccount(
				followedByOwner: true))
	}
}
