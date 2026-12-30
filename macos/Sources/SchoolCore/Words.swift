import Foundation

public enum Words {
    /// For comparing: capitals, no accents, single spaces.
    public static func fold(_ s: String) -> String {
        var isPlain = true
        for b in s.utf8 where b >= 128 { isPlain = false; break }
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count)
        var wantsSpace = false
        func add(_ b: UInt8) {
            if b == 32 || (9...13).contains(b) { wantsSpace = !out.isEmpty; return }
            if wantsSpace { out.append(32); wantsSpace = false }
            out.append((97...122).contains(b) ? b - 32 : b)
        }
        if isPlain { for b in s.utf8 { add(b) } } else {
            let t = s.replacingOccurrences(of: "ß", with: "ss").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).uppercased()
            for u in t.unicodeScalars { if u.properties.isWhitespace { add(32) } else { for b in String(u).utf8 { add(b) } } }
        }
        return String(decoding: out, as: UTF8.self)
    }
    /// A text from a file, safe to show: no control signs, none that turn the direction of writing, single spaces, not longer than `most` letters.
    public static func clean(_ s: String, most: Int = Limits.text) -> String {
        var out = "", n = 0, wantsSpace = false
        for c in s {
            if c.unicodeScalars.allSatisfy({ $0.properties.isWhitespace || $0.properties.generalCategory == .control }) { wantsSpace = !out.isEmpty; continue }
            let kept = c.unicodeScalars.filter { u in
                switch u.properties.generalCategory { case .control, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: false
                case .format: u.value == 0x200D
                default: true }
            }
            // A letter with hundreds of accents would cover the lines around it
            guard !kept.isEmpty else { continue }
            if wantsSpace { out.append(" "); n += 1; wantsSpace = false }
            out.unicodeScalars.append(contentsOf: kept.prefix(12))
            n += 1
            if n >= most { break }
        }
        return out
    }
}
