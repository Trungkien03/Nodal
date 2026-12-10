import Foundation
import NodalCRDT

/// Vị trí trong log: segment + byte offset. Snapshot lưu vị trí này để chỉ phát lại phần sau nó.
public struct LogPosition: Sendable, Codable, Comparable, Hashable {
    public var segment: Int
    public var offset: UInt64

    public init(segment: Int, offset: UInt64) {
        self.segment = segment
        self.offset = offset
    }

    public static let start = LogPosition(segment: 1, offset: 0)

    public static func < (a: LogPosition, b: LogPosition) -> Bool {
        (a.segment, a.offset) < (b.segment, b.offset)
    }
}

/// Log op chỉ ghi nối thêm (TDD §3.3). Mỗi bản ghi là một transaction:
///
///     [UInt32 độ dài][UInt32 CRC32][payload JSON của [Operation]]   (little endian)
///
/// Bản ghi cuối bị cắt dở hoặc sai CRC (app bị tắt giữa chừng) được cắt bỏ khi mở.
/// TODO: payload nhị phân gọn hơn JSON; nén segment cũ khi đã snapshot + đồng bộ.
final class OpLog {
    static let segmentLimit: UInt64 = 4 << 20

    let directory: URL
    private var handle: FileHandle?
    private(set) var end: LogPosition
    private var dirty = false

    /// Mở log, đọc mọi bản ghi từ `position`, cắt phần đuôi hỏng.
    /// `apply` nhận op của từng bản ghi cùng vị trí ngay sau bản ghi đó.
    init(directory: URL, replayFrom position: LogPosition, into apply: ([Operation], LogPosition) -> Void) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        end = try Self.read(directory, from: position, repair: true, into: apply)
    }

    /// Mọi op trong log, theo thứ tự ghi (để gửi cho người mới vào phiên cộng tác).
    func allOperations() throws -> [Operation] {
        try sync()
        var out: [Operation] = []
        _ = try Self.read(directory, from: .start, repair: false) { ops, _ in out.append(contentsOf: ops) }
        return out
    }

    private static func read(_ directory: URL, from position: LogPosition, repair: Bool,
                             into apply: ([Operation], LogPosition) -> Void) throws -> LogPosition {
        let segments = try segmentNumbers(in: directory)
        var end = LogPosition(segment: segments.last ?? 1, offset: 0)
        let decoder = JSONDecoder()

        for segment in segments where segment >= position.segment {
            let url = Self.url(directory, segment)
            let data = try Data(contentsOf: url)
            var offset = segment == position.segment ? Int(position.offset) : 0
            while offset + 8 <= data.count {
                let length = Int(data.readUInt32(at: offset)), crc = data.readUInt32(at: offset + 4)
                let body = offset + 8
                guard body + length <= data.count,
                      CRC32.checksum(data[body ..< body + length]) == crc,
                      let ops = try? decoder.decode([Operation].self, from: data[body ..< body + length])
                else { break }
                offset = body + length
                apply(ops, LogPosition(segment: segment, offset: UInt64(offset)))
            }
            if repair, offset < data.count, segment == segments.last {
                // Đuôi hỏng: cắt để lần ghi sau nối vào chỗ hợp lệ.
                let h = try FileHandle(forWritingTo: url)
                try h.truncate(atOffset: UInt64(offset))
                try h.close()
            }
            end = LogPosition(segment: segment, offset: UInt64(max(offset, 0)))
        }
        return end
    }

    /// Ghi một bản ghi; trả về vị trí ngay sau nó.
    @discardableResult
    func append(_ ops: [Operation]) throws -> LogPosition {
        guard !ops.isEmpty else { return end }
        let payload = try JSONEncoder().encode(ops)
        var record = Data(capacity: payload.count + 8)
        record.appendUInt32(UInt32(payload.count))
        record.appendUInt32(CRC32.checksum(payload))
        record.append(payload)

        if end.offset > 0, end.offset + UInt64(record.count) > Self.segmentLimit {
            try sync()
            try handle?.close()
            handle = nil
            end = LogPosition(segment: end.segment + 1, offset: 0)
        }
        let h = try openHandle()
        try h.write(contentsOf: record)
        end.offset += UInt64(record.count)
        dirty = true
        return end
    }

    /// fsync xuống đĩa (TDD §5: tối đa 1 giây một lần).
    func sync() throws {
        guard dirty, let handle else { return }
        try handle.synchronize()
        dirty = false
    }

    func close() throws {
        try sync()
        try handle?.close()
        handle = nil
    }

    private func openHandle() throws -> FileHandle {
        if let handle { return handle }
        let url = Self.url(directory, end.segment)
        if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        }
        let h = try FileHandle(forWritingTo: url)
        try h.seek(toOffset: end.offset)
        handle = h
        return h
    }

    static func url(_ directory: URL, _ segment: Int) -> URL {
        directory.appending(path: String(format: "%06d.log", segment))
    }

    static func segmentNumbers(in directory: URL) throws -> [Int] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            .compactMap { $0.hasSuffix(".log") ? Int($0.dropLast(4)) : nil }
            .sorted()
    }
}

extension Data {
    func readUInt32(at offset: Int) -> UInt32 {
        let i = startIndex + offset
        return UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }

    mutating func appendUInt32(_ v: UInt32) {
        append(contentsOf: [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24)])
    }
}
