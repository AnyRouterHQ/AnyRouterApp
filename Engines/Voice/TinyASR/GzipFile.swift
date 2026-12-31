import Foundation
import zlib

enum GzipFile {
    /// The unpacked copy of a `.gz` file, beside it. Made once: it is written under another name and moved into place,
    /// so a stop half way leaves nothing that looks complete.
    static func unpacked(_ source: URL) throws -> URL {
        let target = source.deletingPathExtension()
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) { return target }
        let partial = target.appendingPathExtension("part")
        fm.createFile(atPath: partial.path, contents: nil)
        let output = try FileHandle(forWritingTo: partial)
        defer {
            try? output.close()
            try? fm.removeItem(at: partial)
        }
        guard let input = gzopen(source.path, "rb") else { throw corrupt(source) }
        defer { gzclose(input) }
        var buffer = [UInt8](repeating: 0, count: 1 << 18)
        while true {
            let read = buffer.withUnsafeMutableBytes { gzread(input, $0.baseAddress, UInt32($0.count)) }
            if read < 0 { throw corrupt(source) }
            if read == 0 { break }
            try output.write(contentsOf: buffer.prefix(Int(read)))
        }
        // A cut-off file reads to the end without an error from gzread.
        var status: Int32 = Z_OK
        _ = gzerror(input, &status)
        guard status == Z_OK || status == Z_STREAM_END else { throw corrupt(source) }
        try fm.moveItem(at: partial, to: target)
        return target
    }

    private static func corrupt(_ source: URL) -> VoiceError {
        .audioFailed("\(source.lastPathComponent) is damaged. Delete the model and download it again.")
    }
}
