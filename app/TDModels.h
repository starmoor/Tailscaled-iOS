#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDPeer : NSObject
@property (nonatomic, copy) NSString *nodeID;
@property (nonatomic, copy) NSString *hostName;
@property (nonatomic, copy) NSString *dnsName;
@property (nonatomic, copy) NSString *os;
@property (nonatomic, copy) NSString *ownerName;
@property (nonatomic, copy) NSString *ipv4;
@property (nonatomic, copy) NSString *ipv6;
@property (nonatomic, copy) NSArray<NSString *> *tailscaleIPs;
@property (nonatomic, copy) NSString *curAddr;
@property (nonatomic, copy) NSString *relay;
@property (nonatomic, assign) BOOL online;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL isSelf;
@property (nonatomic, assign) BOOL exitNode;
@property (nonatomic, assign) BOOL exitNodeOption;
@property (nonatomic, assign) long long rxBytes;
@property (nonatomic, assign) long long txBytes;
@property (nonatomic, copy, nullable) NSString *lastSeenISO;
@property (nonatomic, copy, nullable) NSString *keyExpiryISO;
@property (nonatomic, copy) NSArray<NSString *> *primaryRoutes;
@property (nonatomic, copy) NSArray<NSString *> *allowedIPs;
@property (nonatomic, copy) NSArray<NSString *> *tags;

- (NSString *)displayName;
+ (instancetype)peerFromDict:(NSDictionary *)dict isSelf:(BOOL)isSelf userMap:(NSDictionary *)userMap;
@end

@interface TDStatus : NSObject
@property (nonatomic, copy) NSString *backendState;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *authURL;
@property (nonatomic, copy) NSString *tailnetName;
@property (nonatomic, copy) NSString *magicDNSSuffix;
@property (nonatomic, copy) NSArray<NSString *> *health;
@property (nonatomic, strong, nullable) TDPeer *selfPeer;
@property (nonatomic, copy) NSArray<TDPeer *> *peers;
@property (nonatomic, assign) NSInteger onlineCount;
@property (nonatomic, assign) NSInteger totalCount;
@property (nonatomic, copy, nullable) NSString *activeExitNodeName;
@property (nonatomic, copy, nullable) NSString *activeExitNodeID;

- (BOOL)hasSSHPolicyWarning;
+ (instancetype)statusFromDict:(NSDictionary *)dict;
@end

@interface TDPrefs : NSObject
@property (nonatomic, assign) BOOL wantRunning;
@property (nonatomic, assign) BOOL routeAll;
@property (nonatomic, assign) BOOL shieldsUp;
@property (nonatomic, assign) BOOL runSSH;
@property (nonatomic, copy) NSString *hostname;
@property (nonatomic, copy) NSString *controlURL;
@property (nonatomic, copy) NSArray<NSString *> *advertiseRoutes;
@property (nonatomic, copy) NSString *exitNodeID;
@property (nonatomic, assign) BOOL exitNodeAllowLANAccess;

- (BOOL)isAdvertisingExitNode;
- (NSArray<NSString *> *)subnetRoutesOnly;
+ (instancetype)prefsFromDict:(NSDictionary *)dict;
@end

@interface TDProfile : NSObject
@property (nonatomic, copy) NSString *profileID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *tailnetName;
@property (nonatomic, copy) NSString *loginName;
@property (nonatomic, copy) NSString *displayName;

+ (instancetype)profileFromDict:(NSDictionary *)dict;
@end

@interface TDPingResult : NSObject
@property (nonatomic, copy) NSString *ip;
@property (nonatomic, copy) NSString *endpoint;
@property (nonatomic, copy) NSString *derpRegionCode;
@property (nonatomic, assign) NSInteger derpRegionID;
@property (nonatomic, assign) double latencyMs;
@property (nonatomic, copy, nullable) NSString *errorMessage;
@property (nonatomic, assign) BOOL isTimeout;

+ (instancetype)pingFromDict:(NSDictionary *)dict;
@end

@interface TDWaitingFile : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) long long size;
+ (instancetype)fileFromDict:(NSDictionary *)dict;
@end

@interface TDFormatters : NSObject
+ (NSString *)formatBytes:(long long)bytes;
+ (NSString *)formatRelativeISO:(nullable NSString *)isoString;
+ (BOOL)isValidCIDR:(NSString *)cidr;
@end

NS_ASSUME_NONNULL_END
