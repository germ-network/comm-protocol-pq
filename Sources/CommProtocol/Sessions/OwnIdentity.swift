import Foundation

/// This member's identity key, once its published key record names it.
///
/// "The owner MUST publish the new key record … before any commit that presents the new
/// descriptor" (spec section 11.2). Only a pin tells that it's there for others, so read this
/// member's own records through its key monitors, as for a peer.
public struct OwnIdentity: Sendable {
	/// The descriptor of the key.
	public let descriptor: IdentityDescriptor
	private let signingKey: IdentitySigningKey

	/// Creates the identity whose key is `signingKey`, or returns `nil` if that isn't the key of the
	/// key record in `pin`.
	///
	/// - Parameter pin: This member's pin for its own DID, as stored after a reading. While a
	///   succession waits for an endorsement that is `holding`, which has the key before it: peers
	///   would hold what the new key certifies.
	public init?(signingKey: IdentitySigningKey, pin: Pin) {
		guard pin.keyRecord != nil, signingKey.verifyingKey == pin.descriptor.key else {
			return nil
		}
		descriptor = pin.descriptor
		self.signingKey = signingKey
	}

	/// Returns the encoded credential with which this identity certifies `leafKey`, the next key of
	/// this member's leaf in a 1:1 session. That leaf is `leaf` before the change.
	func leafCredential(for leafKey: Data, replacing leaf: SeatView) throws -> Data {
		let credential = try LeafCredential(
			leafKey: leafKey, leafKeyScheme: leaf.keyScheme,
			context: .oneToOne(groupID: leaf.groupID), descriptor: descriptor,
			identityKey: signingKey)
		guard let credential else { throw ConversationError.invalidLeaf }
		return try StrictCBOR.encode(credential)
	}
}
