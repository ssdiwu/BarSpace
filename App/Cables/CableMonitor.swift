import Foundation
import IOKit
import Observation
import BarSpaceCore
import BarSpaceSystem

/// All iterator callbacks run on the main queue. Initial draining only arms
/// the notifications. Never treat devices already connected on launch as new.
private func drainCableEvents(_ iterator: io_iterator_t) {
    while true {
        let service = IOIteratorNext(iterator)
        guard service != 0 else { return }
        IOObjectRelease(service)
    }
}

private func cableRegistryChanged(_ ref: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    drainCableEvents(iterator)
    guard let ref else { return }
    let observer = Unmanaged<CableMonitor>.fromOpaque(ref).takeUnretainedValue()
    MainActor.assumeIsolated { observer.changed() }
}

@MainActor @Observable final class CableMonitor {
    private(set) var ports: [CablePort] = []
    private(set) var failed = false
    private(set) var monitoring = false
    private(set) var loading = false
    private(set) var enabled = false
    @ObservationIgnored private var delivery: ((IslandNotice) -> Void)?
    @ObservationIgnored private var baseline: Set<Int>?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var port: IONotificationPortRef?
    @ObservationIgnored private var tokens: [io_iterator_t] = []
    @ObservationIgnored private let reader: @Sendable () throws -> [CablePort]
    private let observe: Bool

    init(observe: Bool = true, read: @escaping @Sendable () throws -> [CablePort] = CablePorts.read) {
        self.observe = observe
        self.reader = read
    }

    func configure(active: Bool, notify: ((IslandNotice) -> Void)?, opening: Bool = false) {
        let newSubscription = delivery == nil && notify != nil
        if newSubscription { baseline = nil }
        delivery = active ? notify : nil
        guard active != enabled else {
            if active && (opening || newSubscription) { refresh() }
            return
        }
        enabled = active
        if active {
            if observe { subscribe() }
            refresh()
        } else {
            job?.cancel()
            job = nil
            if let port {
                IONotificationPortSetDispatchQueue(port, nil)
                for token in tokens { IOObjectRelease(token) }
                tokens.removeAll()
                IONotificationPortDestroy(port)
                self.port = nil
            }
            monitoring = false
            baseline = nil
            ports = []
            failed = false
            loading = false
        }
    }

    private func subscribe() {
        guard let source = IONotificationPortCreate(kIOMainPortDefault) else { return }
        port = source
        IONotificationPortSetDispatchQueue(source, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let classes = ["IOPortTransportComponentCCUSBPDSOP", "IOPortTransportComponentCCUSBPDSOPp",
                       "IOPortFeaturePowerSource", "IOPortTransportStateDisplayPort", "IOUSBHostDevice"]
        for name in classes {
            for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                guard IOServiceAddMatchingNotification(source, kind, IOServiceMatching(name),
                    cableRegistryChanged, context, &iterator) == KERN_SUCCESS else { continue }
                tokens.append(iterator)
                drainCableEvents(iterator)
            }
        }
        monitoring = tokens.count == 2 * classes.count
    }

    fileprivate func changed() { refresh(settling: true) }

    func refresh(settling: Bool = false) {
        guard enabled else { return }
        job?.cancel()
        loading = true
        job = Task { [weak self, reader] in
            // PD, video, and USB services arrive independently during a single hot plug.
            if settling { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let read = Task.detached(priority: .utility) { Result { try reader() } }
            let result = await withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }
            guard !Task.isCancelled, let self, enabled else { return }
            loading = false
            switch result {
            case .failure:
                ports = []
                failed = true
                baseline = nil
            case .success(let snapshot):
                failed = false
                ports = snapshot
                let attached = Set(snapshot.lazy.filter(\.connected).map(\.id))
                let newPort = baseline.flatMap { attached.subtracting($0).min() }
                baseline = attached
                if let newPort { delivery?(.cable(newPort)) }
            }
        }
    }
}
