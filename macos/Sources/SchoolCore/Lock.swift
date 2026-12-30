import CommonCrypto
import CryptoKit
import Foundation

/// A file with a password. The building blocks and their use are those of Novrin Vault; docs/design.md, section 8, has the format.
public struct Lock: Sendable {
    static let magic = Data("NOVRINSD".utf8), version: UInt32 = 1, headLength = 108
    /// Slow on purpose: about a second.
    public static let usualRounds: UInt32 = 2_000_000
    /// Everything up to the encrypted file key and its tag.
    private let head: Data, key: SymmetricKey

    public init(password: String, rounds: UInt32 = Lock.usualRounds) throws {
        key = SymmetricKey(data: Self.random(32))
        var h = Self.magic
        h.add(Self.version); h.add(rounds)
        let salt = Self.random(32), nonce = Self.random(12)
        h.append(salt); h.append(nonce)
        let slow = try Self.slowKey(password, salt: salt, rounds: rounds)
        let b = try key.withUnsafeBytes { try AES.GCM.seal(Data($0), using: slow, nonce: AES.GCM.Nonce(data: nonce), authenticating: h) }
        h.append(b.ciphertext); h.append(b.tag)
        head = h
    }
    private init(head: Data, key: SymmetricKey) { (self.head, self.key) = (head, key) }

    public static func isProtected(_ d: Data) -> Bool { d.prefix(8) == magic }
    public func seal(_ plain: Data) throws -> Data {
        var d = head
        let nonce = Self.random(12)
        d.append(nonce)
        d.add(UInt64(plain.count))
        let b = try AES.GCM.seal(plain, using: key, nonce: AES.GCM.Nonce(data: nonce), authenticating: d)
        d.append(b.ciphertext); d.append(b.tag)
        d.append(Data(SHA256.hash(data: d)))
        return d
    }
    /// Looks at everything that can be seen without the password.
    private static func look(_ d: Data) throws(Trouble) {
        guard d.startIndex == 0, isProtected(d), d.count >= 12 else { throw .notOurs }
        let v = d.u32(8)
        guard v >= 1 else { throw .damaged("it does not say its version.") }
        guard v <= version else { throw .newer(Int(v)) }
        guard d.count >= headLength + 12 + 8 + 16 + 32, Data(SHA256.hash(data: d.dropLast(32))) == d.suffix(32) else { throw .damaged("it is not complete, or something else was written into it.") }
        guard (10_000...50_000_000).contains(d.u32(12)), d.u64(120) == UInt64(d.count - headLength - 12 - 8 - 16 - 32) else { throw .damaged("its beginning is not right.") }
    }
    /// Whole, as far as can be seen without the password.
    public static func check(_ d: Data) throws(Trouble) { try look(d) }
    public static func open(_ d: Data, password: String) throws(Trouble) -> (Data, Lock) {
        try look(d)
        guard let slow = try? slowKey(password, salt: d.subdata(in: 16..<48), rounds: d.u32(12)) else { throw .damaged("the key could not be made.") }
        guard let k = try? AES.GCM.open(.init(nonce: .init(data: d.subdata(in: 48..<60)), ciphertext: d.subdata(in: 60..<92), tag: d.subdata(in: 92..<108)), using: slow, authenticating: d.subdata(in: 0..<60)) else { throw .password }
        let l = Lock(head: d.subdata(in: 0..<headLength), key: SymmetricKey(data: k))
        return (try l.open(d), l)
    }
    /// A file with this same key.
    public func open(_ d: Data) throws(Trouble) -> Data {
        try Self.look(d)
        guard d.prefix(Self.headLength) == head else { throw .password }
        guard let p = try? AES.GCM.open(.init(nonce: .init(data: d.subdata(in: 108..<120)), ciphertext: d.subdata(in: 128..<d.count - 48), tag: d.subdata(in: d.count - 48..<d.count - 32)), using: key, authenticating: d.subdata(in: 0..<128)) else { throw .damaged("it was changed.") }
        return p
    }
    /// Is this the password? As slow as opening.
    public func fits(_ password: String) -> Bool {
        guard let slow = try? Self.slowKey(password, salt: head.subdata(in: 16..<48), rounds: head.u32(12)) else { return false }
        return (try? AES.GCM.open(.init(nonce: .init(data: head.subdata(in: 48..<60)), ciphertext: head.subdata(in: 60..<92), tag: head.subdata(in: 92..<108)), using: slow, authenticating: head.subdata(in: 0..<60))) != nil
    }

    private static func random(_ count: Int) -> Data {
        var d = Data(count: count)
        let status = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        // Without random bytes nothing may be encrypted
        precondition(status == errSecSuccess, "The system gave no random bytes")
        return d
    }
    /// PBKDF2-HMAC-SHA512, 32 bytes. The same letters give the same bytes, however the keyboard made them.
    private static func slowKey(_ password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        let secret = Data(password.precomposedStringWithCanonicalMapping.utf8)
        var out = [UInt8](repeating: 0, count: 32)
        defer { out.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) } }
        let status = secret.withUnsafeBytes { s in
            salt.withUnsafeBytes { t in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), s.bindMemory(to: CChar.self).baseAddress, s.count, t.bindMemory(to: UInt8.self).baseAddress, t.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), rounds, &out, out.count)
            }
        }
        guard status == kCCSuccess else { throw Refusal("The key could not be made (\(status)).") }
        return SymmetricKey(data: out)
    }
    public static let leastLetters = 10
    /// Why a password is not taken, in words for the user.
    public static func problem(_ p: String) -> String? {
        if p.count < leastLetters { return "At least \(leastLetters) characters." }
        if p.count > 500 { return "At most 500 characters." }
        if Set(p.lowercased()).count < 5 { return "Too uniform. Use more different characters." }
        let l = p.lowercased().filter(\.isLetter), all = p.lowercased()
        let known = ["password", "passwort", "qwerty", "qwertz", "letmein", "iloveyou", "welcome", "administrator", "schooldesk", "changeme"]
        if known.contains(where: { l == $0 || l == $0 + $0 }) || known.contains(where: { all.hasPrefix($0) && p.count < $0.count + 5 }) || ["01234567890123456789", "98765432109876543210", "abcdefghijklmnopqrstuvwxyz", "qwertyuiopasdfghjklzxcvbnm"].contains(where: { $0.contains(all) }) { return "This is one of the first that is tried. Choose another one." }
        return nil
    }
}
private extension Data {
    mutating func add(_ n: UInt64) { Swift.withUnsafeBytes(of: n.bigEndian) { append(contentsOf: $0) } }
    mutating func add(_ n: UInt32) { Swift.withUnsafeBytes(of: n.bigEndian) { append(contentsOf: $0) } }
    func u32(_ i: Int) -> UInt32 { self[i..<i + 4].reduce(0) { $0 << 8 | UInt32($1) } }
    func u64(_ i: Int) -> UInt64 { self[i..<i + 8].reduce(0) { $0 << 8 | UInt64($1) } }
}
