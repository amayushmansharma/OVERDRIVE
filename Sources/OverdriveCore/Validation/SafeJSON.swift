import Foundation

/// Safe deterministic JSON encoding that never emits NaN or Infinity.
public enum SafeJSON {
    public static func encodePretty<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(value)
            guard let text = String(data: data, encoding: .utf8) else {
                throw OverdriveError.outputSerializationFailure("UTF-8 encoding failed")
            }
            return text
        } catch let e as OverdriveError {
            throw e
        } catch {
            throw OverdriveError.outputSerializationFailure(error.localizedDescription)
        }
    }

    public static func encodeLine<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(value)
            guard let text = String(data: data, encoding: .utf8) else {
                throw OverdriveError.outputSerializationFailure("UTF-8 encoding failed")
            }
            return text
        } catch let e as OverdriveError {
            throw e
        } catch {
            throw OverdriveError.outputSerializationFailure(error.localizedDescription)
        }
    }
}
