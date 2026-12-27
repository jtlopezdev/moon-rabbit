// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation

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
