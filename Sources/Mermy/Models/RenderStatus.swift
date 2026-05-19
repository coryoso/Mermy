import Foundation

enum RenderStatus: Equatable {
    case checking
    case valid
    case invalid(message: String, line: Int?)

    var invalidMessage: String? {
        guard case .invalid(let message, _) = self else { return nil }
        return message
    }

    var invalidLine: Int? {
        guard case .invalid(_, let line) = self else { return nil }
        return line
    }

    static func issueLine(from message: String) -> Int? {
        let patterns = [
            #"(?i)\bline\s+(\d+)\b"#,
            #"(?i)\bline:\s*(\d+)\b"#,
            #"(?i)\bat\s+line\s+(\d+)\b"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(message.startIndex..<message.endIndex, in: message)
            guard
                let match = regex.firstMatch(in: message, range: range),
                match.numberOfRanges > 1,
                let numberRange = Range(match.range(at: 1), in: message),
                let line = Int(message[numberRange]),
                line > 0
            else {
                continue
            }

            return line
        }

        return nil
    }
}
