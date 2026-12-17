import Synchronization
@testable import Canica

extension ErgoGeometry {
    /// The mesh of every part, with its occlusion.
    static func generate(voxel: Float = 0.8) -> [ErgoPart: MeshData] {
        var meshes: [ErgoPart: MeshData] = [:]
        _ = build(voxel: voxel) { meshes[$0] = $1 }
        return meshes
    }
}

extension FrameBuffer {
    /// The pixel at a position, as 0xAARRGGBB.
    func pixel(_ x: Int, _ y: Int) -> UInt32 { pixels[y * width + x] }
}

/// Holds whoever waits on it until the test opens it.
final class Gate: Sendable {
    private let state = Mutex<(isOpen: Bool, waiters: [CheckedContinuation<Void, Never>])>((false, []))

    func wait() async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                if state.isOpen { return true }
                state.waiters.append(continuation)
                return false
            }
            if ready { continuation.resume() }
        }
    }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume() }
    }
}
