import Foundation

// The frame and the app are not updated together, so what the frame sends is read softly: a value that is missing or of
// another kind than expected becomes nil, and an entry of a list that cannot be read is left out. Neither costs the document.

/// nil when the value is missing or of another kind.
@propertyWrapper
struct Soft<Value: Decodable & Sendable>: Decodable, Sendable {
    var wrappedValue: Value?

    init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws { wrappedValue = try? Value(from: decoder) }
}

extension Soft: Encodable where Value: Encodable {
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension Soft: Equatable where Value: Equatable {}

/// The same for a list, of which the entries that can be read stay.
@propertyWrapper
struct SoftList<Element: Decodable & Sendable>: Decodable, Sendable {
    var wrappedValue: [Element]?

    init(wrappedValue: [Element]?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws { wrappedValue = (try? Lossy<Element>(from: decoder))?.items }
}

extension SoftList: Encodable where Element: Encodable {
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension SoftList: Equatable where Element: Equatable {}

// The code that Swift writes for a Decodable type asks for a wrapper with `decode`, which throws when the key is missing.
// These more exact versions are taken instead, and keep nil out of what is written.
extension KeyedDecodingContainer {
    func decode<Value>(_ type: Soft<Value>.Type, forKey key: Key) throws -> Soft<Value> {
        try decodeIfPresent(type, forKey: key) ?? Soft(wrappedValue: nil)
    }

    func decode<Element>(_ type: SoftList<Element>.Type, forKey key: Key) throws -> SoftList<Element> {
        try decodeIfPresent(type, forKey: key) ?? SoftList(wrappedValue: nil)
    }
}

extension KeyedEncodingContainer {
    mutating func encode<Value: Encodable>(_ value: Soft<Value>, forKey key: Key) throws {
        try encodeIfPresent(value.wrappedValue, forKey: key)
    }

    mutating func encode<Element: Encodable>(_ value: SoftList<Element>, forKey key: Key) throws {
        try encodeIfPresent(value.wrappedValue, forKey: key)
    }
}

/// A list without the entries that cannot be read.
struct Lossy<Element: Decodable & Sendable>: Decodable, Sendable {
    var items: [Element]

    init(_ items: [Element]) { self.items = items }

    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var found: [Element] = []
        while !list.isAtEnd {
            // A slot is always read, and so the list always moves on to its next entry.
            if let item = try list.decode(Slot.self).item { found.append(item) }
        }
        items = found
    }

    private struct Slot: Decodable {
        let item: Element?
        init(from decoder: Decoder) throws { item = try? Element(from: decoder) }
    }
}

extension Lossy: Encodable where Element: Encodable {
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(items)
    }
}

extension Lossy: Equatable where Element: Equatable {}

/// Any JSON, for what goes back to the frame with fields this app does not know.
enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value):
            // 5 goes back as 5, not as 5.0; and JSON has no word for "infinite".
            if !value.isFinite {
                try container.encodeNil()
            } else if value == value.rounded(), abs(value) < 1e15 {
                try container.encode(Int64(value))
            } else {
                try container.encode(value)
            }
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    var asBool: Bool? { if case .bool(let value) = self { return value } else { return nil } }
    var asNumber: Double? { if case .number(let value) = self { return value } else { return nil } }
    var asText: String? { if case .string(let value) = self { return value } else { return nil } }
    var asList: [JSONValue]? { if case .array(let value) = self { return value } else { return nil } }
    var asFields: [String: JSONValue]? { if case .object(let value) = self { return value } else { return nil } }
}
