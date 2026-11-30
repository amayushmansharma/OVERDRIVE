import Foundation
import OverdriveCore

public enum StrictJSONValue: Sendable, Equatable {
    case object([String: StrictJSONValue])
    case array([StrictJSONValue])
    case string(String)
    case integer(Int64)
    case number(Double)
    case boolean(Bool)
    case null
}

/// Pure Swift RFC 8259 JSON parser that rejects duplicate object keys, NaN/Infinity,
/// boolean-to-number coercion, trailing garbage, and excessive nesting depth.
public enum StrictJSONParser {
    public static let maxNestingDepth = 32

    public static func parse(_ text: String) throws -> StrictJSONValue {
        var parser = Parser(bytes: Array(text.utf8))
        let val = try parser.parseValue(depth: 0)
        parser.skipWhitespace()
        if parser.idx < parser.bytes.count {
            throw OverdriveError.malformedBenchmark("Trailing non-whitespace characters after JSON root")
        }
        return val
    }

    private struct Parser {
        let bytes: [UInt8]
        var idx: Int = 0

        mutating func skipWhitespace() {
            while idx < bytes.count {
                let b = bytes[idx]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    idx += 1
                } else {
                    break
                }
            }
        }

        mutating func parseValue(depth: Int) throws -> StrictJSONValue {
            guard depth <= maxNestingDepth else {
                throw OverdriveError.malformedBenchmark("JSON nesting depth exceeds maximum (\(maxNestingDepth))")
            }
            skipWhitespace()
            guard idx < bytes.count else {
                throw OverdriveError.malformedBenchmark("Unexpected end of JSON input")
            }
            switch bytes[idx] {
            case 0x7B: // '{'
                return try parseObject(depth: depth + 1)
            case 0x5B: // '['
                return try parseArray(depth: depth + 1)
            case 0x22: // '"'
                return .string(try parseString())
            case 0x74, 0x66: // 't' or 'f'
                return try parseBool()
            case 0x6E: // 'n'
                return try parseNull()
            case 0x2D, 0x30...0x39: // '-' or '0'..'9'
                return try parseNumber()
            default:
                throw OverdriveError.malformedBenchmark("Invalid JSON token at byte offset \(idx)")
            }
        }

        mutating func parseObject(depth: Int) throws -> StrictJSONValue {
            idx += 1 // '{'
            skipWhitespace()
            var dict: [String: StrictJSONValue] = [:]
            if idx < bytes.count && bytes[idx] == 0x7D {
                idx += 1
                return .object(dict)
            }
            while true {
                skipWhitespace()
                guard idx < bytes.count && bytes[idx] == 0x22 else {
                    throw OverdriveError.malformedBenchmark("Expected string key in JSON object at offset \(idx)")
                }
                let key = try parseString()
                if dict[key] != nil {
                    throw OverdriveError.malformedBenchmark("Duplicate JSON key '\(key)'")
                }
                skipWhitespace()
                guard idx < bytes.count && bytes[idx] == 0x3A else {
                    throw OverdriveError.malformedBenchmark("Expected ':' after JSON key '\(key)'")
                }
                idx += 1
                let val = try parseValue(depth: depth)
                dict[key] = val
                skipWhitespace()
                guard idx < bytes.count else {
                    throw OverdriveError.malformedBenchmark("Unterminated JSON object")
                }
                if bytes[idx] == 0x7D { // '}'
                    idx += 1
                    return .object(dict)
                }
                guard bytes[idx] == 0x2C else { // ','
                    throw OverdriveError.malformedBenchmark("Expected ',' or '}' in JSON object at offset \(idx)")
                }
                idx += 1
            }
        }

        mutating func parseArray(depth: Int) throws -> StrictJSONValue {
            idx += 1 // '['
            skipWhitespace()
            var arr: [StrictJSONValue] = []
            if idx < bytes.count && bytes[idx] == 0x5D {
                idx += 1
                return .array(arr)
            }
            while true {
                let val = try parseValue(depth: depth)
                arr.append(val)
                skipWhitespace()
                guard idx < bytes.count else {
                    throw OverdriveError.malformedBenchmark("Unterminated JSON array")
                }
                if bytes[idx] == 0x5D { // ']'
                    idx += 1
                    return .array(arr)
                }
                guard bytes[idx] == 0x2C else { // ','
                    throw OverdriveError.malformedBenchmark("Expected ',' or ']' in JSON array at offset \(idx)")
                }
                idx += 1
            }
        }

        mutating func parseString() throws -> String {
            idx += 1 // '"'
            var out: [UInt8] = []
            while idx < bytes.count {
                let b = bytes[idx]
                if b == 0x22 { // '"'
                    idx += 1
                    guard let s = String(bytes: out, encoding: .utf8) else {
                        throw OverdriveError.malformedBenchmark("Invalid UTF-8 inside JSON string")
                    }
                    return s
                }
                if b < 0x20 {
                    throw OverdriveError.malformedBenchmark("Unescaped control character in JSON string")
                }
                if b == 0x5C { // '\'
                    idx += 1
                    guard idx < bytes.count else {
                        throw OverdriveError.malformedBenchmark("Unterminated escape in JSON string")
                    }
                    let esc = bytes[idx]
                    idx += 1
                    switch esc {
                    case 0x22, 0x5C, 0x2F: out.append(esc)
                    case 0x62: out.append(0x08)
                    case 0x66: out.append(0x0C)
                    case 0x6E: out.append(0x0A)
                    case 0x72: out.append(0x0D)
                    case 0x74: out.append(0x09)
                    case 0x75:
                        guard idx + 4 <= bytes.count else {
                            throw OverdriveError.malformedBenchmark("Incomplete \\u escape in JSON string")
                        }
                        let hexStr = String(bytes: bytes[idx..<(idx + 4)], encoding: .ascii) ?? ""
                        guard let code = UInt32(hexStr, radix: 16) else {
                            throw OverdriveError.malformedBenchmark("Invalid \\u escape '\\u\(hexStr)'")
                        }
                        idx += 4
                        // Handle surrogate pair if needed
                        if (0xD800...0xDBFF).contains(code) {
                            guard idx + 6 <= bytes.count, bytes[idx] == 0x5C, bytes[idx + 1] == 0x75 else {
                                throw OverdriveError.malformedBenchmark("Lone high surrogate in JSON string")
                            }
                            let lowHex = String(bytes: bytes[(idx + 2)..<(idx + 6)], encoding: .ascii) ?? ""
                            guard let low = UInt32(lowHex, radix: 16), (0xDC00...0xDFFF).contains(low) else {
                                throw OverdriveError.malformedBenchmark("Invalid low surrogate in JSON string")
                            }
                            idx += 6
                            let scalarVal = 0x10000 + (((code - 0xD800) << 10) | (low - 0xDC00))
                            guard let sc = UnicodeScalar(scalarVal) else {
                                throw OverdriveError.malformedBenchmark("Invalid Unicode scalar")
                            }
                            out.append(contentsOf: String(sc).utf8)
                        } else if let sc = UnicodeScalar(code) {
                            out.append(contentsOf: String(sc).utf8)
                        } else {
                            throw OverdriveError.malformedBenchmark("Invalid Unicode scalar in JSON string")
                        }
                    default:
                        throw OverdriveError.malformedBenchmark("Invalid escape sequence in JSON string")
                    }
                } else {
                    out.append(b)
                    idx += 1
                }
            }
            throw OverdriveError.malformedBenchmark("Unterminated JSON string")
        }

        mutating func parseBool() throws -> StrictJSONValue {
            if idx + 4 <= bytes.count && Array(bytes[idx..<(idx + 4)]) == Array("true".utf8) {
                idx += 4
                return .boolean(true)
            }
            if idx + 5 <= bytes.count && Array(bytes[idx..<(idx + 5)]) == Array("false".utf8) {
                idx += 5
                return .boolean(false)
            }
            throw OverdriveError.malformedBenchmark("Invalid JSON literal at offset \(idx)")
        }

        mutating func parseNull() throws -> StrictJSONValue {
            if idx + 4 <= bytes.count && Array(bytes[idx..<(idx + 4)]) == Array("null".utf8) {
                idx += 4
                return .null
            }
            throw OverdriveError.malformedBenchmark("Invalid JSON literal at offset \(idx)")
        }

        mutating func parseNumber() throws -> StrictJSONValue {
            let start = idx
            var isFloat = false
            if bytes[idx] == 0x2D { idx += 1 }
            guard idx < bytes.count, (0x30...0x39).contains(bytes[idx]) else {
                throw OverdriveError.malformedBenchmark("Invalid JSON number at offset \(start)")
            }
            if bytes[idx] == 0x30 {
                idx += 1
                if idx < bytes.count && (0x30...0x39).contains(bytes[idx]) {
                    throw OverdriveError.malformedBenchmark("Leading zero not allowed in JSON number")
                }
            } else {
                while idx < bytes.count && (0x30...0x39).contains(bytes[idx]) { idx += 1 }
            }
            if idx < bytes.count && bytes[idx] == 0x2E { // '.'
                isFloat = true
                idx += 1
                guard idx < bytes.count && (0x30...0x39).contains(bytes[idx]) else {
                    throw OverdriveError.malformedBenchmark("Invalid fractional JSON number")
                }
                while idx < bytes.count && (0x30...0x39).contains(bytes[idx]) { idx += 1 }
            }
            if idx < bytes.count && (bytes[idx] == 0x65 || bytes[idx] == 0x45) { // 'e'/'E'
                isFloat = true
                idx += 1
                if idx < bytes.count && (bytes[idx] == 0x2B || bytes[idx] == 0x2D) { idx += 1 }
                guard idx < bytes.count && (0x30...0x39).contains(bytes[idx]) else {
                    throw OverdriveError.malformedBenchmark("Invalid exponent in JSON number")
                }
                while idx < bytes.count && (0x30...0x39).contains(bytes[idx]) { idx += 1 }
            }
            let numStr = String(bytes: bytes[start..<idx], encoding: .ascii) ?? ""
            if !isFloat, let intVal = Int64(numStr) {
                return .integer(intVal)
            }
            guard let dblVal = Double(numStr), dblVal.isFinite else {
                throw OverdriveError.malformedBenchmark("Non-finite or overflowing JSON number '\(numStr)'")
            }
            return .number(dblVal)
        }
    }
}
