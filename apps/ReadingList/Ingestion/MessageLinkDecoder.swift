import Foundation
import ArchiveDecoder

public struct DecodedMessageLinks: Equatable, Sendable {
    public let urls: [String]
    public let needsRetry: Bool
}

public struct MessageLinkDecoder {
    public init() {}
    public func decode(_ message: SourceMessage) -> DecodedMessageLinks {
        var strings = message.text.map { [$0] } ?? []
        var needsRetry = false
        if let body = message.attributedBody, !body.isEmpty {
            let decoded = LegacyAttributedBodyDecoder.isTypedStream(body)
                ? LegacyAttributedBodyDecoder.decode(body) : RLDecodeAttributedBody(body)
            if let decoded { strings += decoded }
            else { needsRetry = true }
        }
        if let payload = message.richLinkPayload, !payload.isEmpty {
            if let decoded = RLDecodeRichLink(payload) { strings += decoded }
            else { needsRetry = true }
        }
        // Empty bodies can later be filled in by Messages; every admitted row is
        // reconciled each scan, including previously empty or undecodable rows.
        var seen = Set<String>()
        let urls = strings.flatMap(Self.extractURLs).filter { seen.insert($0).inserted }
        return DecodedMessageLinks(urls: urls, needsRetry: needsRetry)
    }

    public static func extractURLs(_ text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let ns = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            // Use the matched spelling, not detector.url, which may normalize it.
            let exact = ns.substring(with: match.range)
            guard let components = URLComponents(string: exact),
                  let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = components.host, !host.isEmpty else { return nil }
            return exact
        }
    }
}
