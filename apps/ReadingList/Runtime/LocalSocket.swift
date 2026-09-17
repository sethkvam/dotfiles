#if os(macOS)
import Foundation
import Darwin

enum LocalSocket {
    static let limit = 8 * 1024 * 1024
    static func address(_ path: String) throws -> sockaddr_un {
        var value = sockaddr_un()
        value.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: value.sun_path) else { throw LibraryError.storage("socket path") }
        withUnsafeMutableBytes(of: &value.sun_path) { destination in destination.copyBytes(from: bytes) }
        value.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return value
    }
    static func descriptor() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LibraryError.storage("socket") }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 60, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }
    static func write(_ data: Data, to fd: Int32) throws {
        let bytes = data + Data([10])
        try bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw LibraryError.storage("socket write") }
                offset += count
            }
        }
    }
    static func read(from fd: Int32) throws -> Data {
        var result = Data(), buffer = [UInt8](repeating: 0, count: 8192)
        while result.count < limit {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw LibraryError.storage("collector disconnected") }
            if let newline = buffer.prefix(count).firstIndex(of: 10) { result.append(contentsOf: buffer[..<newline]); return result }
            result.append(contentsOf: buffer.prefix(count))
        }
        throw LibraryError.storage("socket message limit")
    }
    static func request(_ request: ServiceRequest, root: URL) throws -> ServiceReply {
        let fd = try descriptor(); defer { close(fd) }
        var addr = try address(root.appendingPathComponent("library.sock").path)
        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw LibraryError.storage("collector unavailable") }
        try write(JSONEncoder().encode(request), to: fd)
        return try JSONDecoder().decode(ServiceReply.self, from: read(from: fd))
    }
}

#if !MAC_CLIENT
final class SocketServer: @unchecked Sendable {
    private let fd: Int32
    private let lockFD: Int32
    private let service: ReadingService
    init(root: URL, service: ReadingService) throws {
        self.service = service
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        lockFD = Darwin.open(root.appendingPathComponent("collector.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { throw LibraryError.storage("collector already running") }
        fd = try LocalSocket.descriptor()
        let path = root.appendingPathComponent("library.sock").path
        unlink(path)
        var addr = try LocalSocket.address(path)
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else { throw LibraryError.storage("collector bind") }
    }
    func start() {
        DispatchQueue.global(qos: .utility).async { [self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { continue }
                var uid: uid_t = 0, gid: gid_t = 0
                guard getpeereid(client, &uid, &gid) == 0, uid == geteuid() else { close(client); continue }
                // Bounded timeout prevents an incomplete same-user request blocking the queue.
                var timeout = timeval(tv_sec: 10, tv_usec: 0)
                setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                var yes: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
                do {
                    let request = try JSONDecoder().decode(ServiceRequest.self, from: LocalSocket.read(from: client))
                    Task {
                        let response = await service.handle(request)
                        try? LocalSocket.write(JSONEncoder().encode(response), to: client)
                        close(client)
                        if request.command == "handoff", response.error == nil { exit(0) }
                    }
                } catch { close(client) }
            }
        }
    }
}
#endif
#endif
