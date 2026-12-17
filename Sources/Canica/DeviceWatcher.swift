import CanicaCore
import Foundation
import IOKit
import os

/// Which registry entries belong to which supported mouse. One mouse can show up as several
/// `IOHIDDevice` services, so it stays connected until the last one is gone.
struct DeviceTracker {
    private var services: [UInt64: MouseModel] = [:]

    mutating func add(entryID: UInt64, model: MouseModel) { services[entryID] = model }
    mutating func remove(entryID: UInt64) { services[entryID] = nil }

    /// The first supported model, in `MouseModel.all` order, that has at least one service.
    var connected: MouseModel? {
        MouseModel.all.first { model in services.values.contains(model) }
    }
}

@MainActor protocol DeviceWatching: AnyObject {
    var onChange: ((MouseModel?) -> Void)? { get set }
    func start()
}

/// Watches for supported mice with IOKit matching notifications. It never opens the device.
@MainActor final class DeviceWatcher: DeviceWatching {
    var onChange: ((MouseModel?) -> Void)?

    private static let logger = Logger(subsystem: "io.github.gregvaz.canica", category: "devices")

    private var port: IONotificationPortRef?
    private var watched: [io_iterator_t: (model: MouseModel, added: Bool)] = [:]
    private var tracker = DeviceTracker()
    private var last: MouseModel?
    private var started = false

    func start() {
        guard !started, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        started = true
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(),
                           .commonModes)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for model in MouseModel.all {
            for productID in model.productIDs {
                arm(port, model, productID, notification: kIOFirstMatchNotification, added: true, refcon: refcon)
                arm(port, model, productID, notification: kIOTerminatedNotification, added: false, refcon: refcon)
            }
        }
    }

    // `self` lives as long as the app: the watcher is never stopped, so the unretained refcon is safe.
    private func arm(_ port: IONotificationPortRef, _ model: MouseModel, _ productID: Int,
                     notification: String, added: Bool, refcon: UnsafeMutableRawPointer) {
        guard let matching = IOServiceMatching("IOHIDDevice") else { return }
        let dictionary = matching as NSMutableDictionary
        dictionary[kIOHIDVendorIDKey] = model.vendorID
        dictionary[kIOHIDProductIDKey] = productID

        var iterator: io_iterator_t = 0
        let result = IOServiceAddMatchingNotification(
            port, notification, matching,
            { refcon, iterator in
                guard let refcon else { return }
                let watcher = Unmanaged<DeviceWatcher>.fromOpaque(refcon).takeUnretainedValue()
                MainActor.assumeIsolated { watcher.drain(iterator) }
            }, refcon, &iterator)
        guard result == KERN_SUCCESS else {
            Self.logger.error("Could not watch for \(model.name, privacy: .public): \(result)")
            return
        }
        watched[iterator] = (model, added)
        drain(iterator)
    }

    private func drain(_ iterator: io_iterator_t) {
        guard let (model, added) = watched[iterator] else { return }
        while case let service = IOIteratorNext(iterator), service != 0 {
            var entryID: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS {
                if added { tracker.add(entryID: entryID, model: model) } else { tracker.remove(entryID: entryID) }
            }
            IOObjectRelease(service)
        }
        let now = tracker.connected
        if now != last {
            last = now
            onChange?(now)
        }
    }
}
