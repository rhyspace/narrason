import Foundation

/// Offline P1/P2 shell: no URLSession, filesystem, Keychain, Node or provider calls.
/// Never emits script/audio/completed, so this probe cannot publish fake history.
public actor LocalEngineBackend: NarrationBackend {
    public nonisolated let kind = NarrationBackendKind.local

    private struct Run {
        let token: UUID
        let continuation: AsyncStream<NarrationEvent>.Continuation
        let worker: Task<Void, Never>
    }
    private var runs: [UUID: Run] = [:]

    public init() {}

    public func events(for request: NarrationRequestSnapshot) async -> AsyncStream<NarrationEvent> {
        // This stub emits at most three events. Production audio needs an explicit
        // bounded, lossless backpressure design before this can carry PCM.
        let (stream, continuation) = AsyncStream<NarrationEvent>.makeStream(bufferingPolicy: .bufferingOldest(3))
        func reject(_ code: NarrationFailure.Code, _ message: String) -> AsyncStream<NarrationEvent> {
            continuation.yield(.init(requestID: request.requestID, payload: .error(.init(code: code, message: message))))
            continuation.finish()
            return stream
        }
        guard runs[request.requestID] == nil else {
            return reject(.duplicateRequest, "该 requestID 已在运行。")
        }
        guard request.semanticsVersion == NarrationRequestSnapshot.currentSemanticsVersion else {
            return reject(.unsupportedSemantics, "不支持的执行语义版本。")
        }
        guard !request.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return reject(.invalidRequest, "输入内容不能为空。")
        }

        let token = UUID()
        continuation.yield(.init(requestID: request.requestID, payload: .accepted(backend: kind)))
        continuation.onTermination = { [weak self] _ in
            Task { await self?.terminate(requestID: request.requestID, token: token) }
        }
        // Keep the backend alive until its finite probe finishes, even if the
        // caller only retains the returned stream.
        let worker = Task {
            do { try await Task.sleep(for: .milliseconds(100)) }
            catch { return }
            self.finishProbe(requestID: request.requestID, token: token)
        }
        runs[request.requestID] = Run(token: token, continuation: continuation, worker: worker)
        return stream
    }

    public func cancel(requestID: UUID) async {
        terminate(requestID: requestID, token: nil)
    }

    private func terminate(requestID: UUID, token: UUID?) {
        if let token, runs[requestID]?.token != token { return }
        guard let run = runs.removeValue(forKey: requestID) else { return }
        run.worker.cancel()
        run.continuation.yield(.init(requestID: requestID, payload: .error(.init(
            code: .cancelled, message: "本次请求已取消。"
        ))))
        run.continuation.finish()
    }

    private func finishProbe(requestID: UUID, token: UUID) {
        guard runs[requestID]?.token == token else { return }
        guard let run = runs.removeValue(forKey: requestID) else { return }
        run.continuation.yield(.init(requestID: requestID, payload: .progress(stage: .preparing, semanticChunkIndex: nil)))
        run.continuation.yield(.init(requestID: requestID, payload: .error(.init(
            code: .localEngineNotImplemented,
            message: "本地引擎壳已接通；人物路由、口播改写和 Qwen TTS 尚未实现。本次未生成音频。"
        ))))
        run.continuation.finish()
    }
}
