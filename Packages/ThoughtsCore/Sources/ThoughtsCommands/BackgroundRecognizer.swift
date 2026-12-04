import Foundation
import ThoughtsCore

actor BackgroundRecognizer {
  private var running: Task<Void, Never>?

  func wait(
    upTo limit: Duration?, in environment: CommandEnvironment
  ) async throws -> Int {
    guard let recognizer = environment.recognizer else { return 0 }
    let (_, index, sync) = try environment.open(recognizer: recognizer)
    let deadline = limit.map { ContinuousClock.now.advanced(by: $0) }
    if let running { await Self.finish(running, by: deadline) }
    if running == nil, try index.unreadImages() > 0 {
      let pass = Task {
        await Self.recognize(sync)
        running = nil
      }
      running = pass
      await Self.finish(pass, by: deadline)
    }
    return try index.unreadImages()
  }

  private static func recognize(_ sync: IndexSync) async {
    await withCheckedContinuation { done in
      DispatchQueue.global(qos: .userInitiated).async {
        _ = try? sync.recognizePending()
        done.resume()
      }
    }
  }

  private static func finish(
    _ pass: Task<Void, Never>, by deadline: ContinuousClock.Instant?
  ) async {
    guard let deadline else { return await pass.value }
    let (stream, done) = AsyncStream<Void>.makeStream()
    let finished = Task {
      await pass.value
      done.finish()
    }
    let expired = Task {
      try? await Task.sleep(until: deadline)
      done.finish()
    }
    for await _ in stream {}
    finished.cancel()
    expired.cancel()
  }
}
