import CoreGraphics
import Darwin
import Dispatch
import Foundation
import Synchronization

/// Page-aligned memory straight from the kernel. Unlike malloc, unmapping it gives every page back to
/// the system at once, which is what keeps the window from leaving megabytes behind when it closes.
///
/// This file is the only place that touches raw pointers. Everything else uses `Slab` and `FrameBuffer`.
final class PageMemory: @unchecked Sendable {
    let base: UnsafeMutableRawPointer
    let byteCount: Int

    init?(bytes: Int) {
        let page = Int(getpagesize())
        byteCount = max((bytes + page - 1) / page * page, page)
        let mapped = mmap(nil, byteCount, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0)
        guard let mapped, mapped != MAP_FAILED else { return nil }
        base = mapped
    }

    deinit { munmap(base, byteCount) }

    /// A typed view of the memory. The view must not outlive the `PageMemory`.
    func slab<T>(of type: T.Type, count: Int) -> Slab<T> {
        precondition(count * MemoryLayout<T>.stride <= byteCount)
        return Slab(pointer: base.bindMemory(to: T.self, capacity: count), count: count, owner: self)
    }
}

/// A fixed run of trivial values that several threads may fill at once, each in its own part.
/// There is no bounds check in release builds: callers stay inside `count`. It keeps its memory alive.
struct Slab<T>: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<T>
    let count: Int
    private let owner: PageMemory

    fileprivate init(pointer: UnsafeMutablePointer<T>, count: Int, owner: PageMemory) {
        self.pointer = pointer
        self.count = count
        self.owner = owner
    }

    subscript(index: Int) -> T {
        get {
            assert(index >= 0 && index < count)
            return pointer[index]
        }
        nonmutating set {
            assert(index >= 0 && index < count)
            pointer[index] = newValue
        }
    }

    func fill(_ value: T, in range: Range<Int>) {
        precondition(range.lowerBound >= 0 && range.upperBound <= count)
        (pointer + range.lowerBound).update(repeating: value, count: range.count)
    }

    /// A copy of the values in page memory of their own, for data that stays and is only read.
    init(copying values: [T]) {
        self.init(count: values.count)
        values.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { pointer.update(from: base, count: values.count) }
        }
    }

    /// Copies a run of values to a place in this slab.
    func copy(_ values: [T], to start: Int) {
        precondition(start >= 0 && start + values.count <= count)
        values.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { (pointer + start).update(from: base, count: values.count) }
        }
    }

    /// Copies the values of another slab to a place in this one.
    func copy(_ other: Slab<T>, to start: Int) {
        precondition(start >= 0 && start + other.count <= count)
        if other.count > 0 { (pointer + start).update(from: other.pointer, count: other.count) }
    }

    /// Room for `count` values, zeroed, in page memory of their own.
    init(count: Int) {
        guard let memory = PageMemory(bytes: count * MemoryLayout<T>.stride) else { fatalError("out of memory") }
        self = memory.slab(of: T.self, count: count)
    }
}

/// A run of trivial values that grows at the end, in page memory, so that building a large mesh
/// leaves nothing behind in the allocator.
final class PageBuffer<T> {
    private(set) var slab: Slab<T>
    private(set) var count = 0

    init(capacity: Int) { slab = Slab(count: max(capacity, 64)) }

    func append(_ value: T) {
        if count == slab.count {
            let bigger = Slab<T>(count: slab.count * 2)
            bigger.copy(slab, to: 0)
            slab = bigger
        }
        slab[count] = value
        count += 1
    }

    subscript(index: Int) -> T { slab[index] }

    /// The values so far, as an ordinary array.
    func array() -> [T] { Array(UnsafeBufferPointer(start: slab.pointer, count: count)) }
}

extension Slab: RandomAccessCollection {
    var startIndex: Int { 0 }
    var endIndex: Int { count }
}

/// Scratch memory that the bands of one picture borrow and give back. What a picture did not use is freed
/// when it ends, and no more pieces than there are workers are kept, so resizing never piles memory up.
/// `release` unmaps what is idle.
final class ScratchPool: Sendable {
    private struct State {
        var idle: [(piece: PageMemory, picture: Int)] = []
        var picture = 0
    }

    private let state = Mutex(State())
    private static let keptPieces = ProcessInfo.processInfo.activeProcessorCount + 4

    /// The smallest idle piece that is big enough, or a new one.
    func borrow(bytes: Int) -> PageMemory? {
        let reused = state.withLock { state -> PageMemory? in
            let fitting = state.idle.indices.filter { state.idle[$0].piece.byteCount >= bytes }
            guard let index = fitting.min(by: { state.idle[$0].piece.byteCount < state.idle[$1].piece.byteCount }) else { return nil }
            return state.idle.remove(at: index).piece
        }
        return reused ?? PageMemory(bytes: bytes)
    }

    func giveBack(_ piece: PageMemory) {
        state.withLock { $0.idle.append((piece, $0.picture)) }
    }

    /// Frees the idle pieces that this picture did not use, and the smallest ones beyond the limit.
    func finishPicture() {
        state.withLock { state in
            state.idle.removeAll { $0.picture != state.picture }
            if state.idle.count > Self.keptPieces {
                state.idle.sort { $0.piece.byteCount > $1.piece.byteCount }
                state.idle.removeLast(state.idle.count - Self.keptPieces)
            }
            state.picture += 1
        }
    }

    func release() {
        state.withLock { $0.idle.removeAll() }
    }

    var idleBytes: Int { state.withLock { $0.idle.reduce(0) { $0 + $1.piece.byteCount } } }
    var idleCount: Int { state.withLock { $0.idle.count } }
}

/// The finished picture: premultiplied BGRA, 8 bits per channel, in page memory. The `CGImage` made
/// from it reads the memory in place and unmaps it when the image goes away.
final class FrameBuffer: Sendable {
    let width: Int
    let height: Int
    let memory: PageMemory
    let pixels: Slab<UInt32>

    init?(width: Int, height: Int) {
        guard width > 0, height > 0, let memory = PageMemory(bytes: width * height * 4) else { return nil }
        self.width = width
        self.height = height
        self.memory = memory
        pixels = memory.slab(of: UInt32.self, count: width * height)
    }

    /// The pixel at a position, as 0xAARRGGBB.
    func pixel(_ x: Int, _ y: Int) -> UInt32 { pixels[y * width + x] }

    func makeImage() -> CGImage? {
        let owner = Unmanaged.passRetained(memory)
        guard let provider = CGDataProvider(dataInfo: owner.toOpaque(), data: memory.base, size: width * height * 4,
                                            releaseData: { info, _, _ in
                                                if let info { Unmanaged<PageMemory>.fromOpaque(info).release() }
                                            }) else {
            owner.release()
            return nil
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

enum Parallel {
    /// `body(0)`, `body(1)`, ... computed on all cores and collected in order. For plain values only.
    static func map<T>(count: Int, chunk: Int = 2048, _ body: @Sendable (Int) -> T) -> [T] {
        guard count > 0 else { return [] }
        // Without page memory to spare, the plain way still gives every value.
        guard let memory = PageMemory(bytes: count * MemoryLayout<T>.stride) else { return (0..<count).map(body) }
        let slab = memory.slab(of: T.self, count: count)
        DispatchQueue.concurrentPerform(iterations: (count + chunk - 1) / chunk) { block in
            for index in block * chunk..<min((block + 1) * chunk, count) { slab[index] = body(index) }
        }
        return Array(UnsafeBufferPointer(start: slab.pointer, count: count))
    }
}

enum MemoryRelief {
    /// Asks the allocator to give back the pages it keeps for freed memory.
    static func trim() { _ = malloc_zone_pressure_relief(nil, 0) }
}
