import AppKit
import BarSpaceCore
import BarSpaceSystem
import OSLog
import Security

/// A per-login-session worker. The same directory lock used by the host
/// serializes all writes. A handoff message contains no data or commands.
@main @MainActor
final class UsageAgent: NSObject {
    private lazy var sampler = SystemSampler()
    private let store = PreferencesRepository.local
    private let log = Logger(subsystem: "app.barspace.mac", category: "UsageAgent")
    private var meter: NetworkUsage?
    private var paused = Set<Notification.Name>()
    private var sampling: Task<Void, Never>?
    private var yielding = false
    private var termination: DispatchSourceSignal?

    static func main() {
        if CommandLine.arguments.dropFirst().first == "--awake-update" {
            do { try UpdateProtection.run(CommandLine.arguments) }
            catch { exit(EXIT_FAILURE) }
            return
        }
        let agent = UsageAgent()
        agent.start()
        withExtendedLifetime(agent) { RunLoop.main.run() }
    }

    private func start() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.meter?.interrupt()
            if self?.meter?.problem == .save {
                self?.log.error("Could not save usage before termination")
                self?.meter?.flush()
            }
            exit(self?.meter?.problem == .save ? 1 : 0)
        }
        termination = source
        source.resume()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(power(_:)), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(handoff(_:)), name: NetworkUsage.hostRequest,
            object: nil, suspensionBehavior: .deliverImmediately)
        // At login the foreground app often already owns the history.
        // Wait for the directory lock before decoding any preferences. As in
        // a handoff, recheck session, consent and the full file on acquisition.
        guard activeSession, store.hasBackgroundConsent else { retry(); return }
        waitForWriter(starting: true)
    }

    private var activeSession: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?[kCGSessionOnConsoleKey] as? Bool == true
    }

    private var permitted: Bool { store.permitsBackground(active: activeSession) }

    private func waitForWriter(starting: Bool) {
        let directory = store.directory
        DispatchQueue.global(qos: .utility).async {
            let released = NetworkUsage.waitForWriterExit(in: directory)
            DispatchQueue.main.async {
                // On first start there need not be a history directory yet.
                // Only acquire() may create it after checking the full settings.
                if released || starting { self.acquire() }
                else { self.retry() }
            }
        }
    }

    private func acquire() {
        guard meter == nil else { return }
        guard permitted else { retry(); return }
        let usage = NetworkUsage(directory: store.directory)
        if usage.problem == .busy {
            waitForWriter(starting: false)
            return
        }
        guard usage.problem == nil else {
            log.error("Usage history unavailable")
            retry()
            return
        }
        meter = usage
        sampleIfAwake()
    }

    private func retry() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.acquire() }
    }

    private func sampleIfAwake() {
        guard let meter, !yielding, paused.isEmpty else { return }
        sampling?.cancel()
        sampling = Task { [weak meter] in
            while !Task.isCancelled {
                guard permitted else {
                    meter?.interrupt()
                    try? await Task.sleep(for: .seconds(30))
                    continue
                }
                let frame = await sampler.networkOnly()
                guard !Task.isCancelled, meter != nil else { return }
                if permitted { meter?.record(frame) } else { meter?.interrupt() }
                if meter?.problem != nil { log.error("Usage data could not be saved") }
                try? await Task.sleep(for: .seconds(30), tolerance: .seconds(3))
            }
        }
    }

    @objc private func power(_ event: Notification) {
        switch event.name {
        case NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification:
            paused.insert(event.name)
            sampling?.cancel()
            meter?.interrupt()
        case NSWorkspace.didWakeNotification:
            paused.remove(NSWorkspace.willSleepNotification)
            sampleIfAwake()
        case NSWorkspace.sessionDidBecomeActiveNotification:
            paused.remove(NSWorkspace.sessionDidResignActiveNotification)
            sampleIfAwake()
        default: break
        }
    }

    @objc private func handoff(_ notification: Notification) {
        guard meter != nil, !yielding,
              !NSRunningApplication.runningApplications(withBundleIdentifier: "app.barspace.mac").isEmpty else { return }
        yielding = true
        sampling?.cancel()
        Task {
            if paused.isEmpty && permitted {
                let final = await sampler.networkOnly()
                if paused.isEmpty && permitted { meter?.record(final) }
            }
            meter?.interrupt()
            yielding = false
            if meter?.problem == .save {
                log.error("Cannot hand off unsaved usage")
                sampleIfAwake()
                return
            }
            meter = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.acquire() }
        }
    }
}

/// A separate invocation, with no sampler, preferences, launch agent or host
/// lifetime dependency. Only the old host can ask for a live readback on fd 0.
@MainActor private enum UpdateProtection {
    static var now: UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) }

    static func run(_ args: [String]) throws {
        let parent = getppid()
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(getpid(), &path, UInt32(path.count)) > 0,
              args.count == 6, let awakeUntil = UInt64(args[3]), let deadline = UInt64(args[4]),
              awakeUntil <= deadline, UUID(uuidString: args[5]) != nil,
              let app = NSRunningApplication(processIdentifier: parent),
              let id = app.bundleIdentifier, let url = app.bundleURL?.resolvingSymlinksInPath(),
              id == "app.barspace.mac" || id.hasPrefix("app.barspace.rehearsal."),
              url.pathExtension == "app",
              String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) ==
                url.appendingPathComponent("Contents/MacOS/栏间网络统计").path
        else { throw AwakeFailure.denied }

        let mode = AwakeMode(rawValue: args[2])
        guard mode != nil || (args[2] == "none" && awakeUntil == 0) else { throw AwakeFailure.denied }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id + ".update-v1")
        let directory = root.appendingPathComponent(args[5])
        guard privateDirectory(root) != nil, let original = privateDirectory(directory)
        else { throw AwakeFailure.denied }
        func pending() -> Bool {
            guard now < deadline, let current = privateDirectory(directory) else { return false }
            return original.st_dev == current.st_dev && original.st_ino == current.st_ino
        }

        guard let requirement = hostRequirement(pid: parent, id: id) else { throw AwakeFailure.denied }
        var channel = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        var request: UInt8 = 0
        guard poll(&channel, 1, 1_000) == 1, channel.revents == POLLIN,
              recv(channel.fd, &request, 1, MSG_PEEK | MSG_DONTWAIT) == 1, request == 1
        else { throw AwakeFailure.notConfirmed }
        let start = now
        guard deadline > start, deadline - start <= 180_000_000_000, pending(), getppid() == parent
        else { throw AwakeFailure.invalidDuration }
        let receipt = directory.appendingPathComponent("awake-received")
        var power: NativeAwakePower?
        if let mode, start < awakeUntil {
            guard awakeUntil - start >= 1_000_000_000 else { throw AwakeFailure.invalidDuration }
            let driver = NativeAwakePower()
            try driver.acquire(mode, seconds: Double(awakeUntil - start) / 1_000_000_000)
            power = driver
        }
        defer { try? power?.release() }

        // The watch survives both an expired timer and a partial handoff.
        // Never open a second instance while the old host could still be alive.
        func installedHostRunning() -> Bool {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
                $0.bundleURL?.resolvingSymlinksInPath().path == url.path && !$0.isTerminated
            }
        }
        let launchFailed = DispatchSemaphore(value: 0)
        var reopenAt: UInt64?
        while pending() {
            if let driver = power, now >= awakeUntil || received(receipt) {
                do {
                    try driver.release()
                    power = nil
                } catch {
                    // Retry on the next poll. Even if IOPM refuses release, its
                    // native timeout and this process's deadline remain in force.
                }
            }
            if getppid() != parent {
                if reopenAt == nil { reopenAt = now + 25_000_000_000 }
                // Keep only one launch in flight. A failed asynchronous open
                // can race an installer moving the bundle after verification.
                if reopenAt == .max, launchFailed.wait(timeout: .now()) == .success {
                    reopenAt = now + 2_000_000_000
                }
                if let next = reopenAt, now >= next {
                    reopenAt = now + 1_000_000_000
                    if !installedHostRunning(),
                       validHost(url, requirement: requirement), pending(), getppid() != parent,
                       !installedHostRunning() {
                        reopenAt = .max
                        let configuration = NSWorkspace.OpenConfiguration()
                        configuration.activates = false
                        configuration.promptsUserIfNeeded = false
                        // Avoid routing the relaunch to a different checkout with the same id.
                        configuration.createsNewApplicationInstance =
                            !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
                        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                            if error != nil {
                                launchFailed.signal()
                                Logger(subsystem: "app.barspace.mac", category: "AwakeUpdate")
                                    .error("Could not reopen the signed host after update")
                            }
                        }
                    }
                }
            }

            let tick = now
            guard tick < deadline else { break }
            let next = power != nil && tick < awakeUntil ? awakeUntil : deadline
            let timeout = Int32(min(100, (next - tick + 999_999) / 1_000_000))
            let result = poll(&channel, 1, timeout)
            if result < 0 && errno == EINTR { continue }
            guard result >= 0 else { throw AwakeFailure.notConfirmed }
            if result == 0 {
                if channel.fd < 0 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001)) }
                continue
            }
            var byte: UInt8 = 0
            let count = recv(channel.fd, &byte, 1, MSG_DONTWAIT)
            if count == 0 {
                // The socket is gone after the old host exits. Keep protecting
                // until the new owner acknowledges by removing the directory.
                channel.fd = -1
                continue
            }
            guard count == 1, byte == 1, pending() else { throw AwakeFailure.notConfirmed }
            if let mode, now < awakeUntil, power?.confirms(mode) != true {
                throw AwakeFailure.notConfirmed
            }
            byte = 2
            guard send(channel.fd, &byte, 1, MSG_DONTWAIT) == 1 else { throw AwakeFailure.notConfirmed }
        }
    }

    private static func received(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG &&
            info.st_uid == geteuid() && info.st_nlink == 1 && info.st_size == 0
    }

    private static func privateDirectory(_ url: URL) -> stat? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700 else { return nil }
        return info
    }

    /// Pin the launcher's identifier and require the embedded helper's signing
    /// team on both the running parent and any replacement at that exact path.
    /// An ad-hoc build without a Team ID cannot authorize protection or relaunch.
    private static func hostRequirement(pid: pid_t, id: String) -> SecRequirement? {
        var guest: SecCode?
        var helper: SecCode?
        var embedded: SecStaticCode?
        var info: CFDictionary?
        var requirement: SecRequirement?
        let query = [kSecGuestAttributePid as String: pid] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, query, [], &guest) == errSecSuccess, let guest,
              SecCodeCopySelf([], &helper) == errSecSuccess, let helper,
              SecCodeCopyStaticCode(helper, [], &embedded) == errSecSuccess, let embedded,
              SecCodeCopySigningInformation(embedded, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let attributes = info as? [String: Any],
              let team = attributes[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil,
              id.range(of: "^[a-zA-Z0-9.-]+$", options: .regularExpression) != nil
        else { return nil }
        let rule = "anchor apple generic and identifier \"\(id)\" and info[CFBundleIdentifier] = \"\(id)\" " +
            "and certificate leaf[subject.OU] = \"\(team)\""
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement, SecCodeCheckValidity(guest, [], requirement) == errSecSuccess else { return nil }
        return requirement
    }

    private static func validHost(_ url: URL, requirement: SecRequirement) -> Bool {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard url.resolvingSymlinksInPath().path == url.path,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}
