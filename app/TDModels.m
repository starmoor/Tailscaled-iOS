#import "TDModels.h"
#import <arpa/inet.h>

static NSString *TDStr(id val) {
    if ([val isKindOfClass:[NSString class]]) return (NSString *)val;
    return @"";
}

static BOOL TDBool(id val) {
    if ([val respondsToSelector:@selector(boolValue)]) return [val boolValue];
    return NO;
}

static long long TDI64(id val) {
    if ([val respondsToSelector:@selector(longLongValue)]) return [val longLongValue];
    return 0;
}

@implementation TDPeer

- (NSString *)displayName {
    if (self.dnsName.length > 0) {
        NSString *trimmed = [self.dnsName hasSuffix:@"."] ? [self.dnsName substringToIndex:self.dnsName.length - 1] : self.dnsName;
        NSRange dot = [trimmed rangeOfString:@"."];
        if (dot.location != NSNotFound && dot.location > 0) {
            return [trimmed substringToIndex:dot.location];
        }
        return trimmed;
    }
    if (self.hostName.length > 0) return self.hostName;
    if (self.ipv4.length > 0) return self.ipv4;
    return self.nodeID.length > 0 ? self.nodeID : @"Unknown";
}

+ (instancetype)peerFromDict:(NSDictionary *)dict isSelf:(BOOL)isSelf userMap:(NSDictionary *)userMap {
    TDPeer *p = [TDPeer new];
    p.isSelf = isSelf;
    p.nodeID = TDStr(dict[@"ID"]);
    p.hostName = TDStr(dict[@"HostName"]);
    NSString *dns = TDStr(dict[@"DNSName"]);
    if ([dns hasSuffix:@"."]) dns = [dns substringToIndex:dns.length - 1];
    p.dnsName = dns;
    p.os = TDStr(dict[@"OS"]);
    p.curAddr = TDStr(dict[@"CurAddr"]);
    p.relay = TDStr(dict[@"Relay"]);
    p.online = TDBool(dict[@"Online"]);
    p.active = TDBool(dict[@"Active"]);
    p.exitNode = TDBool(dict[@"ExitNode"]);
    p.exitNodeOption = TDBool(dict[@"ExitNodeOption"]);
    p.rxBytes = TDI64(dict[@"RxBytes"]);
    p.txBytes = TDI64(dict[@"TxBytes"]);
    p.lastSeenISO = [dict[@"LastSeen"] isKindOfClass:[NSString class]] ? dict[@"LastSeen"] : nil;
    p.keyExpiryISO = [dict[@"KeyExpiry"] isKindOfClass:[NSString class]] ? dict[@"KeyExpiry"] : nil;

    NSArray *ips = [dict[@"TailscaleIPs"] isKindOfClass:[NSArray class]] ? dict[@"TailscaleIPs"] : @[];
    NSMutableArray<NSString *> *cleanIPs = [NSMutableArray array];
    NSString *v4 = @"";
    NSString *v6 = @"";
    for (id item in ips) {
        if (![item isKindOfClass:[NSString class]]) continue;
        NSString *s = (NSString *)item;
        [cleanIPs addObject:s];
        if ([s containsString:@":"] && v6.length == 0) v6 = s;
        else if (![s containsString:@":"] && v4.length == 0) v4 = s;
    }
    p.tailscaleIPs = cleanIPs;
    p.ipv4 = v4;
    p.ipv6 = v6;

    NSMutableArray<NSString *> *routes = [NSMutableArray array];
    if ([dict[@"PrimaryRoutes"] isKindOfClass:[NSArray class]]) {
        for (id r in dict[@"PrimaryRoutes"]) {
            if ([r isKindOfClass:[NSString class]]) [routes addObject:r];
        }
    }
    p.primaryRoutes = routes;

    NSMutableArray<NSString *> *allowed = [NSMutableArray array];
    if ([dict[@"AllowedIPs"] isKindOfClass:[NSArray class]]) {
        for (id r in dict[@"AllowedIPs"]) {
            if ([r isKindOfClass:[NSString class]]) [allowed addObject:r];
        }
    }
    p.allowedIPs = allowed;

    NSMutableArray<NSString *> *tags = [NSMutableArray array];
    if ([dict[@"Tags"] isKindOfClass:[NSArray class]]) {
        for (id t in dict[@"Tags"]) {
            if ([t isKindOfClass:[NSString class]]) [tags addObject:t];
        }
    }
    p.tags = tags;

    id uidObj = dict[@"UserID"];
    NSString *owner = @"";
    if (uidObj && [userMap isKindOfClass:[NSDictionary class]]) {
        NSString *uidKey = [NSString stringWithFormat:@"%@", uidObj];
        NSDictionary *u = userMap[uidKey];
        if ([u isKindOfClass:[NSDictionary class]]) {
            owner = TDStr(u[@"DisplayName"]);
            if (owner.length == 0) owner = TDStr(u[@"LoginName"]);
        }
    }
    p.ownerName = owner;
    return p;
}

@end

@implementation TDStatus

- (BOOL)hasSSHPolicyWarning {
    for (NSString *msg in self.health) {
        if ([msg rangeOfString:@"Tailscale SSH" options:NSCaseInsensitiveSearch].location != NSNotFound &&
            ([msg rangeOfString:@"access controls" options:NSCaseInsensitiveSearch].location != NSNotFound ||
             [msg rangeOfString:@"ACL" options:NSCaseInsensitiveSearch].location != NSNotFound)) {
            return YES;
        }
    }
    return NO;
}

+ (instancetype)statusFromDict:(NSDictionary *)dict {
    TDStatus *st = [TDStatus new];
    st.backendState = TDStr(dict[@"BackendState"]);
    st.version = TDStr(dict[@"Version"]);
    st.authURL = TDStr(dict[@"AuthURL"]);
    st.magicDNSSuffix = TDStr(dict[@"MagicDNSSuffix"]);

    NSDictionary *tailnet = [dict[@"CurrentTailnet"] isKindOfClass:[NSDictionary class]] ? dict[@"CurrentTailnet"] : nil;
    st.tailnetName = tailnet ? TDStr(tailnet[@"Name"]) : @"";

    NSMutableArray<NSString *> *healthArr = [NSMutableArray array];
    if ([dict[@"Health"] isKindOfClass:[NSArray class]]) {
        for (id h in dict[@"Health"]) {
            if ([h isKindOfClass:[NSString class]] && ((NSString *)h).length > 0) {
                [healthArr addObject:h];
            }
        }
    }
    st.health = healthArr;

    NSDictionary *userMap = [dict[@"User"] isKindOfClass:[NSDictionary class]] ? dict[@"User"] : @{};
    if ([dict[@"Self"] isKindOfClass:[NSDictionary class]]) {
        st.selfPeer = [TDPeer peerFromDict:dict[@"Self"] isSelf:YES userMap:userMap];
    }

    NSMutableArray<TDPeer *> *peers = [NSMutableArray array];
    NSDictionary *peerMap = [dict[@"Peer"] isKindOfClass:[NSDictionary class]] ? dict[@"Peer"] : nil;
    NSInteger online = st.selfPeer.online ? 1 : 0;
    NSString *activeExit = nil;
    NSString *activeExitID = nil;
    if (peerMap) {
        for (id key in peerMap) {
            NSDictionary *pd = peerMap[key];
            if (![pd isKindOfClass:[NSDictionary class]]) continue;
            TDPeer *peer = [TDPeer peerFromDict:pd isSelf:NO userMap:userMap];
            if (peer.online) online++;
            if (peer.exitNode) {
                activeExit = peer.displayName;
                activeExitID = peer.nodeID;
            }
            [peers addObject:peer];
        }
    }
    if (activeExitID.length == 0 && [dict[@"ExitNodeStatus"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *exitStatus = dict[@"ExitNodeStatus"];
        NSString *fallbackID = TDStr(exitStatus[@"ID"]);
        if (fallbackID.length > 0) {
            activeExitID = fallbackID;
            for (TDPeer *peer in peers) {
                if ([peer.nodeID isEqualToString:fallbackID]) {
                    activeExit = peer.displayName;
                    break;
                }
            }
            if (activeExit.length == 0) {
                NSArray *exitIPs = [exitStatus[@"TailscaleIPs"] isKindOfClass:[NSArray class]] ? exitStatus[@"TailscaleIPs"] : nil;
                NSString *firstIP = (exitIPs.count > 0 && [exitIPs[0] isKindOfClass:[NSString class]]) ? exitIPs[0] : nil;
                activeExit = firstIP.length > 0 ? firstIP : fallbackID;
            }
        } else {
            activeExitID = nil;
        }
    }
    [peers sortUsingComparator:^NSComparisonResult(TDPeer *a, TDPeer *b) {
        if (a.online != b.online) return a.online ? NSOrderedAscending : NSOrderedDescending;
        return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
    }];

    st.peers = peers;
    st.onlineCount = online;
    st.totalCount = (NSInteger)peers.count + (st.selfPeer ? 1 : 0);
    st.activeExitNodeName = activeExit;
    st.activeExitNodeID = activeExitID;
    return st;
}

@end

@implementation TDPrefs

- (BOOL)isAdvertisingExitNode {
    return [self.advertiseRoutes containsObject:@"0.0.0.0/0"] ||
           [self.advertiseRoutes containsObject:@"::/0"];
}

- (NSArray<NSString *> *)subnetRoutesOnly {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *r in self.advertiseRoutes) {
        if ([r isEqualToString:@"0.0.0.0/0"] || [r isEqualToString:@"::/0"]) continue;
        [out addObject:r];
    }
    return out;
}

+ (instancetype)prefsFromDict:(NSDictionary *)dict {
    TDPrefs *p = [TDPrefs new];
    p.wantRunning = TDBool(dict[@"WantRunning"]);
    p.routeAll = TDBool(dict[@"RouteAll"]);
    p.shieldsUp = TDBool(dict[@"ShieldsUp"]);
    p.runSSH = TDBool(dict[@"RunSSH"]);
    p.hostname = TDStr(dict[@"Hostname"]);
    p.controlURL = TDStr(dict[@"ControlURL"]);
    p.exitNodeID = TDStr(dict[@"ExitNodeID"]);
    p.exitNodeAllowLANAccess = TDBool(dict[@"ExitNodeAllowLANAccess"]);
    NSMutableArray<NSString *> *routes = [NSMutableArray array];
    if ([dict[@"AdvertiseRoutes"] isKindOfClass:[NSArray class]]) {
        for (id r in dict[@"AdvertiseRoutes"]) {
            if ([r isKindOfClass:[NSString class]]) [routes addObject:r];
        }
    }
    p.advertiseRoutes = routes;
    return p;
}

@end

@implementation TDProfile

+ (instancetype)profileFromDict:(NSDictionary *)dict {
    TDProfile *p = [TDProfile new];
    p.profileID = TDStr(dict[@"ID"]);
    p.name = TDStr(dict[@"Name"]);
    NSDictionary *net = [dict[@"NetworkProfile"] isKindOfClass:[NSDictionary class]] ? dict[@"NetworkProfile"] : nil;
    p.tailnetName = net ? TDStr(net[@"DomainName"]) : @"";
    NSDictionary *user = [dict[@"UserProfile"] isKindOfClass:[NSDictionary class]] ? dict[@"UserProfile"] : nil;
    p.loginName = user ? TDStr(user[@"LoginName"]) : @"";
    p.displayName = user ? TDStr(user[@"DisplayName"]) : @"";
    if (p.displayName.length == 0) p.displayName = p.loginName.length > 0 ? p.loginName : p.name;
    return p;
}

@end

@implementation TDPingResult

+ (instancetype)pingFromDict:(NSDictionary *)dict {
    TDPingResult *r = [TDPingResult new];
    r.ip = TDStr(dict[@"IP"]);
    r.endpoint = TDStr(dict[@"Endpoint"]);
    r.derpRegionCode = TDStr(dict[@"DERPRegionCode"]);
    r.derpRegionID = [dict[@"DERPRegionID"] respondsToSelector:@selector(integerValue)] ? [dict[@"DERPRegionID"] integerValue] : 0;
    double secs = [dict[@"LatencySeconds"] respondsToSelector:@selector(doubleValue)] ? [dict[@"LatencySeconds"] doubleValue] : 0.0;
    r.latencyMs = secs * 1000.0;
    NSString *err = TDStr(dict[@"Err"]);
    if (err.length > 0) {
        r.errorMessage = err;
        r.isTimeout = [[err lowercaseString] containsString:@"timeout"] || [[err lowercaseString] containsString:@"deadline"];
    }
    return r;
}

@end

@implementation TDWaitingFile

+ (instancetype)fileFromDict:(NSDictionary *)dict {
    TDWaitingFile *f = [TDWaitingFile new];
    f.name = TDStr(dict[@"Name"]);
    f.size = [dict[@"Size"] respondsToSelector:@selector(longLongValue)] ? [dict[@"Size"] longLongValue] : 0;
    return f;
}

@end

@implementation TDFormatters

+ (NSString *)formatBytes:(long long)bytes {
    if (bytes < 0) bytes = 0;
    double b = (double)bytes;
    if (b < 1024.0) return [NSString stringWithFormat:@"%lld B", bytes];
    if (b < 1024.0 * 1024.0) return [NSString stringWithFormat:@"%.1f KB", b / 1024.0];
    if (b < 1024.0 * 1024.0 * 1024.0) return [NSString stringWithFormat:@"%.1f MB", b / (1024.0 * 1024.0)];
    return [NSString stringWithFormat:@"%.2f GB", b / (1024.0 * 1024.0 * 1024.0)];
}

+ (NSString *)formatRelativeISO:(nullable NSString *)isoString {
    if (isoString.length == 0 || [isoString hasPrefix:@"0001-01-01"]) return @"—";
    static NSISO8601DateFormatter *fFrac = nil;
    static NSISO8601DateFormatter *fPlain = nil;
    static NSDateFormatter *fFuture = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fFrac = [NSISO8601DateFormatter new];
        fFrac.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
        fPlain = [NSISO8601DateFormatter new];
        fPlain.formatOptions = NSISO8601DateFormatWithInternetDateTime;
        fFuture = [NSDateFormatter new];
        fFuture.dateStyle = NSDateFormatterMediumStyle;
        fFuture.timeStyle = NSDateFormatterNoStyle;
    });
    NSDate *date = nil;
    @synchronized([TDFormatters class]) {
        date = [fFrac dateFromString:isoString] ?: [fPlain dateFromString:isoString];
    }
    if (!date) return isoString;
    NSTimeInterval diff = [[NSDate date] timeIntervalSinceDate:date];
    if (diff < 0) {
        /* Future date (e.g. KeyExpiry) */
        @synchronized([TDFormatters class]) {
            return [fFuture stringFromDate:date];
        }
    }
    if (diff < 60) return [NSString stringWithFormat:@"%ds", (int)diff];
    if (diff < 3600) return [NSString stringWithFormat:@"%dm", (int)(diff / 60)];
    if (diff < 86400) return [NSString stringWithFormat:@"%dh", (int)(diff / 3600)];
    return [NSString stringWithFormat:@"%dd", (int)(diff / 86400)];
}

static BOOL TDIsStrictUnsignedDecimal(NSString *s) {
    if (s.length == 0) return NO;
    if (s.length > 1 && [s characterAtIndex:0] == '0') return NO;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

+ (BOOL)isValidCIDR:(NSString *)cidr {
    if (cidr.length == 0) return NO;
    NSString *trimmed = [cidr stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![cidr isEqualToString:trimmed]) return NO;

    NSArray<NSString *> *parts = [cidr componentsSeparatedByString:@"/"];
    if (parts.count != 2) return NO;
    NSString *ip = parts[0];
    NSString *prefixStr = parts[1];
    if (ip.length == 0 || prefixStr.length == 0 || prefixStr.length > 3) return NO;
    if (!TDIsStrictUnsignedDecimal(prefixStr)) return NO;

    NSInteger prefix = [prefixStr integerValue];

    struct in_addr addr4;
    if (inet_pton(AF_INET, ip.UTF8String, &addr4) == 1) {
        NSArray<NSString *> *octets = [ip componentsSeparatedByString:@"."];
        if (octets.count != 4) return NO;
        for (NSString *octet in octets) {
            if (!TDIsStrictUnsignedDecimal(octet)) return NO;
        }
        return prefix >= 0 && prefix <= 32;
    }
    struct in6_addr addr6;
    if (inet_pton(AF_INET6, ip.UTF8String, &addr6) == 1) {
        return prefix >= 0 && prefix <= 128;
    }
    return NO;
}

@end
