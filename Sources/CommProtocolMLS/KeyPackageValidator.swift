import CommProtocol
import Foundation
import MLSCodec
import MLSCrypto
import MLSProfileSlim

/// The cryptography of ciphersuite 0x0021, the only one that sessions use.
///
/// It exists on every system that this package supports.
let sessionProvider = SwiftCryptoProvider().cipherSuiteProvider(for: .mlkem768Aes256Mldsa65)!

/// Checks the KeyPackages of the key directory with SlimMLS.
public struct KeyPackageValidator: KeyPackageValidating, Sendable {
	/// Creates a validator.
	public init() {}

	public func validatedContents(
		of keyPackage: Data, resolvingFrom objects: [Data]
	) -> KeyPackageContents? {
		fatalError("unimplemented")
	}
}

extension SlimKeyPackageRef {
	/// Computes the reference to a KeyPackage that is encoded as in a `KeyPackageRecord`.
	///
	/// Throws if it is malformed or of a ciphersuite that no session uses. Nothing else about it is
	/// checked.
	public init(keyPackage: Data) throws {
		fatalError("unimplemented")
	}
}

extension MLS.Slim.LargeObjectCarrier {
	/// Creates a carrier with the five objects that `keyPackage` references, or returns `nil` if one
	/// is missing from `objects`.
	///
	/// Entries of `objects` that it doesn't reference are ignored.
	init?(_ objects: [Data], referencedBy keyPackage: MLS.Slim.KeyPackage) {
		fatalError("unimplemented")
	}
}
