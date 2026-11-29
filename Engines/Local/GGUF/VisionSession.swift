import Foundation
import llama

/// A prompt with photos, tokenized by `mtmd` and ready to be read by a llama.cpp context.
final class PreparedVision: @unchecked Sendable {
    /// Keeps the image reader alive while its chunks are.
    private let session: VisionSession
    private let chunks: OpaquePointer
    private let bitmaps: [OpaquePointer]
    /// The prompt cell by cell, each photo a span with its id: what the kept context compares with (agent v2 U11, U13).
    /// A cell per token, not per position: models with M-RoPE (Qwen) give a photo far fewer positions than tokens.
    let ledger: KVLedger
    /// Where each chunk starts in `ledger`. mtmd reads a chunk whole, so the prompt can be read from these cells only.
    let chunkStarts: [Int]
    /// Cells of the largest photo: a photo is read in one batch.
    let largestImage: Int
    /// The largest context that leaves room for the image reader, nil when nothing limits it.
    let contextCap: Int?

    fileprivate init(session: VisionSession, chunks: OpaquePointer, bitmaps: [OpaquePointer], contextCap: Int?) {
        self.session = session
        self.chunks = chunks
        self.bitmaps = bitmaps
        self.contextCap = contextCap
        var ledger = KVLedger()
        var starts: [Int] = []
        var largest = 0
        for index in 0..<mtmd_input_chunks_size(chunks) {
            let chunk = mtmd_input_chunks_get(chunks, index)
            starts.append(ledger.tokens.count)
            if mtmd_input_chunk_get_type(chunk) == MTMD_INPUT_CHUNK_TYPE_TEXT {
                var count = 0
                let tokens = mtmd_input_chunk_get_tokens_text(chunk, &count)
                ledger.tokens += UnsafeBufferPointer(start: tokens, count: count)
            } else {
                let count = mtmd_input_chunk_get_n_tokens(chunk)
                // A photo without an id must never match another, so it gets one of its own.
                let id = mtmd_input_chunk_get_id(chunk).map { String(cString: $0) } ?? UUID().uuidString
                ledger.append(image: id, count: count, nPos: Int(mtmd_input_chunk_get_n_pos(chunk)))
                largest = max(largest, count)
            }
        }
        self.ledger = ledger
        self.chunkStarts = starts
        self.largestImage = largest
    }

    deinit {
        mtmd_input_chunks_free(chunks)
        for bitmap in bitmaps { mtmd_bitmap_free(bitmap) }
    }

    /// Encodes the photos and decodes the prompt from cell `start`, one of `chunkStarts`. Only the last position produces
    /// logits.
    func evaluate(context llamaContext: OpaquePointer, batchSize: Int, from start: Int) throws {
        var past = llama_pos(ledger.position(at: start))
        for (index, chunkStart) in chunkStarts.enumerated() where chunkStart >= start {
            var next: llama_pos = 0
            let status = mtmd_helper_eval_chunk_single(
                session.context, llamaContext, mtmd_input_chunks_get(chunks, index), past, 0, Int32(batchSize),
                index == chunkStarts.count - 1, &next)
            guard status == 0 else { throw GGUFError.imageEncodeFailed(status) }
            past = next
        }
    }
}

/// llama.cpp's multimodal context for one model and one projector file. Loading it reads the projector (hundreds of MB).
final class VisionSession: @unchecked Sendable {
    fileprivate let context: OpaquePointer

    init(projectorPath: String, model: OpaquePointer) throws {
        var params = mtmd_context_params_default()
        #if targetEnvironment(simulator)
        params.use_gpu = false
        #endif
        params.print_timings = false
        params.warmup = false
        params.n_threads = Int32(max(1, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))
        guard let created = mtmd_init_from_file(projectorPath, model, params) else {
            throw GGUFError.projectorLoadFailed((projectorPath as NSString).lastPathComponent)
        }
        context = created
    }

    deinit {
        mtmd_free(context)
    }

    /// Reads the photos and tokenizes `text`, which holds one `marker` per photo.
    func prepare(text: String, addSpecial: Bool, images: [ScaledPhoto], contextCap: Int?) throws -> PreparedVision {
        var bitmaps: [OpaquePointer] = []
        func release() { for bitmap in bitmaps { mtmd_bitmap_free(bitmap) } }
        for photo in images {
            let data = photo.data
            let made = data.withUnsafeBytes { raw -> mtmd_helper_bitmap_wrapper in
                mtmd_helper_bitmap_init_from_buf(
                    context, raw.bindMemory(to: UInt8.self).baseAddress, data.count, false, mtmd_helper_init_opt_default())
            }
            guard let bitmap = made.bitmap else {
                release()
                throw GGUFError.imageUnreadable
            }
            // The id tells this photo from any other with the same token count (agent v2 U13).
            mtmd_bitmap_set_id(bitmap, photo.id)
            bitmaps.append(bitmap)
        }
        guard let chunks = mtmd_input_chunks_init() else {
            release()
            throw GGUFError.imageEncodeFailed(-1)
        }
        let status: Int32 = text.withCString { cString in
            var input = mtmd_input_text(
                text: cString, text_len: Int(strlen(cString)), add_special: addSpecial, parse_special: true)
            let pointers: [OpaquePointer?] = bitmaps
            return pointers.withUnsafeBufferPointer { buffer in
                mtmd_tokenize(context, chunks, &input, buffer.baseAddress, buffer.count)
            }
        }
        guard status == 0 else {
            mtmd_input_chunks_free(chunks)
            release()
            throw GGUFError.imageEncodeFailed(status)
        }
        return PreparedVision(session: self, chunks: chunks, bitmaps: bitmaps, contextCap: contextCap)
    }
}
