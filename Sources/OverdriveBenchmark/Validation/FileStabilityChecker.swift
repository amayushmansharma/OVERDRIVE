import Darwin
import Foundation
import OverdriveCore

public struct FileSnapshotMetadata: Sendable, Equatable {
    public let device: UInt64
    public let inode: UInt64
    public let sizeBytes: Int64
    public let mtimeSec: Int
    public let mtimeNsec: Int
}

/// File-descriptor-based stability checker using O_NOFOLLOW, fstat, bounded reads, and lstat path verification.
/// Limitation: Without mandatory kernel file locks (which we avoid so game files are never locked),
/// POSIX read() + fstat() cannot atomically prevent a concurrent writer inside the same sub-nanosecond
/// filesystem timestamp tick; re-checking both artifacts before returning further narrows the race window.
public enum FileStabilityChecker {
    public static func statRegularPath(atPath path: String) throws -> FileSnapshotMetadata {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            let err = errno
            if err == EACCES || err == EPERM {
                throw OverdriveError.permissionDenied("Access denied to \(path)")
            }
            throw OverdriveError.malformedBenchmark("Cannot stat file at \(path) (errno=\(err))")
        }
        let fileType = st.st_mode & S_IFMT
        if fileType == S_IFLNK {
            throw OverdriveError.malformedBenchmark("Symbolic links are not permitted for benchmark inputs: \(path)")
        }
        guard fileType == S_IFREG else {
            throw OverdriveError.malformedBenchmark("Expected regular file at \(path)")
        }
        return FileSnapshotMetadata(
            device: UInt64(st.st_dev),
            inode: UInt64(st.st_ino),
            sizeBytes: Int64(st.st_size),
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec
        )
    }

    public static func readStableUTF8(atPath path: String, maxBytes: Int64) throws -> (text: String, metadata: FileSnapshotMetadata) {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW)
        if fd < 0 {
            let err = errno
            if err == ELOOP {
                throw OverdriveError.malformedBenchmark("Symbolic links are not permitted (O_NOFOLLOW): \(path)")
            }
            if err == EACCES || err == EPERM {
                throw OverdriveError.permissionDenied("Access denied to \(path) (errno=\(err))")
            }
            throw OverdriveError.malformedBenchmark("Cannot open file at \(path) (errno=\(err))")
        }
        defer { Darwin.close(fd) }

        var stPre = stat()
        guard fstat(fd, &stPre) == 0 else {
            throw OverdriveError.malformedBenchmark("fstat failed on \(path) (errno=\(errno))")
        }
        guard (stPre.st_mode & S_IFMT) == S_IFREG else {
            throw OverdriveError.malformedBenchmark("Expected regular file at \(path)")
        }
        guard Int64(stPre.st_size) <= maxBytes else {
            throw OverdriveError.malformedBenchmark("File exceeds maximum allowed size (\(stPre.st_size) > \(maxBytes) bytes): \(path)")
        }

        let metaPre = FileSnapshotMetadata(
            device: UInt64(stPre.st_dev),
            inode: UInt64(stPre.st_ino),
            sizeBytes: Int64(stPre.st_size),
            mtimeSec: stPre.st_mtimespec.tv_sec,
            mtimeNsec: stPre.st_mtimespec.tv_nsec
        )

        var buffer = Data()
        if stPre.st_size > 0 {
            buffer.reserveCapacity(Int(stPre.st_size))
        }
        let chunkSize = 65_536
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        var totalRead: Int64 = 0

        while true {
            let n = chunk.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(fd, base, chunkSize)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw OverdriveError.permissionDenied("Read failed on \(path) (errno=\(errno))")
            }
            if n == 0 { break }
            totalRead += Int64(n)
            if totalRead > maxBytes {
                throw OverdriveError.malformedBenchmark("File grew beyond maximum size (\(maxBytes) bytes) during read: \(path)")
            }
            buffer.append(contentsOf: chunk[0..<n])
        }

        var stPost = stat()
        guard fstat(fd, &stPost) == 0 else {
            throw OverdriveError.fileChangedDuringParsing("Post-read fstat failed on \(path)")
        }
        let metaPost = FileSnapshotMetadata(
            device: UInt64(stPost.st_dev),
            inode: UInt64(stPost.st_ino),
            sizeBytes: Int64(stPost.st_size),
            mtimeSec: stPost.st_mtimespec.tv_sec,
            mtimeNsec: stPost.st_mtimespec.tv_nsec
        )
        let metaPath = try statRegularPath(atPath: path)
        guard metaPre == metaPost && metaPre == metaPath && totalRead == metaPost.sizeBytes else {
            throw OverdriveError.fileChangedDuringParsing("File metadata, size, or directory identity changed while reading \(path)")
        }

        let cleanData: Data
        if buffer.count >= 3 && buffer[0] == 0xEF && buffer[1] == 0xBB && buffer[2] == 0xBF {
            cleanData = buffer.dropFirst(3)
        } else {
            cleanData = buffer
        }
        guard let text = String(data: cleanData, encoding: .utf8) else {
            throw OverdriveError.malformedBenchmark("Unsupported file encoding (expected valid UTF-8): \(path)")
        }
        return (text, metaPost)
    }
}
