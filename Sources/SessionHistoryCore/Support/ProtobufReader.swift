import Foundation

/// Minimal reader for protobuf wire format without a schema.
///
/// Antigravity stores each conversation step as a serialized protobuf message whose schema is
/// not published. Fields are addressed by number paths that were identified from real data
/// (see `AntigravityStepParser`). Unknown fields are ignored, so new fields added by future
/// versions do not break reading.
struct ProtoMessage: Sendable {
    struct Field: Sendable {
        let number: Int
        /// 0 varint, 1 fixed64, 2 length-delimited, 5 fixed32.
        let wireType: Int
        let varint: UInt64
        /// Payload of a length-delimited field.
        let bytes: Data?
    }

    let fields: [Field]

    /// Returns nil when `data` is not a well-formed message.
    init?(_ data: Data) {
        var fields: [Field] = []
        let bytes = [UInt8](data)
        var index = 0

        func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count && shift < 64 {
                let byte = bytes[index]
                index += 1
                result |= UInt64(byte & 0x7f) << shift
                if byte < 0x80 { return result }
                shift += 7
            }
            return nil
        }

        while index < bytes.count {
            guard let key = readVarint() else { return nil }
            let number = Int(key >> 3)
            let wireType = Int(key & 7)
            guard number > 0 else { return nil }
            switch wireType {
            case 0:
                guard let value = readVarint() else { return nil }
                fields.append(Field(number: number, wireType: 0, varint: value, bytes: nil))
            case 1, 5:
                let size = wireType == 1 ? 8 : 4
                guard index + size <= bytes.count else { return nil }
                index += size
                fields.append(Field(number: number, wireType: wireType, varint: 0, bytes: nil))
            case 2:
                guard let length = readVarint(), length <= UInt64(bytes.count - index) else { return nil }
                let end = index + Int(length)
                fields.append(Field(number: number, wireType: 2, varint: 0, bytes: Data(bytes[index..<end])))
                index = end
            default:
                return nil // groups (3, 4) are not used by Antigravity
            }
        }
        self.fields = fields
    }

    // MARK: - Direct fields

    func int(_ number: Int) -> UInt64? {
        fields.first { $0.number == number && $0.wireType == 0 }?.varint
    }

    func string(_ number: Int) -> String? {
        strings(number).first
    }

    func strings(_ number: Int) -> [String] {
        fields.compactMap { field in
            guard field.number == number, let bytes = field.bytes else { return nil }
            return String(data: bytes, encoding: .utf8)
        }
    }

    func message(_ number: Int) -> ProtoMessage? {
        messages(number).first
    }

    func messages(_ number: Int) -> [ProtoMessage] {
        fields.compactMap { field in
            guard field.number == number, let bytes = field.bytes else { return nil }
            return ProtoMessage(bytes)
        }
    }

    // MARK: - Paths

    /// The nested message at `path` (first occurrence at each level).
    func message(at path: [Int]) -> ProtoMessage? {
        var current: ProtoMessage? = self
        for number in path {
            current = current?.message(number)
        }
        return current
    }

    func string(at path: [Int]) -> String? {
        guard let last = path.last else { return nil }
        return message(at: Array(path.dropLast()))?.string(last)
    }

    func int(at path: [Int]) -> UInt64? {
        guard let last = path.last else { return nil }
        return message(at: Array(path.dropLast()))?.int(last)
    }
}

/// Builds protobuf bytes; used by tests to create fixtures.
struct ProtoWriter {
    private(set) var data = Data()

    mutating func varint(_ number: Int, _ value: UInt64) {
        key(number, wireType: 0)
        writeVarint(value)
    }

    mutating func string(_ number: Int, _ value: String) {
        bytes(number, Data(value.utf8))
    }

    mutating func message(_ number: Int, _ build: (inout ProtoWriter) -> Void) {
        var inner = ProtoWriter()
        build(&inner)
        bytes(number, inner.data)
    }

    mutating func bytes(_ number: Int, _ value: Data) {
        key(number, wireType: 2)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    private mutating func key(_ number: Int, wireType: Int) {
        writeVarint(UInt64(number << 3 | wireType))
    }

    private mutating func writeVarint(_ value: UInt64) {
        var value = value
        while value >= 0x80 {
            data.append(UInt8(value & 0x7f) | 0x80)
            value >>= 7
        }
        data.append(UInt8(value))
    }
}
