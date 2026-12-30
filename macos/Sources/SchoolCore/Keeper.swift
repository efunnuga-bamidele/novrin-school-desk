import CryptoKit
import Foundation

/// The file on the disk. Every method may be called from any thread, one at a time.
public final class Keeper: @unchecked Sendable {
    public enum Loaded: Equatable, Sendable {
        case fresh, document(Document)
        /// It has a password.
        case locked
        /// Data were saved here before, but the file is gone.
        case missing
        /// The file is there and stays as it is.
        case trouble(Trouble), unreadable(String)
    }
    public struct Saved: Equatable, Sendable {
        /// Another program had changed the file; that one is kept here.
        public var elsewhere: URL?
        /// Something beside the file could not be written.
        public var warning: String?
        public var bytes = 0
    }
    public struct Copy: Equatable, Sendable, Identifiable {
        public let url: URL, stamp: String
        public var id: String { url.lastPathComponent }
    }
    public static let ending = "novrinschool"

    public let folder: URL
    public var file: URL { folder.appendingPathComponent("school.\(Self.ending)") }
    public var earlier: URL { folder.appendingPathComponent("Earlier versions", isDirectory: true) }
    private let now: @Sendable () -> Date, zone: @Sendable () -> TimeZone, rounds: UInt32
    private let turn = NSRecursiveLock()
    /// What the file held when this app last read or wrote it.
    private var known: SHA256Digest?
    /// Says that data were saved here once, also when the file is gone before the first earlier version.
    private static let mark = ".used"
    private var mayWrite = false, lastCopy: Date?, claimed: Int32 = -1, lastRevision: Int?, lock: Lock?
    /// The last version of another program that was kept, so that it is not kept again with every try.
    private var foreign: (digest: SHA256Digest, url: URL)?

    public init(folder: URL, rounds: UInt32 = Lock.usualRounds, now: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current }) {
        (self.folder, self.rounds, self.now, self.zone) = (folder, rounds, now, zone)
    }
    deinit { if claimed >= 0 { close(claimed) } }
    public var isProtected: Bool { turn.withLock { lock != nil } }

    /// False when another running app has this folder.
    public func claim() throws -> Bool {
        try turn.withLock {
            guard claimed < 0 else { return true }
            try make(folder)
            let f = open(folder.appendingPathComponent(".lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
            guard f >= 0 else { throw Self.fault() }
            guard flock(f, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                close(f)
                if code == EWOULDBLOCK { return false }
                throw Refusal(String(cString: strerror(code)))
            }
            claimed = f
            // Half files that a crash left behind: nothing names them
            for place in [folder, earlier] { for n in (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? [] where n.hasPrefix(".half-") { try? FileManager.default.removeItem(at: place.appendingPathComponent(n)) } }
            return true
        }
    }

    // MARK: Reading

    public func load() -> Loaded { reading { (_, data) in
        if Lock.isProtected(data) { try Lock.check(data); return .locked }
        let d = try FileFormat.decode(data)
        (known, mayWrite, lock) = (SHA256.hash(data: data), true, nil)
        return .document(d)
    } }
    /// Slow on purpose.
    public func unlock(_ password: String) -> Loaded { reading { (_, data) in
        guard Lock.isProtected(data) else { let d = try FileFormat.decode(data); (known, mayWrite, lock) = (SHA256.hash(data: data), true, nil); return .document(d) }
        let (plain, l) = try Lock.open(data, password: password), d = try FileFormat.decode(plain)
        (known, mayWrite, lock) = (SHA256.hash(data: data), true, l)
        return .document(d)
    } }
    private func reading(_ body: (URL, Data) throws -> Loaded) -> Loaded {
        turn.withLock {
            (mayWrite, lastRevision, known, lock) = (false, nil, nil, nil)
            do {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                let wasUsed = !copies().isEmpty || names.contains(Self.mark) || names.contains { n in Self.kept.contains(where: n.hasPrefix) }
                guard let data = try read(file, most: Limits.file) else { mayWrite = !wasUsed; return wasUsed ? .missing : .fresh }
                return try body(file, data)
            } catch let t as Trouble { return .trouble(t) } catch { return .unreadable(error.localizedDescription) }
        }
    }
    public func fits(_ password: String) -> Bool { turn.withLock { lock }?.fits(password) ?? true }

    // MARK: Writing

    /// As it goes into the file, a safe copy too.
    public func pack(_ d: Document) throws -> Data {
        do throws(Refusal) { try Check.document(d) } catch { throw Refusal("The data has a mistake and is not written: \(error.text)") }
        let plain = try FileFormat.encode(d), l = turn.withLock { lock }
        guard plain.count <= Limits.file - 1_000 else { throw Refusal("There is more data than fits into the file.") }
        return try l?.seal(plain) ?? plain
    }
    public func save(_ d: Document, revision: Int) throws -> Saved {
        try turn.withLock {
            guard mayWrite else { throw Refusal("The file on the disk could not be read, so it is not overwritten.") }
            // A slow save never lands after a newer one
            if let last = lastRevision, revision < last { return Saved() }
            let data = try pack(d)
            var result = Saved(bytes: data.count)
            let there = try read(file, most: nil)
            if let there, SHA256.hash(data: there) != known {
                let digest = SHA256.hash(data: there)
                let kept: URL
                if let f = foreign, f.digest == digest, FileManager.default.fileExists(atPath: f.url.path) { kept = f.url } else {
                    kept = free("school changed elsewhere")
                    try Self.write(try shut(there), to: kept)
                    foreign = (digest, kept)
                }
                result.elsewhere = kept
            }
            let isTime = lastCopy.map { abs(now().timeIntervalSince($0)) >= 3600 } ?? true
            if isTime, let there, there != data { do { try keep(try shut(there)) } catch { result.warning = "The older copy could not be written: \(error.localizedDescription)" } }
            try make(folder)
            try Self.write(data, to: file.resolvingSymlinksInPath())
            // From here on it is on the disk
            (known, lastRevision) = (SHA256.hash(data: data), revision)
            let sign = folder.appendingPathComponent(Self.mark)
            if !FileManager.default.fileExists(atPath: sign.path) { do { try Self.write(Data(), to: sign) } catch { result.warning = result.warning ?? "A small file beside the data could not be written: \(error.localizedDescription)" } }
            return result
        }
    }

    /// Sets, changes or ends (nil) the password. The file first, then the older copies. Gives back the names of those that could not be written anew.
    public func protect(_ password: String?, _ d: Document, revision: Int) throws -> (left: [String], saved: Saved) {
        try turn.withLock {
            // `save` would leave out an older state, and with it the password
            if let last = lastRevision, revision < last { throw Refusal("The data changed just now. Try again.") }
            let old = lock
            lock = try password.map { try Lock(password: $0, rounds: rounds) }
            // The state before is of the old kind; it is not kept once more
            let stamp = lastCopy
            lastCopy = now()
            let saved: Saved
            do { saved = try save(d, revision: revision) } catch { (lock, lastCopy) = (old, stamp); throw error }
            lastCopy = stamp
            return (again(old), saved)
        }
    }
    /// Waits for what is being written on another thread.
    public func finishWriting() { turn.withLock {} }
    /// Older copies that are still open to read, though the file has a password: after a crash in the middle.
    public func finishProtecting() -> [String] { turn.withLock { lock == nil ? [] : again(nil, onlyPlain: true) } }
    /// With a password, nothing is put beside the file that everybody can read.
    private func shut(_ data: Data) throws -> Data { Lock.isProtected(data) ? data : try lock?.seal(data) ?? data }
    /// What was set aside or came from another program. Byte for byte, also when it is damaged: ending the password gives it back as it was.
    private func others() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { u in Self.kept.contains(where: u.lastPathComponent.hasPrefix) && u.pathExtension == Self.ending }.sorted { $0.path < $1.path }
    }
    private static let kept = ["school damaged ", "school changed elsewhere "]
    private func again(_ old: Lock?, onlyPlain: Bool = false) -> [String] {
        (copies().map(\.url) + others()).compactMap { url in
            do {
                guard let data = try read(url, most: Limits.file) else { return nil }
                if onlyPlain, Lock.isProtected(data) { return nil }
                let plain = Lock.isProtected(data) ? try (old ?? { throw Trouble.password }()).open(data) : data
                try Self.write(try lock?.seal(plain) ?? plain, to: url)
                return nil
            } catch { return url.deletingPathExtension().lastPathComponent }
        }
    }

    /// The user goes on without a damaged file. It is renamed, never deleted. A newer one stays. Nil when there is no file.
    @discardableResult public func setAside() throws -> URL? {
        try turn.withLock {
            var there: stat = stat()
            if lstat(file.path, &there) != 0, errno == ENOENT { (known, mayWrite, lastRevision) = (nil, true, nil); return nil }
            if let data = try? read(file, most: Limits.file) {
                do throws(Trouble) { if Lock.isProtected(data) { try Lock.check(data) } else { _ = try FileFormat.decode(data) } } catch { if case .newer = error { throw Refusal("The file is from a newer version and stays where it is.") } }
            }
            let kept = free("school damaged")
            guard renamex_np(file.path, kept.path, UInt32(RENAME_EXCL)) == 0 else { throw Self.fault() }
            (known, mayWrite, lastRevision, lock) = (nil, true, nil, nil)
            return kept
        }
    }

    // MARK: Older copies

    /// The file as it is now, before something takes its place.
    public func keepCopy() throws { try turn.withLock { if let d = try read(file, most: nil) { try keep(d) } } }
    private func keep(_ data: Data) throws {
        try make(earlier)
        try Self.write(data, to: free("school", in: earlier))
        lastCopy = now()
        try prune()
    }
    /// The newest first.
    public func copies() -> [Copy] {
        turn.withLock {
            ((try? FileManager.default.contentsOfDirectory(at: earlier, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
                let n = u.lastPathComponent, end = "." + Self.ending
                guard n.hasPrefix("school "), n.hasSuffix(end) else { return nil }
                let stamp = String(n.dropFirst(7).dropLast(end.count))
                guard stamp.count >= 19, Day(text: String(stamp.prefix(10))) != nil else { return nil }
                return Copy(url: u, stamp: stamp)
            }.sorted { $0.stamp.compare($1.stamp, options: .numeric) == .orderedDescending }
        }
    }
    /// A copy of any kind. Throws `Trouble.password` when it needs another password than the one in use.
    public func read(_ u: URL, password: String? = nil) throws -> Document {
        guard let data = try read(u, most: Limits.file) else { throw Refusal("This copy is no longer there.") }
        guard Lock.isProtected(data) else { return try FileFormat.decode(data) }
        if let l = turn.withLock({ lock }), let plain = try? l.open(data) { return try FileFormat.decode(plain) }
        guard let password else { try Lock.check(data); throw Trouble.password }
        return try FileFormat.decode(Lock.open(data, password: password).0)
    }
    /// The newest 6, and the last of each of the latest 8 days.
    private func prune() throws {
        let all = copies()
        var days: [String] = [], keep = Set(all.prefix(6).map(\.id))
        for c in all where !days.contains(String(c.stamp.prefix(10))) && days.count < 8 { days.append(String(c.stamp.prefix(10))); keep.insert(c.id) }
        for c in all where !keep.contains(c.id) { try FileManager.default.removeItem(at: c.url) }
    }

    // MARK: The disk

    /// Nil when there is no such file. Never a pipe or a device, which could be read without end.
    private func read(_ u: URL, most: Int?) throws -> Data? {
        let f = open(u.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard f >= 0 else { if errno == ENOENT { return nil }; throw Self.fault() }
        let h = FileHandle(fileDescriptor: f, closeOnDealloc: true)
        var s = stat()
        guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { throw Refusal("“\(u.lastPathComponent)” is not a file.") }
        if let most, s.st_size > most { throw Trouble.damaged("it is too large.") }
        return try h.readToEnd() ?? Data()
    }
    private func make(_ u: URL) throws { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    private func free(_ name: String, in place: URL? = nil) -> URL {
        let c = Day.calendar(zone()).dateComponents([.hour, .minute, .second], from: now())
        let stamp = "\(Day(now(), in: zone()).text) \(Day.pad(c.hour ?? 0, 2)).\(Day.pad(c.minute ?? 0, 2)).\(Day.pad(c.second ?? 0, 2))"
        var n = 1
        while true {
            let u = (place ?? folder).appendingPathComponent("\(name) \(stamp)\(n == 1 ? "" : " \(n)").\(Self.ending)")
            if !FileManager.default.fileExists(atPath: u.path) { return u }
            n += 1
        }
    }
    /// Beside the file, on the disk for certain, read back, then in its place: a crash or a power cut leaves the old one or the new one.
    public static func write(_ data: Data, to u: URL) throws {
        let temporary = u.deletingLastPathComponent().appendingPathComponent(".half-\(UUID().uuidString)")
        let f = open(temporary.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard f >= 0 else { throw fault() }
        var isDone = false
        defer { if !isDone { unlink(temporary.path) } }
        do {
            defer { close(f) }
            try data.withUnsafeBytes { b in
                var at = 0
                while at < b.count {
                    let n = Darwin.write(f, b.baseAddress! + at, min(b.count - at, 1 << 24))
                    if n < 0 { if errno == EINTR { continue }; throw fault() }
                    at += n
                }
            }
            if fcntl(f, F_FULLFSYNC) != 0, fsync(f) != 0 { throw fault() }
            var at = 0, piece = [UInt8](repeating: 0, count: 1 << 20)
            while at < data.count {
                let n = pread(f, &piece, min(piece.count, data.count - at), off_t(at))
                if n < 0 { if errno == EINTR { continue }; throw fault() }
                guard n > 0, data.withUnsafeBytes({ memcmp($0.baseAddress! + at, piece, n) == 0 }) else { throw Refusal("The disk gave back something else than was written.") }
                at += n
            }
        }
        guard rename(temporary.path, u.path) == 0 else { throw fault() }
        isDone = true
        // The new name too, so that what was saved is there after a power cut
        let place = open(u.deletingLastPathComponent().path, O_RDONLY | O_CLOEXEC)
        if place >= 0 { if fcntl(place, F_FULLFSYNC) != 0 { fsync(place) }; close(place) }
    }
    private static func fault() -> any Error { Refusal(String(cString: strerror(errno))) }
}
