/// Whether a seat speaks for its DID (spec section 5.3), for one reader at one time.
///
/// It is for "the application's add, accept and display decisions only" (spec section 14.1) and
/// never makes a leaf, commit or message invalid.
///
/// It doesn't tell that a session is over. After a discontinuous change nothing from the old
/// session reaches the new one, even if the old seat takes up the new descriptor later, so stop
/// using the session as soon as its seat is `broken` or the change is accepted as discontinuous.
enum SeatBinding: Hashable, Sendable {
	/// The seat presents the DID's current descriptor, and speaks for it.
	case current
	/// The seat presents a predecessor to which the change is continuous. It speaks for the DID,
	/// and "an application MAY show that as pending".
	case pending
	/// The seat presents a later descriptor of the lineage than the pin.
	///
	/// Either the reader has yet to read the key record that has it, or it waits for an
	/// endorsement. Hold the seat's messages, don't send on the session (spec section 8.5), and
	/// ask again once the pin has moved. It may never reach a forged descriptor, so bound the
	/// wait as for an unresolvable reference (spec section 14.11).
	case ahead
	/// The seat does not speak for the DID. Found a new session.
	case broken
}

extension Seat {
	/// Returns whether this seat speaks for its DID.
	///
	/// - Parameter pin: The reader's pin for the DID that `descriptor` claims.
	func binding(under pin: Pin) -> SeatBinding {
		if descriptor == pin.descriptor { return .current }
		if pin.continuousPredecessors.contains(credential.descriptor) { return .pending }
		let isLater =
			descriptor.lineageID == pin.descriptor.lineageID
			&& descriptor.depth > pin.descriptor.depth
		return isLater ? .ahead : .broken
	}
}
