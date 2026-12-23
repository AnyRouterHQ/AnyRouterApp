import Foundation
import llama
import Metal

struct LlamaResult: Sendable {
    var promptTokens: Int
    var completionTokens: Int
    /// Prompt tokens this request actually ran through the model (agent v2 U1). The kept context (U11) already holds the
    /// rest, so decoded over prompt is the measure of what it saved.
    var decodedTokens: Int
    /// "stop" when the model ended its answer, "length" when the token or context limit ended it.
    var finishReason: String
}

/// One loaded GGUF model (the weights) and the context it keeps between replies. The context is freed with the weights.
/// The llama.cpp calls here block, so call them off the main actor. Generations take turns at `GenerationGate`.
final class LlamaModel: @unchecked Sendable {
    private static let backend: Void = {
        // No llama.cpp logging: it can echo prompt text.
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
    }()

    private let model: OpaquePointer
    private let vocab: OpaquePointer
    private let name: String
    private let profile: ModelMemoryProfile
    /// The image reader, loaded the first time a photo comes in and kept while the weights are.
    private var vision: (path: String, session: VisionSession)?

    /// How llama.cpp keeps a model's memory, which decides what a kept context can reuse. A dense model resumes anywhere.
    /// A sliding-window model resumes only where its window is still held, and a recurrent or hybrid one only at the end,
    /// so they read the whole prompt again more often.
    enum CacheKind: String, Sendable { case dense, slidingWindow, hybrid }
    let cacheKind: CacheKind
    /// Positions the resume check looks back over: the sliding window of a model that has one, 0 for a dense or hybrid model
    /// (`KVReuse.checkedWindow`).
    private let slidingWindow: Int
    /// What each reply reused of the kept context, recorded only while `recordsReuse` is on (the model-smoke test).
    private struct ReuseRecord {
        static let span = 6
        let plan: KVReuse.Plan
        /// The first prompt cell read. The window check or a failed trim can move it back to 0.
        let start: Int
        let shared: Int
        let cachedCount: Int
        /// Up to `span` cells before `shared`, which the kept ledger and the prompt share, and up to `span` after it in each.
        let common: [llama_token]
        let cachedAfter: [llama_token]
        let nextAfter: [llama_token]

        init(plan: KVReuse.Plan, start: Int, cached: KVLedger, next: KVLedger) {
            let shared = KVReuse.commonPrefix(cached, next)
            self.plan = plan
            self.start = start
            self.shared = shared
            cachedCount = cached.tokens.count
            common = Array(next.tokens[max(0, shared - Self.span)..<shared])
            cachedAfter = Array(cached.tokens[shared..<min(cached.tokens.count, shared + Self.span)])
            nextAfter = Array(next.tokens[shared..<min(next.tokens.count, shared + Self.span)])
        }
    }
    /// Off in the app: a reply then records nothing.
    var recordsReuse = false
    private var lastReuse: ReuseRecord?

    /// The context kept between replies, so a reply reads only what its memory does not hold yet (agent v2 U11).
    private struct KeptContext {
        let pointer: OpaquePointer
        let shape: LlamaContextShape
        /// Empty while a prompt is being read, so a reply cut short there starts over.
        var ledger = KVLedger()
    }
    private var kept: KeptContext?
    /// Context size chosen from the memory this device can give: the largest that fits. A generation lowers it when the
    /// system cannot allocate that much, so the next one starts from what worked.
    private(set) var contextSize: Int
    /// How this model runs here, for the load record in Diagnostics: GPU layers or streamed, and the planned context.
    let loadPlan: String
    private let template: String?
    /// Which prompt formatter the template selects, decided once at load.
    private enum TemplateStyle {
        case gemma4, inkling, generic

        init(template: String?) {
            guard let template else { self = .generic; return }
            self = Gemma4Formatter.matches(template: template) ? .gemma4
                : InklingFormatter.matches(template: template) ? .inkling : .generic
        }
    }
    private let style: TemplateStyle
    /// The text of the vocabulary's BOS token (for example `<|begin_of_text|>`), nil when it has none.
    private let bosText: String?
    private let eosText: String?
    /// The template compiled once; nil when the model has none or it uses syntax the engine cannot compile.
    private let jinja: JinjaChatTemplate?
    private let thoughtChannel: (open: llama_token, close: llama_token)?
    /// Models whose reasoning is a span of special tokens (Inkling) get `<think>` tags written around it, so the
    /// reasoning row shows it apart from the answer.
    private let thinkingSpan: (open: llama_token, close: llama_token)?

    init(path: String) throws {
        _ = Self.backend
        let name = (path as NSString).lastPathComponent
        // The header tells how much memory the model needs. A file whose header cannot be read still loads, on an estimate.
        let fileBytes = ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
        let info = try? GGUFHeader.read(fileAt: URL(fileURLWithPath: path))
        let profile = info?.profile(fileBytes: fileBytes) ?? .estimated(fileBytes: fileBytes, trainedContext: 0)
        // The estimate plans the load; it never refuses one. It is a guess and the phone is the evidence: the operator ran
        // a model it called too big. llama.cpp tries, and a failure names its own cause (LlamaLoadLog: "mmap failed: …").
        // The address-space probe is not used here: Diagnostics shows it.
        let planning = LlamaLoadPlan.make(FitPlanner.estimate(profile, memory: DeviceMemory.current()), profile: profile)
        let planned = planning.context
        let streams = planning.streamsFromStorage
        var params = llama_model_default_params()
        // Weights are mapped from the file, not copied: pages are loaded on demand and can be dropped under pressure.
        // That is what lets a mixture-of-experts file larger than RAM run. Never mlock: the system must be able to evict.
        params.load_mode = LLAMA_LOAD_MODE_MMAP
        #if targetEnvironment(simulator)
        params.n_gpu_layers = 0
        let plan = streams ? "Simulator, CPU only (streamed on a phone)" : "Simulator, CPU only"
        #else
        let plan: String
        if streams {
            // A streamed model runs on the CPU alone, so only the experts in use are resident. Zero GPU layers is not
            // enough: with the Metal device in the list, llama.cpp still sends long prompts' matrix work to the GPU,
            // which copies weights into memory the system charges to the app. No GPU device (single-device mode with
            // no main GPU) rules that out, and no repacking keeps weights in the mapped file instead of copies.
            params.n_gpu_layers = 0
            params.split_mode = LLAMA_SPLIT_MODE_NONE
            params.main_gpu = -1
            params.use_extra_bufts = false
            plan = "streamed from storage, CPU only"
        } else {
            params.n_gpu_layers = GPUOffload.layers(
                blockCount: info?.blockCount ?? 0, fileBytes: fileBytes,
                gpuBudgetBytes: MTLCreateSystemDefaultDevice().map { Int64($0.recommendedMaxWorkingSetSize) })
            plan = "\(params.n_gpu_layers) of \((info?.blockCount ?? 0) + 1) layers on the GPU"
        }
        #endif
        LlamaLoadLog.begin()
        let loaded = llama_model_load_from_file(path, params)
        let log = LlamaLoadLog.end()
        guard let model = loaded else {
            throw GGUFError.loadFailed(name: name, reason: LlamaLoadLog.reason(from: log), log: LlamaLoadLog.trail(from: log))
        }
        guard let vocab = llama_model_get_vocab(model) else {
            llama_model_free(model)
            throw GGUFError.loadFailed(name: name, reason: "the file has no vocabulary")
        }
        self.model = model
        self.vocab = vocab
        self.name = name
        self.profile = profile
        self.contextSize = planned
        let window = Int(llama_model_n_swa(model))
        let kind: CacheKind = llama_model_is_recurrent(model) || llama_model_is_hybrid(model)
            ? .hybrid : window > 0 ? .slidingWindow : .dense
        self.cacheKind = kind
        self.slidingWindow = KVReuse.checkedWindow(window, kind: kind)
        self.loadPlan = "\(plan), \(planned)-token context" + (planning.doubted ? ", loaded although the fit estimate doubted it" : "")
        self.bosText = Self.specialPiece(llama_vocab_bos(vocab), vocab: vocab)
        self.eosText = Self.specialPiece(llama_vocab_eos(vocab), vocab: vocab)
        let template = llama_model_chat_template(model, nil).map { String(cString: $0) }
        self.template = template
        let style = TemplateStyle(template: template)
        self.style = style
        self.jinja = style == .generic ? template.flatMap { JinjaChatTemplate(source: $0) } : nil
        if style == .gemma4,
           let open = Self.specialToken("<|channel>", vocab: vocab), let close = Self.specialToken("<channel|>", vocab: vocab) {
            self.thoughtChannel = (open, close)
        } else {
            self.thoughtChannel = nil
        }
        if style == .inkling,
           let open = Self.specialToken(InklingFormatter.thinking, vocab: vocab),
           let close = Self.specialToken(InklingFormatter.endMessage, vocab: vocab) {
            self.thinkingSpan = (open, close)
        } else {
            self.thinkingSpan = nil
        }
    }

    private static func specialPiece(_ token: llama_token, vocab: OpaquePointer) -> String? {
        guard token >= 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 64)
        let count = llama_token_to_piece(vocab, token, &buffer, 64, 0, true)
        guard count > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The token id when `text` is exactly one special token of the vocabulary, else nil.
    static func specialToken(_ text: String, vocab: OpaquePointer) -> llama_token? {
        var token = llama_token(0)
        let count = llama_tokenize(vocab, text, Int32(text.utf8.count), &token, 1, false, true)
        return count == 1 ? token : nil
    }

    deinit {
        // The context and the image reader point into the model: free them first.
        dropContext()
        vision = nil
        llama_model_free(model)
    }

    /// The most context a prompt with photos can have, or nil for the planned size, when the projector needs room next to
    /// the weights. Throws when the projector does not fit at all.
    func imageContextCap(projectorPath: String) throws -> Int? {
        #if targetEnvironment(simulator)
        return nil
        #else
        var withProjector = profile
        withProjector.projectorBytes = ((try? FileManager.default.attributesOfItem(atPath: projectorPath)[.size]) as? NSNumber)?.int64Value ?? 0
        let memory = DeviceMemory.current()
        let projected = FitPlanner.imageInputEstimate(withProjector, memory: memory)
        guard let estimate = projected, estimate.verdict != .wontFit else {
            throw GGUFError.imagesWontFit(
                name: name, neededBytes: projected?.totalBytes ?? profile.fileBytes, availableBytes: memory.budgetBytes)
        }
        // The context was planned for the weights alone: leave room for the projector.
        return estimate.context
        #endif
    }

    /// Tokenizes `text` (one `VisionInput.defaultMarker` per photo) and the photos for this model, loading the projector
    /// at `projectorPath` first when it is not loaded. `contextCap` is what `imageContextCap` returned.
    func prepareImages(text: String, images: [ScaledPhoto], projectorPath: String, contextCap: Int?) throws -> PreparedVision {
        let session: VisionSession
        if let loaded = vision, loaded.path == projectorPath {
            session = loaded.session
        } else {
            vision = nil
            // The kept context was sized without the projector: free it before the projector loads.
            dropContext()
            session = try VisionSession(projectorPath: projectorPath, model: model)
            vision = (projectorPath, session)
        }
        return try session.prepare(
            text: text, addSpecial: PromptBuilder.addsSpecialTokens(to: text, bosText: bosText),
            images: images, contextCap: contextCap)
    }

    enum PromptPath: String, Sendable { case gemma4, inkling, jinja, native, chatML }

    /// The prompt in the model's own chat format, and which formatter produced it. In order: the Gemma 4 and Inkling
    /// formatters, the model's own template rendered with Jinja, llama.cpp's built-in list of templates, and ChatML as the last resort.
    /// `thinking` reaches the model's own template only.
    func format(_ messages: [PromptMessage], thinking: Bool) -> (path: PromptPath, text: String) {
        switch style {
        case .gemma4: return (.gemma4, Gemma4Formatter.format(messages))
        case .inkling: return (.inkling, InklingFormatter.format(messages))
        case .generic: break
        }
        if let rendered = jinja?.renderAsWritten(messages, bos: bosText, eos: eosText, thinking: thinking) { return (.jinja, rendered) }
        if let native = formatWithTemplate(messages) { return (.native, native) }
        return (.chatML, ChatMLFormatter.format(messages))
    }

    func formatPrompt(_ messages: [PromptMessage], thinking: Bool) -> String {
        format(messages, thinking: thinking).text
    }

    /// For each text: its token id when it is one special token, and whether generation stops on it.
    func stopReport(for texts: [String]) -> String {
        texts.map { text in
            guard let token = Self.specialToken(text, vocab: vocab) else { return "\(text): not a single token" }
            return "\(text): id \(token), \(llama_vocab_is_eog(vocab, token) ? "stops" : "does not stop")"
        }.joined(separator: "; ")
    }

    /// For the smoke report: what the last reply reused of the kept context. With `withText`, the text of the cells around
    /// the first one the kept ledger and the prompt do not share. Nil before a reply that `recordsReuse` recorded.
    func reuseReport(withText: Bool) -> String? {
        guard let record = lastReuse else { return nil }
        var line = "\(record.plan), read from cell \(record.start), shares \(record.shared) of \(record.cachedCount) kept cells"
        if record.shared == record.cachedCount { line += " (the kept ledger is a prefix of the prompt)" }
        guard withText else { return line }
        func text(_ tokens: [llama_token]) -> String {
            String(decoding: tokens.flatMap { $0 == KVLedger.imageCell ? Array("[photo]".utf8) : pieceBytes($0, special: true) }, as: UTF8.self)
        }
        let common = text(record.common)
        return line + "; kept …\(common)|\(text(record.cachedAfter))…; prompt …\(common)|\(text(record.nextAfter))…"
    }

    private func formatWithTemplate(_ messages: [PromptMessage]) -> String? {
        guard let template else { return nil }
        return Self.applyBuiltInTemplate(template, to: messages, addGenerationPrompt: true)
    }

    /// llama.cpp's built-in rendering of a template it knows. A static function of the template text: it needs no loaded model.
    static func applyBuiltInTemplate(_ template: String, to messages: [PromptMessage], addGenerationPrompt: Bool) -> String? {
        guard !messages.isEmpty else { return nil }
        let owned: [(role: UnsafeMutablePointer<CChar>, content: UnsafeMutablePointer<CChar>)] = messages.map {
            (strdup($0.role)!, strdup($0.content)!)
        }
        defer {
            for pair in owned {
                free(pair.role)
                free(pair.content)
            }
        }
        let chat = owned.map { llama_chat_message(role: UnsafePointer($0.role), content: UnsafePointer($0.content)) }
        let textBytes = messages.reduce(0) { $0 + $1.role.utf8.count + $1.content.utf8.count }
        var capacity = Int32(max(2048, textBytes * 2 + 256))
        var buffer = [CChar](repeating: 0, count: Int(capacity))
        var written = llama_chat_apply_template(template, chat, chat.count, addGenerationPrompt, &buffer, capacity)
        if written > capacity {
            capacity = written
            buffer = [CChar](repeating: 0, count: Int(capacity))
            written = llama_chat_apply_template(template, chat, chat.count, addGenerationPrompt, &buffer, capacity)
        }
        guard written > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(written)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    func tokenize(_ text: String) throws -> [llama_token] {
        let byteCount = text.utf8.count
        // Special tokens are parsed (the template writes them as text). BOS is added when the model wants one, unless the
        // template already wrote it.
        let addSpecial = PromptBuilder.addsSpecialTokens(to: text, bosText: bosText)
        var capacity = Int32(byteCount + 8)
        var tokens = [llama_token](repeating: 0, count: Int(capacity))
        var count = llama_tokenize(vocab, text, Int32(byteCount), &tokens, capacity, addSpecial, true)
        if count < 0 {
            capacity = -count
            tokens = [llama_token](repeating: 0, count: Int(capacity))
            count = llama_tokenize(vocab, text, Int32(byteCount), &tokens, capacity, addSpecial, true)
        }
        guard count >= 0 else { throw GGUFError.tokenizeFailed }
        return Array(tokens.prefix(Int(count)))
    }

    private func pieceBytes(_ token: llama_token, special: Bool = false) -> [UInt8] {
        var capacity: Int32 = 64
        var buffer = [CChar](repeating: 0, count: Int(capacity))
        var count = llama_token_to_piece(vocab, token, &buffer, capacity, 0, special)
        if count < 0 {
            capacity = -count
            buffer = [CChar](repeating: 0, count: Int(capacity))
            count = llama_token_to_piece(vocab, token, &buffer, capacity, 0, special)
        }
        return buffer.prefix(max(0, Int(count))).map { UInt8(bitPattern: $0) }
    }

    /// Runs the prompt and streams the answer through `emit`. Throws `CancellationError` when `isCancelled` turns true.
    func generate(
        promptTokens: [llama_token], params: GenerationParams, sampling: CatalogSampling? = nil, isCancelled: () -> Bool,
        onStep: ((ModelLoadTrace.Step, String?) -> Void)? = nil, emit: (String) -> Void
    ) throws -> LlamaResult {
        try generate(
            KVLedger(tokens: promptTokens), resumableAt: nil, cap: nil, largestImage: nil, params: params, sampling: sampling,
            isCancelled: isCancelled, onStep: onStep, emit: emit
        ) { context, batchSize, start in
            // Prefill in n_batch sized chunks; only the last token produces logits.
            var tokens = promptTokens
            var offset = start
            while offset < tokens.count {
                if isCancelled() { throw CancellationError() }
                let count = min(batchSize, tokens.count - offset)
                let first = offset
                let status = tokens.withUnsafeMutableBufferPointer { buffer in
                    llama_decode(context, llama_batch_get_one(buffer.baseAddress! + first, Int32(count)))
                }
                guard status == 0 else { throw GGUFError.decodeFailed(status) }
                offset += count
            }
        }
    }

    /// The answer to a prompt with photos. The photos and the text around them go through `mtmd`, which encodes each photo
    /// into the tokens the model reads.
    func generate(
        images prompt: PreparedVision, params: GenerationParams, sampling: CatalogSampling? = nil,
        isCancelled: () -> Bool, onStep: ((ModelLoadTrace.Step, String?) -> Void)? = nil, emit: (String) -> Void
    ) throws -> LlamaResult {
        try generate(
            prompt.ledger, resumableAt: prompt.chunkStarts, cap: prompt.contextCap, largestImage: prompt.largestImage,
            params: params, sampling: sampling, isCancelled: isCancelled, onStep: onStep, emit: emit
        ) { context, batchSize, start in
            try prompt.evaluate(context: context, batchSize: batchSize, from: start)
        }
    }

    /// Reads the prompt into the kept context, from the first cell its memory does not hold, then samples until the model
    /// stops. `prefill` reads the prompt from a cell on; `resumableAt`, when set, lists the cells it can start from.
    private func generate(
        _ next: KVLedger, resumableAt starts: [Int]?, cap: Int?, largestImage: Int?, params: GenerationParams,
        sampling: CatalogSampling?, isCancelled: () -> Bool, onStep: ((ModelLoadTrace.Step, String?) -> Void)?,
        emit: (String) -> Void, prefill: (_ context: OpaquePointer, _ batchSize: Int, _ start: Int) throws -> Void
    ) throws -> LlamaResult {
        let promptSize = next.tokens.count
        guard promptSize < contextSize else {
            throw GGUFError.promptTooLong(tokens: promptSize, limit: contextSize)
        }
        let (context, shape) = try keptContext(for: LlamaContextShape.make(planned: contextSize, cap: cap, largestImage: largestImage))
        defer { if !shape.isKept { dropContext() } }
        guard promptSize < shape.size else {
            throw GGUFError.promptTooLong(tokens: promptSize, limit: shape.size)
        }
        let cached = kept?.ledger ?? KVLedger()
        kept?.ledger = KVLedger()
        let plan = KVReuse.plan(cached: cached, next: next, resumableAt: starts)
        let start = resume(context, plan: plan, cached: cached)
        if recordsReuse { lastReuse = ReuseRecord(plan: plan, start: start, cached: cached, next: next) }
        onStep?(.contextReady, "\(shape.size)-token context, \(promptSize)-token prompt")
        let sampler = Self.makeSampler(params, topK: sampling?.topK ?? 40, minP: sampling?.minP ?? 0)
        defer { llama_sampler_free(sampler) }

        try prefill(context, shape.batch, start)
        var ledger = next
        defer { kept?.ledger = ledger }

        var generated = 0
        var reason = "length"
        var accumulator = UTF8Accumulator()
        var thought = ThoughtChannelFilter(open: thoughtChannel?.open, close: thoughtChannel?.close)
        var span = ThinkingSpanTagger(open: thinkingSpan?.open, close: thinkingSpan?.close)
        let limit = params.maxTokens ?? Int.max
        let clock = ContinuousClock()
        var firstTokenAt: ContinuousClock.Instant?
        while generated < limit {
            if isCancelled() { throw CancellationError() }
            var token = llama_sampler_sample(sampler, context, -1)
            if firstTokenAt == nil {
                firstTokenAt = clock.now
                onStep?(.firstToken, nil)
            }
            if llama_vocab_is_eog(vocab, token) {
                reason = "stop"
                break
            }
            generated += 1
            if let tag = span.tag(for: token) {
                if let text = accumulator.flush() { emit(text) }
                emit(tag)
            } else if thought.isVisible(token), let text = accumulator.append(pieceBytes(token)) {
                emit(text)
            }
            let status = withUnsafeMutablePointer(to: &token) { pointer in
                llama_decode(context, llama_batch_get_one(pointer, 1))
            }
            if status == 1 { break }
            guard status == 0 else {
                ledger = KVLedger()
                throw GGUFError.decodeFailed(status)
            }
            ledger.tokens.append(token)
        }
        if let tail = accumulator.flush() { emit(tail) }
        if let onStep {
            let decode = firstTokenAt.map { clock.now - $0 } ?? .zero
            let seconds = Double(decode.components.seconds) + Double(decode.components.attoseconds) / 1e18
            let rate = generated > 1 && seconds > 0 ? String(format: ", %.2f tokens/s", Double(generated - 1) / seconds) : ""
            onStep(.finished, "\(generated) tokens\(rate)")
        }
        return LlamaResult(
            promptTokens: promptSize, completionTokens: generated, decodedTokens: promptSize - start, finishReason: reason)
    }

    /// The kept context when it serves `wanted`, else a new one. The old one is freed first, so two never take memory at
    /// once. When the system cannot allocate the planned size, halve it until it can.
    private func keptContext(for wanted: LlamaContextShape) throws -> (OpaquePointer, LlamaContextShape) {
        if let kept, kept.shape.serves(wanted) { return (kept.pointer, kept.shape) }
        dropContext()
        var contextParams = llama_context_default_params()
        let threads = Int32(max(1, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))
        contextParams.n_threads = threads
        contextParams.n_threads_batch = threads
        var attempt = wanted
        var created: OpaquePointer?
        while true {
            contextParams.n_ctx = UInt32(attempt.size)
            contextParams.n_batch = UInt32(attempt.batch)
            contextParams.n_ubatch = UInt32(attempt.batch)
            created = llama_init_from_model(model, contextParams)
            if created != nil || attempt.size <= FitPlanner.minContext { break }
            attempt = attempt.halved()
        }
        guard let created else { throw GGUFError.contextFailed }
        // Remember a smaller context only when the system forced it, not when a cap for photos set it.
        if attempt.size < wanted.size { contextSize = attempt.size }
        kept = KeptContext(pointer: created, shape: attempt)
        return (created, attempt)
    }

    /// Puts the memory at the plan's reuse point and returns the first prompt cell still to read.
    private func resume(_ context: OpaquePointer, plan: KVReuse.Plan, cached: KVLedger) -> Int {
        let memory = llama_get_memory(context)
        var start = 0
        switch plan {
        case .append(let from):
            start = from
        case .trim(let to):
            // A recurrent or hybrid model cannot drop part of its state. It says so, and the prompt is read again.
            if llama_memory_seq_rm(memory, 0, llama_pos(cached.position(at: to)), -1) { start = to }
        case .reset:
            break
        }
        // A sliding-window layer keeps only its last window, which the next token must still find (llama-server's check).
        if start > 0, slidingWindow > 0,
           Int(llama_memory_seq_pos_min(memory, 0)) > max(0, cached.position(at: start) - slidingWindow) {
            start = 0
        }
        if start == 0 { llama_memory_clear(memory, true) }
        return start
    }

    private func dropContext() {
        if let kept { llama_free(kept.pointer) }
        kept = nil
    }

    /// `topK` 0 and `minP` 0 leave those filters out.
    private static func makeSampler(_ params: GenerationParams, topK: Int, minP: Double) -> UnsafeMutablePointer<llama_sampler> {
        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())!
        if params.temperature <= 0 {
            llama_sampler_chain_add(chain, llama_sampler_init_greedy())
        } else {
            if topK > 0 { llama_sampler_chain_add(chain, llama_sampler_init_top_k(Int32(clamping: topK))) }
            llama_sampler_chain_add(chain, llama_sampler_init_top_p(Float(params.topP), 1))
            if minP > 0 { llama_sampler_chain_add(chain, llama_sampler_init_min_p(Float(minP), 1)) }
            llama_sampler_chain_add(chain, llama_sampler_init_temp(Float(params.temperature)))
            llama_sampler_chain_add(chain, llama_sampler_init_dist(UInt32.random(in: .min ... .max)))
        }
        return chain
    }
}
