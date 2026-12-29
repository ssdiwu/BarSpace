// Exercise the same C reader with an invented interface table and no real network changes.
#import "BarSpaceBridge.h"
#import <SystemConfiguration/SystemConfiguration.h>
#import <IOKit/IOKitLib.h>
#import <net/if.h>
#import <net/if_mib.h>
#import <sys/socket.h>
#import <sys/sysctl.h>

#define CHECK(condition) do { if (!(condition)) { fprintf(stderr, "NetworkIndexTests line %d\n", __LINE__); exit(1); } } while (0)

enum Scenario {
    discover, steady, replaced, gone, changedAgain, invalidRecord,
    truncatedTable, emptyTable, oversizedTable, failedRetry
};
static enum Scenario scenario;
static int tableReads, nameLookups;

static void fillLink(struct ifmibdata *record, const char *name, uint64_t value) {
    strlcpy(record->ifmd_name, name, sizeof record->ifmd_name);
    record->ifmd_flags = IFF_UP | IFF_RUNNING;
    record->ifmd_data.ifi_obytes = value;
    record->ifmd_data.ifi_ibytes = value + 1;
}

static int readTable(int *keys, u_int count, void *out, size_t *size, void *input, size_t length) {
    CHECK(count == 6 && keys[0] == CTL_NET && keys[1] == PF_LINK && keys[2] == NETLINK_GENERIC);
    CHECK(keys[5] == IFDATA_GENERAL && !input && !length);
    if (keys[3] == IFMIB_IFALLDATA) {
        struct ifmibdata records[2] = {};
        if (!out) { *size = sizeof(records); return 0; }
        CHECK(++tableReads <= 2 && *size >= sizeof(records));
        if (tableReads == 2 && scenario == failedRetry) return -1;
        if (tableReads == 2 && scenario == emptyTable) { *size = 0; return 0; }
        if (tableReads == 2 && scenario == oversizedTable) { (*size)++; return 0; }
        fillLink(&records[0], "en42", (1ULL << 48) + tableReads);
        fillLink(&records[1], "en43", (1ULL << 49) + tableReads);
        memcpy(out, records, sizeof(records));
        *size = sizeof(records);
        if (tableReads == 2 && scenario == truncatedTable) (*size)--;
        return 0;
    }

    CHECK(keys[3] == IFMIB_IFDATA && out && *size >= sizeof(struct ifmibdata));
    *size = sizeof(struct ifmibdata);
    // The second query verifies a name. Its counters must never be published.
    switch (keys[4]) {
        case 43: fillLink(out, "en43", 0); break;
        case 42:
            fillLink(out, (scenario == steady || scenario == invalidRecord) ? "en42" : "en420", 0);
            if (scenario == invalidRecord) (*size)--;
            break;
        case 51: fillLink(out, scenario == changedAgain ? "en41" : "en42", 0); break;
        default: CHECK(0);
    }
    return 0;
}

static unsigned int resolveName(const char *name) {
    nameLookups++;
    if (strcmp(name, "en43") == 0) return 43;
    CHECK(strcmp(name, "en42") == 0);
    if (scenario == gone) return 0;
    return scenario == changedAgain && tableReads == 2 ? 61 : 51;
}

#define sysctl readTable
#define if_nametoindex resolveName
#import "SystemCounters.m"
#undef sysctl
#undef if_nametoindex

int main(void) {
    for (scenario = discover; scenario <= failedRetry; scenario++) @autoreleasepool {
        tableReads = nameLookups = 0;
        NSDictionary *hints = scenario == discover ? @{} : @{@"en42": @42, @"en43": @43};
        NSDictionary<NSString *, NSArray<NSNumber *> *> *rows = BSNetworkBytes(hints);
        BOOL badRetry = scenario >= truncatedTable;
        BOOL sameTable = scenario == steady || scenario == gone;
        CHECK(tableReads == (sameTable ? 1 : 2));
        CHECK((nameLookups == 0) == (scenario == steady));
        uint64_t source = sameTable || badRetry ? 1 : 2;
        CHECK(rows[@"en43"].count == 3 && rows[@"en43"][2].unsignedIntValue == 43);
        CHECK(rows[@"en43"][0].unsignedLongLongValue == (1ULL << 49) + source);
        if (scenario == gone || scenario == changedAgain || badRetry) {
            CHECK(rows[@"en42"] == nil);
        } else {
            CHECK(rows[@"en42"][2].unsignedIntValue == (scenario == steady ? 42 : 51));
            CHECK(rows[@"en42"][0].unsignedLongLongValue == (1ULL << 48) + source);
            CHECK(rows[@"en42"][1].unsignedLongLongValue == (1ULL << 48) + source + 1);
        }
    }
    puts("Network link identity and counter tests passed");
    return 0;
}
