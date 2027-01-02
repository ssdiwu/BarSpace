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
    MainActor.assumeIsolated { observer.registryChanged(iterator) }
}

// An otherwise empty cable can change the state of an existing CC service.
// No USB transfer is requested. Delivery is serialized on the same queue as
// match notifications and teardown.
private func cableContactChanged(_ ref: UnsafeMutableRawPointer?, _: io_service_t,
                                 _: UInt32, _: UnsafeMutableRawPointer?) {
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
    @ObservationIgnored private var contactIterators = Set<io_iterator_t>()
    @ObservationIgnored private var contactTokens: [io_object_t] = []
    @ObservationIgnored private var matchesRegistered = false
    @ObservationIgnored private let reader: @Sendable () throws -> [CablePort]
    private let observe: Bool

    init(observe: Bool = true, read: @escaping @Sendable () throws -> [CablePort] = CablePorts.read) {
        self.observe = observe
        self.reader = read
    }

    #if BARSPACE_NATIVE_TESTS
    func setPreview(_ fixture: [CablePort]) {
        precondition(!enabled && job == nil)
        ports = fixture
        monitoring = true
    }
    #endif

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
                for token in contactTokens { IOObjectRelease(token) }
                contactTokens.removeAll()
                contactIterators.removeAll()
                matchesRegistered = false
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
                       "IOPortFeaturePowerSource", "IOPortTransportStateDisplayPort", "IOUSBHostDevice",
                       "IOPortTransportStateUSB2", "IOPortTransportStateUSB3", "IOPortTransportStateCC"]
        for name in classes {
            for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                guard IOServiceAddMatchingNotification(source, kind, IOServiceMatching(name),
                    cableRegistryChanged, context, &iterator) == KERN_SUCCESS else { continue }
                tokens.append(iterator)
                if name == "IOPortTransportStateCC" { contactIterators.insert(iterator) }
                drainCableEvents(iterator)
            }
        }
        matchesRegistered = tokens.count == 2 * classes.count
        observeContacts()
    }

    fileprivate func registryChanged(_ iterator: io_iterator_t) {
        guard enabled else { return }
        if contactIterators.contains(iterator) { observeContacts() }
        changed()
    }

    // Services may be recreated during a port reset. Retire the old handles
    // before installing interest notifications for the current set.
    private func observeContacts() {
        guard let source = port else { return }
        for token in contactTokens { IOObjectRelease(token) }
        contactTokens.removeAll()
        monitoring = matchesRegistered
        let context = Unmanaged.passUnretained(self).toOpaque()
        var contacts: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortTransportStateCC"),
                                           &contacts) == KERN_SUCCESS else { monitoring = false; return }
        defer { IOObjectRelease(contacts) }
        while true {
            let service = IOIteratorNext(contacts)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            let type = IORegistryEntryCreateCFProperty(service, "ParentPortTypeDescription" as CFString,
                                                       kCFAllocatorDefault, 0)?.takeRetainedValue()
            guard type as? String == "USB-C" else { continue }
            var token: io_object_t = 0
            if IOServiceAddInterestNotification(source, service, kIOGeneralInterest,
                                                cableContactChanged, context, &token) == KERN_SUCCESS {
                contactTokens.append(token)
            } else { monitoring = false }
        }
    }

    func refreshIfIdle() {
        guard enabled, job == nil else { return }
        refresh(silently: true)
    }

    fileprivate func changed() { refresh(settling: true) }

    func refresh(settling: Bool = false, silently: Bool = false) {
        guard enabled else { return }
        job?.cancel()
        if !silently { loading = true }
        job = Task { [weak self, reader] in
            // PD, video, and USB services arrive independently during a single hot plug.
            if settling { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let read = Task.detached(priority: .utility) { Result { try reader() } }
            let result = await withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }
            guard !Task.isCancelled, let self, enabled else { return }
            job = nil
            if loading { loading = false }
            switch result {
            case .failure:
                ports = []
                failed = true
                baseline = nil
            case .success(let snapshot):
                if failed { failed = false }
                if ports != snapshot { ports = snapshot }
                let attached = Set(snapshot.lazy.filter(\.detected).map(\.id))
                let newPort = baseline.flatMap { attached.subtracting($0).min() }
                baseline = attached
                if let newPort { delivery?(.cable(newPort)) }
            }
        }
    }
}
