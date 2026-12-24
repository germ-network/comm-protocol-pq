import Foundation

/// A CBOR item written by hand, for encodings that the library never produces.
enum CBORItem {
	case integer(Int)
	case bytes(Data)
	case text(String)
	case array([CBORItem])
	/// A map whose entries stay in this order.
	case map([(Int, CBORItem)])
	case null
	case undefined
	/// An item that is already encoded.
	case encoded(Data)

	/// A map with its keys in deterministic order.
	static func sortedMap(_ fields: [Int: CBORItem]) -> CBORItem {
		.map(
			fields.sorted {
				CBORItem.integer($0.key).encoding.lexicographicallyPrecedes(
					CBORItem.integer($1.key).encoding)
			})
	}

	/// The item's encoding, with every length and integer in its shortest form.
	var encoding: Data {
		switch self {
		case .integer(let value) where value < 0: Self.head(1, UInt64(-1 - value))
		case .integer(let value): Self.head(0, UInt64(value))
		case .bytes(let bytes): Self.head(2, UInt64(bytes.count)) + bytes
		case .text(let text): Self.head(3, UInt64(text.utf8.count)) + Data(text.utf8)
		case .array(let items):
			items.reduce(Self.head(4, UInt64(items.count))) { $0 + $1.encoding }
		case .map(let fields):
			fields.reduce(Self.head(5, UInt64(fields.count))) {
				$0 + CBORItem.integer($1.0).encoding + $1.1.encoding
			}
		case .null: Data([0xf6])
		case .undefined: Data([0xf7])
		case .encoded(let encoding): encoding
		}
	}

	private static func head(_ majorType: UInt8, _ argument: UInt64) -> Data {
		let bigEndian = withUnsafeBytes(of: argument.bigEndian) { Data($0) }
		let (information, count): (UInt8, Int) =
			switch argument {
			case ..<24: (UInt8(argument), 0)
			case ...0xff: (24, 1)
			case ...0xffff: (25, 2)
			case ...0xffff_ffff: (26, 4)
			default: (27, 8)
			}
		return Data([majorType << 5 | information]) + bigEndian.suffix(count)
	}
}

extension CBORItem: ExpressibleByIntegerLiteral, ExpressibleByArrayLiteral {
	init(integerLiteral value: Int) {
		self = .integer(value)
	}

	init(arrayLiteral elements: CBORItem...) {
		self = .array(elements)
	}
}
