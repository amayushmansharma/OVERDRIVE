import Darwin
import Foundation
import OverdriveCore

public enum CLIWriter {
    public static func writeStdoutLine(_ text: String) throws {
        let data = Data((text + "\n").utf8)
        let ok = data.withUnsafeBytes { rawBuf -> Bool in
            guard let ptr = rawBuf.baseAddress else { return true }
            let written = Darwin.write(STDOUT_FILENO, ptr, data.count)
            return written == data.count
        }
        if !ok {
            throw OverdriveError.outputSerializationFailure("Failed writing to stdout (errno=\(errno))")
        }
    }

    public static func writeStderrLine(_ text: String) {
        let data = Data((text + "\n").utf8)
        data.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress else { return }
            _ = Darwin.write(STDERR_FILENO, ptr, data.count)
        }
    }
}

public final class SafeOutputFileWriter: @unchecked Sendable {
    private let fd: Int32

    public init(path: String) throws {
        let resolved = URL(fileURLWithPath: path).standardizedFileURL.path
        if resolved.contains("/Library/Containers/com.cdprojektred.cyberpunk") || resolved.hasSuffix(".app") {
            throw OverdriveError.permissionDenied("Refusing to write telemetry output inside game or app bundle directories")
        }
        var st = stat()
        if lstat(resolved, &st) == 0 {
            throw OverdriveError.invalidArgument("Output file already exists (will not overwrite by default): \(resolved)")
        }
        let opened = Darwin.open(resolved, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard opened >= 0 else {
            throw OverdriveError.outputSerializationFailure("Cannot create output file \(resolved) (errno=\(errno))")
        }
        self.fd = opened
    }

    deinit {
        Darwin.close(fd)
    }

    public func writeLine(_ line: String) throws {
        let data = Data((line + "\n").utf8)
        let ok = data.withUnsafeBytes { rawBuf -> Bool in
            guard let ptr = rawBuf.baseAddress else { return true }
            return Darwin.write(fd, ptr, data.count) == data.count
        }
        if !ok {
            throw OverdriveError.outputSerializationFailure("Write to output file failed (errno=\(errno))")
        }
    }
}
