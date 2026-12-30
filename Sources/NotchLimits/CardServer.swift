import Foundation
import NotchLimitsCore
import Observation

/// Takes cards from other programs over a Unix socket (docs/api.md). Everything
/// runs on the main thread on purpose: a hung panel stops answering, and the
/// programs bring their menu bar icons back.
@MainActor @Observable
final class CardServer {
    private(set) var cards: [Card] = []

    @ObservationIgnored private var registry = CardRegistry()
    @ObservationIgnored private var clients: [Int32: Client] = [:]
    @ObservationIgnored private var listener: DispatchSourceRead?

    private struct Client {
        let source: DispatchSourceRead
        var buffer = Data()
    }

    private static let maxLine = 256 * 1024

    static let socketURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/NotchLimits/notch.sock")

    /// Another copy may still hold the socket (a relaunch, a debug build): keep trying.
    func start() {
        // SO_NOSIGPIPE cannot be set on a connection whose program has already gone.
        signal(SIGPIPE, SIG_IGN)
        guard listener == nil, !listen() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
    }

    func send(_ item: String, _ value: ActionValue? = nil, to card: Card.ID) {
        guard let fd = registry.owner(of: card) else { return }
        write(.action(item: item, value: value), to: Int32(fd))
    }

    private func listen() -> Bool {
        let folder = Self.socketURL.deletingLastPathComponent().path
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        chmod(folder, 0o700)

        guard !Self.withSocket({ Darwin.connect($0, $1, $2) == 0 ? $0 : nil }, keep: false) else { return false }
        unlink(Self.socketURL.path)
        var bound: Int32 = -1
        guard Self.withSocket({ fd, address, length in
            guard bind(fd, address, length) == 0, Darwin.listen(fd, 16) == 0 else { return nil }
            bound = fd
            return fd
        }, keep: true) else {
            NSLog("NotchLimits: card socket: \(String(cString: strerror(errno)))")
            return false
        }
        let fd = bound
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.accept(from: fd) }
        }
        source.resume()
        listener = source
        return true
    }

    /// Opens a socket and runs `body` with the card address; closes it unless kept.
    private static func withSocket(_ body: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32?, keep: Bool) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = socketURL.path
        let fits = withUnsafeMutableBytes(of: &address.sun_path) { raw in
            guard path.utf8.count < raw.count else { return false }
            raw.copyBytes(from: path.utf8)
            return true
        }
        let ok = fits && withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) != nil
            }
        }
        if !ok || !keep { close(fd) }
        return ok
    }

    private func accept(from listener: Int32) {
        while true {
            let fd = Darwin.accept(listener, nil, nil)
            guard fd >= 0 else { return }
            _ = fcntl(fd, F_SETFL, O_NONBLOCK)
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.read(fd) }
            }
            source.setCancelHandler { close(fd) }
            clients[fd] = Client(source: source)
            source.resume()
        }
    }

    private func read(_ fd: Int32) {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        let count = Darwin.read(fd, &chunk, chunk.count)
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        guard count > 0 else { return drop(fd) }
        clients[fd]?.buffer.append(contentsOf: chunk[0..<count])

        while let buffer = clients[fd]?.buffer, let end = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<end])
            clients[fd]?.buffer = Data(buffer[(end + 1)...])
            if line.isEmpty { continue }
            let reply = registry.receive(line, from: Int(fd))
            publish()
            write(reply, to: fd)
        }
        if let left = clients[fd]?.buffer.count, left > Self.maxLine { drop(fd) }
    }

    private func write(_ reply: CardReply, to fd: Int32) {
        guard clients[fd] != nil else { return }
        let data = reply.line
        // A program that does not read its replies must not block the panel.
        if data.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) != data.count { drop(fd) }
    }

    private func drop(_ fd: Int32) {
        clients.removeValue(forKey: fd)?.source.cancel()
        registry.disconnect(Int(fd))
        publish()
    }

    private func publish() {
        if cards != registry.cards { cards = registry.cards }
    }
}
