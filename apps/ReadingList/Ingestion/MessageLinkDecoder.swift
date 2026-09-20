import Foundation
import ArchiveDecoder

public struct DecodedMessageLinks: Equatable, Sendable {
    public let urls: [String]
    public let needsRetry: Bool
    public let textLines: [MessageTextLine]
}

public struct MessageLinkDecoder {
    public init() {}
    public func decode(_ message: SourceMessage) -> DecodedMessageLinks {
        var strings = message.text.map { [$0] } ?? []
        var needsRetry = false
        var bodyText = message.text
        var explicitLink = false
        if let body = message.attributedBody, !body.isEmpty {
            let decoded = LegacyAttributedBodyDecoder.isTypedStream(body)
                ? LegacyAttributedBodyDecoder.decode(body) : RLDecodeAttributedBody(body)
            if let decoded {
                strings += decoded
                explicitLink = decoded.count > 1
                if bodyText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false { bodyText = decoded.first }
            }
            else { needsRetry = true }
        }
        if let payload = message.richLinkPayload, !payload.isEmpty {
            if let decoded = RLDecodeRichLink(payload) { strings += decoded; explicitLink = explicitLink || !decoded.isEmpty }
            else { needsRetry = true }
        }
        // Empty bodies can later be filled in by Messages; every admitted row is
        // reconciled each scan, including previously empty or undecodable rows.
        var seen = Set<String>()
        let urls = strings.flatMap(Self.extractURLs).filter { seen.insert($0).inserted }
        // Any detected link (including mailto/bare-domain links and explicit
        // attributed links) keeps the message off the text path. Unknown
        // archives may conceal links, so wait for a successful decode.
        let hasLinks = explicitLink || strings.contains(where: Self.containsLink)
        let lines = !needsRetry && urls.isEmpty && !hasLinks
            ? MessageTextLine.split(bodyText ?? "") : []
        return DecodedMessageLinks(urls: urls, needsRetry: needsRetry, textLines: lines)
    }

    private static func containsLink(_ text: String) -> Bool {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return true }
        return detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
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
