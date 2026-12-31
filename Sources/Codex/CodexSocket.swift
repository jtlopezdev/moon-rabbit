// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Darwin
import Foundation

/// A request connects only to the app server launched for this pane. The
/// directory is private. Check the kernel's peer identity before sending data.
/// All blocking calls run on a worker, never on the main actor.
struct CodexEndpoint: Sendable {
    let path: String
    let server: pid_t

    // Darwin has no atomic close-on-exec socket option. Create and mark
    // the descriptor in one turn of the same actor that launches PTY jobs.
    // Connection, handshakes and all traffic stay on the request worker.
    @MainActor
    func prepareSocket() throws -> FileHandle {
        try Task.checkCancellation()
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw EvidenceIssue.unavailable }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let flags = fcntl(descriptor, F_GETFD, 0)
        guard flags >= 0, fcntl(descriptor, F_SETFD, flags | FD_CLOEXEC) == 0
        else { throw EvidenceIssue.unavailable }
        return file
    }

    func connect(_ file: FileHandle) throws {
        let descriptor = file.fileDescriptor
        try configure(descriptor, SO_NOSIGPIPE, Int32(1))
        try configure(descriptor, SO_SNDTIMEO, timeval(tv_sec: 1, tv_usec: 0))
        try configure(descriptor, SO_RCVTIMEO, timeval(tv_sec: 1, tv_usec: 0))
        try connectSocket(descriptor)
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout.size(ofValue: pid))
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0,
            pid == server, pid > 0
        else { throw EvidenceIssue.unavailable }
    }

    private func configure<T>(_ fd: Int32, _ key: Int32, _ option: T) throws {
        let result = withUnsafeBytes(of: option) {
            setsockopt(fd, SOL_SOCKET, key, $0.baseAddress, socklen_t($0.count))
        }
        guard result == 0 else { throw EvidenceIssue.unavailable }
    }

    private func connectSocket(_ fd: Int32) throws {
        var address = sockaddr_un()
        let length = MemoryLayout.size(ofValue: address)
        address.sun_len = UInt8(length)
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            throw EvidenceIssue.unavailable
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(length))
            }
        }
        guard result == 0 else { throw EvidenceIssue.unavailable }
    }
}

final class CodexSocket {
    private let file: FileHandle
    private let deadline = ContinuousClock.now + .seconds(4)

    init(_ file: FileHandle) throws {
        self.file = file
        try upgrade()
    }

    func write(_ bytes: Data) throws {
        guard ContinuousClock.now < deadline else { throw EvidenceIssue.unavailable }
        try file.write(contentsOf: bytes)
    }

    func read(_ count: Int) throws -> Data {
        var bytes = Data()
        while bytes.count < count {
            guard ContinuousClock.now < deadline,
                let part = try file.read(upToCount: count - bytes.count), !part.isEmpty
            else { throw EvidenceIssue.unavailable }
            bytes.append(part)
        }
        return bytes
    }
}

// Codex serves WebSockets on a Unix socket. Accept only a local HTTP
// upgrade and complete, uncompressed text replies. No redirects, fragments,
// unsolicited events or connection reuse across operations.
extension CodexSocket {
    func upgrade() throws {
        let key = Data(randomBytes(16)).base64EncodedString()
        let request = [
            "GET / HTTP/1.1", "Host: localhost", "Upgrade: websocket", "Connection: Upgrade",
            "Sec-WebSocket-Key: \(key)", "Sec-WebSocket-Version: 13", "", "",
        ]
        try write(Data(request.joined(separator: "\r\n").utf8))
        var header = Data()
        while !header.suffix(4).elementsEqual([13, 10, 13, 10]) {
            guard header.count < 2048 else { throw EvidenceIssue.unavailable }
            header.append(try read(1))
        }
        try verify(header, key: key)
    }

    private func verify(_ header: Data, key: String) throws {
        // RFC 6455 §4.2.2 specifies SHA-1 for the upgrade response.
        let challenge = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let accept = Data(Insecure.SHA1.hash(data: Data(challenge.utf8))).base64EncodedString()
        guard let reply = String(data: header, encoding: .ascii),
            reply.hasPrefix("HTTP/1.1 101 ")
        else { throw EvidenceIssue.unavailable }
        let fields = reply.components(separatedBy: "\r\n").dropFirst()
        func values(_ field: String) -> [String] {
            fields.filter { $0.lowercased().hasPrefix(field) }.map {
                String($0.dropFirst(field.count))
            }
        }
        guard values("sec-websocket-accept: ") == [accept],
            values("upgrade: ").map({ $0.lowercased() }) == ["websocket"],
            values("connection: ").map({ $0.lowercased() }) == ["upgrade"]
        else { throw EvidenceIssue.unavailable }
    }

    private func randomBytes(_ count: Int) -> [UInt8] {
        (0..<count).map { _ in UInt8.random(in: .min ... .max) }
    }

    func send(_ packet: Data) throws {
        guard packet.count <= 16_384 else { throw EvidenceIssue.limit }
        var frame = Data([0x81])
        if packet.count < 126 {
            frame.append(UInt8(packet.count) | 0x80)
        } else {
            frame.append(contentsOf: [0xfe, UInt8(packet.count >> 8), UInt8(packet.count & 255)])
        }
        let mask = randomBytes(4)
        frame.append(contentsOf: mask)
        for (index, byte) in packet.enumerated() { frame.append(byte ^ mask[index % 4]) }
        try write(frame)
    }

    func receive(limit: Int) throws -> Data {
        let header = try read(2)
        guard header[0] == 0x81, header[1] < 128 else { throw EvidenceIssue.unavailable }
        let count = try messageSize(header[1])
        guard count <= limit else { throw EvidenceIssue.limit }
        return try read(count)
    }

    private func messageSize(_ byte: UInt8) throws -> Int {
        guard byte >= 126 else { return Int(byte) }
        let count = try read(byte == 126 ? 2 : 8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        guard count <= 65_536 else { throw EvidenceIssue.limit }
        return Int(count)
    }
}
