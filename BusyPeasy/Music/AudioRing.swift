import CoreAudio
import Foundation
import Synchronization

/// A lock-free queue of mono samples between the audio thread and the analysis queue.
/// One writer (the audio callback), one reader. The memory is allocated once; nothing here locks or allocates after `init`.
nonisolated final class AudioRing: @unchecked Sendable {
    let capacity: Int
    private let mask: Int
    private let storage: UnsafeMutablePointer<Float>
    /// Samples written and samples read since the start; they only grow.
    private let written = Atomic<Int>(0)
    private let consumed = Atomic<Int>(0)
    /// How many times the audio callback ran, and how many blocks were thrown away because the reader was late.
    private let calls = Atomic<Int>(0)
    private let drops = Atomic<Int>(0)

    /// `capacity` is rounded up to a power of two.
    init(capacity: Int = 1 << 15) {
        var size = 1024
        while size < capacity { size <<= 1 }
        self.capacity = size
        mask = size - 1
        storage = .allocate(capacity: size)
        storage.initialize(repeating: 0, count: size)
    }

    deinit { storage.deallocate() }

    var callbackCount: Int { calls.load(ordering: .relaxed) }
    var droppedBlocks: Int { drops.load(ordering: .relaxed) }

    // MARK: Writer (audio thread)

    /// Mixes the Float32 channels of the last `tail` buffers of `list` (all of them when `tail` is 0) to mono and appends the result.
    /// Real-time safe: plain loops over preallocated memory.
    func append(_ list: UnsafePointer<AudioBufferList>, tail: Int) {
        calls.add(1, ordering: .relaxed)
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        let total = buffers.count
        guard total > 0 else { return }
        let first = tail > 0 && tail < total ? total - tail : 0

        var frames = Int.max
        var channels = 0
        var index = first
        while index < total {
            let buffer = buffers[index]
            let count = Int(buffer.mNumberChannels)
            if count > 0, buffer.mData != nil {
                frames = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * count))
                channels += count
            }
            index += 1
        }
        guard channels > 0, frames > 0, frames != Int.max, frames <= capacity else { return }

        let start = written.load(ordering: .relaxed)
        let used = start - consumed.load(ordering: .acquiring)
        guard capacity - used >= frames else {
            drops.add(1, ordering: .relaxed)
            return
        }

        let gain = 1 / Float(channels)
        var fresh = true
        index = first
        while index < total {
            let buffer = buffers[index]
            index += 1
            let count = Int(buffer.mNumberChannels)
            guard count > 0, let data = buffer.mData else { continue }
            let source = data.assumingMemoryBound(to: Float.self)
            var channel = 0
            while channel < count {
                var frame = 0
                if fresh {
                    while frame < frames {
                        storage[(start &+ frame) & mask] = source[frame &* count &+ channel] * gain
                        frame &+= 1
                    }
                    fresh = false
                } else {
                    while frame < frames {
                        storage[(start &+ frame) & mask] += source[frame &* count &+ channel] * gain
                        frame &+= 1
                    }
                }
                channel += 1
            }
        }
        written.store(start &+ frames, ordering: .releasing)
    }

    /// Appends ready mono samples. Same thread rules as the audio callback; used by tests.
    func append(_ samples: UnsafeBufferPointer<Float>) {
        calls.add(1, ordering: .relaxed)
        let start = written.load(ordering: .relaxed)
        let used = start - consumed.load(ordering: .acquiring)
        guard samples.count <= capacity - used else {
            drops.add(1, ordering: .relaxed)
            return
        }
        for (i, value) in samples.enumerated() { storage[(start &+ i) & mask] = value }
        written.store(start &+ samples.count, ordering: .releasing)
    }

    // MARK: Reader (analysis queue)

    /// Copies up to `limit` waiting samples into `out` and returns how many.
    func read(into out: UnsafeMutablePointer<Float>, limit: Int) -> Int {
        let start = consumed.load(ordering: .relaxed)
        let count = min(limit, written.load(ordering: .acquiring) - start)
        guard count > 0 else { return 0 }
        let offset = start & mask
        let head = min(count, capacity - offset)
        out.update(from: storage + offset, count: head)
        if head < count { (out + head).update(from: storage, count: count - head) }
        consumed.store(start &+ count, ordering: .releasing)
        return count
    }

    /// Throws away everything that is waiting.
    func discard() {
        consumed.store(written.load(ordering: .acquiring), ordering: .releasing)
    }
}
