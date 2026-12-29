#import "BarSpaceBridge.h"
#import <IOKit/IOKitLib.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <limits.h>
#import <mach/mach.h>
#import <mach/host_info.h>
#import <net/if.h>
#import <net/if_mib.h>
#import <sys/socket.h>
#import <sys/sysctl.h>
#import <sys/types.h>

BSProcessorTicks BSHostTicks(void) {
    host_cpu_load_info_data_t ticks = {};
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    mach_port_t host = mach_host_self();
    kern_return_t status = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&ticks, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (status != KERN_SUCCESS || count != HOST_CPU_LOAD_INFO_COUNT) return (BSProcessorTicks){};
    return (BSProcessorTicks){ticks.cpu_ticks[CPU_STATE_USER], ticks.cpu_ticks[CPU_STATE_SYSTEM],
        ticks.cpu_ticks[CPU_STATE_IDLE], ticks.cpu_ticks[CPU_STATE_NICE], true};
}

BSMemoryInfo BSHostMemory(void) {
    BSMemoryInfo info = {};
    size_t len = sizeof(info.capacity);
    if (sysctlbyname("hw.memsize", &info.capacity, &len, NULL, 0) != 0 || !info.capacity) return info;
    mach_port_t host = mach_host_self();
    vm_statistics64_data_t stats = {};
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    kern_return_t status = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&stats, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (status != KERN_SUCCESS) return info;
    // Exclude file-backed pages and purgeable app pages, count the compressed pool once.
    uint64_t anonymous = stats.internal_page_count;
    uint64_t purgeable = MIN((uint64_t)stats.purgeable_count, anonymous);
    uint64_t pages = anonymous - purgeable + stats.wire_count + stats.compressor_page_count;
    info.used = MIN(info.capacity, pages * (uint64_t)vm_kernel_page_size);
    info.valid = true;
    len = sizeof(info.pressure);
    if (sysctlbyname("kern.memorystatus_vm_pressure_level", &info.pressure, &len, NULL, 0)) info.pressure = 0;
    struct xsw_usage swap = {};
    len = sizeof(swap);
    if (sysctlbyname("vm.swapusage", &swap, &len, NULL, 0) == 0) {
        info.validSwap = true;
        info.swapped = swap.xsu_used;
    }
    return info;
}

NSArray<NSString *> *BSPhysicalInterfaces(void) {
    NSMutableOrderedSet<NSString *> *ids = [NSMutableOrderedSet orderedSet];
    NSArray *all = CFBridgingRelease(SCNetworkInterfaceCopyAll());
    for (id item in all) {
        SCNetworkInterfaceRef nic = (__bridge SCNetworkInterfaceRef)item;
        CFStringRef kind = SCNetworkInterfaceGetInterfaceType(nic);
        if (!kind || SCNetworkInterfaceGetInterface(nic) || !(CFEqual(kind, kSCNetworkInterfaceTypeEthernet) || CFEqual(kind, kSCNetworkInterfaceTypeIEEE80211))) continue;
        NSString *name = (__bridge NSString *)SCNetworkInterfaceGetBSDName(nic);
        if ([name hasPrefix:@"en"]) [ids addObject:name];
    }
    return ids.array;
}

// Treat a previous index only as a hint. Confirm the live name in the
// kernel on every sample. A replacement, mismatch or failed lookup goes
// through the original name lookup, which returns zero for a vanished link.
static unsigned int linkIndex(const char *name, unsigned int previous) {
    if (previous > 0 && previous <= INT_MAX) {
        int mib[] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, (int)previous, IFDATA_GENERAL };
        struct ifmibdata current = {};
        size_t size = sizeof(current);
        if (sysctl(mib, 6, &current, &size, NULL, 0) == 0 && size == sizeof(current) &&
            strncmp(name, current.ifmd_name, IFNAMSIZ) == 0) return previous;
    }
    return if_nametoindex(name);
}

// Obtain the full name and 64-bit counters in one local interface table. The
// route-list API on the target Mac rounded counters to KiB and truncated to
// 32 bits, producing a periodic false reset. Do not mix counter sources.
static NSDictionary<NSString *, NSArray<NSNumber *> *> *networkBytes(
    NSDictionary<NSString *, NSNumber *> *previousIndices, BOOL mayRetry
) {
    int mib[] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFALLDATA, 0, IFDATA_GENERAL };
    const size_t stride = sizeof(struct ifmibdata);
    size_t size = 0;
    if (sysctl(mib, 6, NULL, &size, NULL, 0) != 0 || size < stride || size > 16 * 1024 * 1024) return nil;
    size += 16 * stride; // Headroom for interfaces arriving between query and read.
    NSMutableData *storage = [NSMutableData dataWithLength:size];
    if (sysctl(mib, 6, storage.mutableBytes, &size, NULL, 0) != 0 ||
        size > storage.length || !size || size % stride) return nil;
    const struct ifmibdata *entries = storage.bytes;
    NSMutableDictionary *counters = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *retry = nil;
    for (size_t i = 0; i < size / stride; i++) {
        const struct ifmibdata *entry = &entries[i];
        if (!(entry->ifmd_flags & IFF_UP) || !(entry->ifmd_flags & IFF_RUNNING) ||
            (entry->ifmd_flags & IFF_LOOPBACK) || entry->ifmd_name[0] != 'e' || entry->ifmd_name[1] != 'n') continue;
        size_t count = strnlen(entry->ifmd_name, sizeof entry->ifmd_name);
        if (!count || count == sizeof entry->ifmd_name) continue;
        NSString *name = [[NSString alloc] initWithBytes:entry->ifmd_name length:count encoding:NSUTF8StringEncoding];
        if (!name) continue;
        unsigned int previous = previousIndices[name].unsignedIntValue;
        unsigned int index = linkIndex(entry->ifmd_name, previous);
        if (!index) continue;
        // A link can be replaced between reading the table and resolving its
        // index. Read a fresh table once for a new identity. If it changes
        // again, leave that link out rather than attribute bytes to it.
        if (index != previous) {
            if (!mayRetry) continue;
            if (!retry) retry = [previousIndices mutableCopy];
            retry[name] = @(index);
            continue;
        }
        counters[name] = @[@(entry->ifmd_data.ifi_obytes), @(entry->ifmd_data.ifi_ibytes), @(index)];
    }
    if (!retry) return counters;
    // If the retry failed, the original table still contains a valid
    // sample for every unchanged link. Never mix two tables in one frame.
    NSDictionary *confirmed = networkBytes(retry, NO);
    return confirmed ?: (counters.count ? counters : nil);
}

NSDictionary<NSString *, NSArray<NSNumber *> *> *BSNetworkBytes(NSDictionary<NSString *, NSNumber *> *previousIndices) {
    return networkBytes(previousIndices, YES);
}

NSDictionary<NSString *, NSArray<NSNumber *> *> *BSDriveBytes(void) {
    io_iterator_t iterator = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                     &iterator) != KERN_SUCCESS) return nil;
    NSMutableDictionary *counters = [NSMutableDictionary dictionary];
    io_registry_entry_t entry;
    while ((entry = IOIteratorNext(iterator))) {
        NSDictionary *proto = CFBridgingRelease(IORegistryEntrySearchCFProperty(entry, kIOServicePlane,
            CFSTR("Protocol Characteristics"), kCFAllocatorDefault, kIORegistryIterateParents | kIORegistryIterateRecursively));
        NSString *bus = proto[@"Physical Interconnect"];
        BOOL physical = bus.length && ![bus localizedCaseInsensitiveContainsString:@"virtual"];
        if (physical) {
            NSDictionary *stats = CFBridgingRelease(IORegistryEntryCreateCFProperty(entry,
                CFSTR("Statistics"), kCFAllocatorDefault, 0));
            NSNumber *read = stats[@"Bytes (Read)"], *written = stats[@"Bytes (Write)"];
            uint64_t ident = 0;
            if (read && written && IORegistryEntryGetRegistryEntryID(entry, &ident) == KERN_SUCCESS) {
                counters[@(ident).stringValue] = @[read, written];
            }
        }
        IOObjectRelease(entry);
    }
    IOObjectRelease(iterator);
    return counters.count ? counters : nil;
}
