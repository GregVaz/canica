import CoreGraphics
import Darwin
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
        return Slab(pointer: base.bindMemory(to: T.self, capacity: count), count: count)
    }
}

/// A fixed run of trivial values that several threads may fill at once, each in its own part.
/// There is no bounds check in release builds: callers stay inside `count`.
struct Slab<T>: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<T>
    let count: Int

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
        (pointer + range.lowerBound).update(repeating: value, count: range.count)
    }
}

/// Scratch memory that the bands of one picture borrow and give back, so that no more than one
/// piece per running thread is ever alive. `release` unmaps what is idle.
final class ScratchPool: Sendable {
    private let idle = Mutex<[PageMemory]>([])

    func borrow(bytes: Int) -> PageMemory? {
        let reused = idle.withLock { pieces -> PageMemory? in
            guard let index = pieces.firstIndex(where: { $0.byteCount >= bytes }) else { return nil }
            return pieces.remove(at: index)
        }
        return reused ?? PageMemory(bytes: bytes)
    }

    func giveBack(_ piece: PageMemory) {
        idle.withLock { $0.append(piece) }
    }

    func release() {
        idle.withLock { $0.removeAll() }
    }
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
