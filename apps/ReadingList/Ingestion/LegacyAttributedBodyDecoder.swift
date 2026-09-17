import Foundation

/// Parses legacy archive values without constructing archived Objective-C classes.
enum LegacyAttributedBodyDecoder {
    static func isTypedStream(_ data: Data) -> Bool {
        guard data.count >= 13 else { return false }
        return data.prefix(13) == Data([4, 11] + Array("streamtyped".utf8))
            || data.prefix(13) == Data([4, 11] + Array("typedstream".utf8))
    }

    static func decode(_ data: Data) -> [String]? {
        guard !data.isEmpty, data.count <= 2 * 1024 * 1024 else { return nil }
        do {
            let decoder = TypedStreamDecoder(stream: [UInt8](data))
            let values = try decoder.parse()
            let firstClass = decoder.objectTable.compactMap { value -> String? in
                if case .class(let type) = value { return type.name }
                return nil
            }.first
            guard firstClass == "NSAttributedString" || firstClass == "NSMutableAttributedString" else { return nil }
            let strings = values.compactMap { value -> String? in
                guard case .object(let type, let fields) = value,
                      type.name == "NSString" || type.name == "NSMutableString",
                      let first = fields.first, case .string(let text) = first else { return nil }
                return text
            }
            guard let body = strings.first else { return nil }
            var result = [body]
            var nextIsLink = false
            // The first string is the attributed body. Dictionary attribute
            // keys follow; admit the explicit NSLink value, not every metadata
            // string or the upstream convenience stringValue heuristic.
            for string in strings.dropFirst() {
                if nextIsLink { result.append(string); nextIsLink = false }
                else if string == "NSLink" { nextIsLink = true }
            }
            return result
        } catch {
            return nil // Decoder details and raw bytes stay transient.
        }
    }
}
