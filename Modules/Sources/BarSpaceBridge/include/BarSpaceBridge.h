#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    uint32_t user, system, idle, nice;
    bool valid;
} BSProcessorTicks;

typedef struct {
    uint64_t capacity, used, swapped;
    int pressure;
    bool valid, validSwap;
} BSMemoryInfo;

FOUNDATION_EXPORT BSProcessorTicks BSHostTicks(void);
FOUNDATION_EXPORT BSMemoryInfo BSHostMemory(void);
FOUNDATION_EXPORT NSArray<NSString *> *BSPhysicalInterfaces(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSArray<NSNumber *> *> * _Nullable BSNetworkBytes(NSDictionary<NSString *, NSNumber *> *previousIndices);
FOUNDATION_EXPORT NSDictionary<NSString *, NSArray<NSNumber *> *> * _Nullable BSDriveBytes(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> * _Nullable BSBatterySample(void);

/// The sensor connection is used serially by the system sampler. It has no write API.
@interface BSReadOnlySensors : NSObject
- (instancetype)init;
- (double)processorTemperature;
- (double)batteryTemperature;
- (double)batteryPower;
- (double)signedBatteryWatts;
- (double)batteryCurrentWatts;
- (double)systemLoad;
- (double)adapterInput;
@property(nonatomic, readonly) NSInteger cpuSensorCount;
@end

/// The returned dictionary holds "limit", "choices" or "error".
FOUNDATION_EXPORT NSDictionary<NSString *, id> *BSReadNativeLimit(void);
FOUNDATION_EXPORT NSString * _Nullable BSSetNativeLimit(NSInteger value);
NS_ASSUME_NONNULL_END
