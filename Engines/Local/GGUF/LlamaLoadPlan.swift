import Foundation

/// How a GGUF file loads on this device, from the fit estimate. Never a refusal: the estimate is a guess and the phone is
/// the evidence (the operator ran a model it called too big), so llama.cpp always gets to try, and a failure names its
/// own cause. Where the estimate doubts the model, the context is small and a mixture of experts streams from storage,
/// the only way a file bigger than the budget can run.
struct LlamaLoadPlan: Equatable, Sendable {
    var context: Int
    var streamsFromStorage: Bool
    /// The estimate said it will not fit; it loads anyway.
    var doubted: Bool

    static let doubtedContext = 2048

    static func make(_ estimate: FitEstimate, profile: ModelMemoryProfile) -> LlamaLoadPlan {
        let doubted = estimate.verdict == .wontFit
        return LlamaLoadPlan(
            context: doubted ? min(max(profile.trainedContext, FitPlanner.minContext), doubtedContext) : estimate.context,
            streamsFromStorage: estimate.streamsFromStorage || (doubted && profile.activeFraction != nil),
            doubted: doubted)
    }
}


/// The llama.cpp context a reply runs in. It stays loaded between replies (agent v2 U11) with the plan's size, so it holds
/// no more KV than the fit plan counted.
struct LlamaContextShape: Equatable, Sendable {
    var size: Int
    /// n_batch and n_ubatch.
    var batch: Int

    static let textBatch = 512
    /// A photo is read in one batch, so a context for photos takes this many, or the largest photo when it needs more.
    static let photoBatch = 1024

    /// `cap` leaves room for the image reader; `largestImage` is set for a prompt with photos.
    static func make(planned: Int, cap: Int?, largestImage: Int?) -> LlamaContextShape {
        let size = min(planned, cap ?? planned)
        let batch = largestImage.map { max(photoBatch, $0) } ?? textBatch
        return LlamaContextShape(size: size, batch: min(batch, size))
    }

    /// A context made for a photo bigger than `photoBatch` is freed after its reply.
    var isKept: Bool { batch <= Self.photoBatch }

    /// A kept context serves the next reply when it has the same size and a batch at least as big.
    func serves(_ wanted: LlamaContextShape) -> Bool {
        size == wanted.size && batch >= wanted.batch
    }

    /// The next size to try when the system cannot allocate this one.
    func halved() -> LlamaContextShape {
        let size = max(FitPlanner.minContext, size / 2 / FitPlanner.contextStep * FitPlanner.contextStep)
        return LlamaContextShape(size: size, batch: min(batch, size))
    }
}
