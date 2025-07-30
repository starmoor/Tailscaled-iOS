#import "TDLocalAPIClient.h"
#import "TDHelperClient.h"
#import "TDPaths.h"
#import <ctype.h>
#import <errno.h>
#import <stdlib.h>
#import <sys/socket.h>
#import <sys/time.h>
#import <sys/un.h>
#import <unistd.h>

static const NSUInteger kTDMaxResponseBytes = 8 * 1024 * 1024;

static NSError *TDLocalAPIError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"TailDeskLocalAPI"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"LocalAPI error"}];
}

static NSString *TDEscapePathSegment(NSString *raw) {
    static NSCharacterSet *allowed = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableCharacterSet *cs = [NSMutableCharacterSet alphanumericCharacterSet];
        [cs addCharactersInString:@"-._~"];
        allowed = [cs copy];
    });
    return [raw stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: raw;
}

static NSData * _Nullable TDDecodeChunked(NSData *raw) {
    const uint8_t *bytes = raw.bytes;
    NSUInteger len = raw.length;
    NSUInteger pos = 0;
    NSMutableData *out = [NSMutableData data];
    BOOL sawTerminator = NO;

    while (pos < len) {
        const uint8_t *crlf = memmem(bytes + pos, len - pos, "\r\n", 2);
        if (!crlf) return nil;
        NSUInteger lineLen = (NSUInteger)(crlf - (bytes + pos));
        char hexbuf[64];
        if (lineLen == 0 || lineLen >= sizeof(hexbuf)) return nil;
        memcpy(hexbuf, bytes + pos, lineLen);
        hexbuf[lineLen] = '\0';

        char *semi = strchr(hexbuf, ';');
        if (semi) *semi = '\0';

        char *start = hexbuf;
        while (*start == ' ' || *start == '\t') start++;
        char *end = start + strlen(start);
        while (end > start && (end[-1] == ' ' || end[-1] == '\t')) {
            *--end = '\0';
        }
        if (*start == '\0' || *start == '+' || *start == '-') return nil;

        errno = 0;
        char *endptr = NULL;
        unsigned long chunkSize = strtoul(start, &endptr, 16);
        if (errno == ERANGE || endptr == start || *endptr != '\0') {
            return nil;
        }

        pos = (NSUInteger)(crlf - bytes) + 2;
        if (chunkSize == 0) {
            sawTerminator = YES;
            break;
        }
        if (chunkSize > len - pos) {
            return nil;
        }
        if (out.length > kTDMaxResponseBytes - chunkSize) {
            return nil;
        }
        [out appendBytes:bytes + pos length:chunkSize];
        pos += chunkSize;
        if (len - pos < 2 || bytes[pos] != '\r' || bytes[pos + 1] != '\n') {
            return nil;
        }
        pos += 2;
    }

    return sawTerminator ? out : nil;
}

@implementation TDLocalAPIClient {
    dispatch_queue_t _queue;
}

+ (instancetype)shared {
    static TDLocalAPIClient *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [TDLocalAPIClient new];
    });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.starmoor.taildesk.localapi", DISPATCH_QUEUE_CONCURRENT);
    }
    return self;
}

- (void)directRequestMethod:(NSString *)method
                       path:(NSString *)path
                    timeout:(int)timeoutSec
                 completion:(void (^)(NSInteger statusCode, NSData * _Nullable body, NSError * _Nullable error))completion {
    dispatch_async(_queue, ^{
        NSString *sockPath = [TDPaths socketPath];
        int fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) {
            int e = errno;
            NSError *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:e userInfo:@{NSLocalizedDescriptionKey: @"socket() failed"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }
        int one = 1;
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));

        struct timeval tv = {.tv_sec = timeoutSec, .tv_usec = 0};
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

        struct sockaddr_un addr;
        memset(&addr, 0, sizeof(addr));
        addr.sun_family = AF_UNIX;
        const char *cpath = sockPath.UTF8String;
        if (!cpath || strlen(cpath) >= sizeof(addr.sun_path)) {
            close(fd);
            NSError *err = TDLocalAPIError(-1, @"Invalid socket path");
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }
        strcpy(addr.sun_path, cpath);

        int connRC;
        do {
            connRC = connect(fd, (struct sockaddr *)&addr, sizeof(addr));
        } while (connRC != 0 && errno == EINTR);
        if (connRC != 0) {
            int e = errno;
            close(fd);
            NSError *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:e userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:strerror(e)]}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }

        NSString *reqStr = [NSString stringWithFormat:@"%@ %@ HTTP/1.1\r\nHost: local-tailscaled.sock\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", method, path];
        NSData *reqData = [reqStr dataUsingEncoding:NSUTF8StringEncoding];
        const uint8_t *wbuf = reqData.bytes;
        NSUInteger sent = 0;
        while (sent < reqData.length) {
            ssize_t n = write(fd, wbuf + sent, reqData.length - sent);
            if (n < 0) {
                if (errno == EINTR) continue;
                int e = errno;
                close(fd);
                NSString *msg = (e == EAGAIN || e == EWOULDBLOCK)
                    ? @"Request timed out"
                    : [NSString stringWithFormat:@"write() failed: %s", strerror(e)];
                NSError *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:e userInfo:@{NSLocalizedDescriptionKey: msg}];
                dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                return;
            }
            if (n == 0) {
                close(fd);
                NSError *err = TDLocalAPIError(-1, @"write() closed unexpectedly");
                dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                return;
            }
            sent += (NSUInteger)n;
        }

        NSMutableData *resp = [NSMutableData data];
        uint8_t rbuf[8192];
        for (;;) {
            ssize_t rn = read(fd, rbuf, sizeof(rbuf));
            if (rn < 0) {
                if (errno == EINTR) continue;
                int e = errno;
                close(fd);
                NSString *msg = (e == EAGAIN || e == EWOULDBLOCK)
                    ? @"Request timed out"
                    : [NSString stringWithFormat:@"read() failed: %s", strerror(e)];
                NSError *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:e userInfo:@{NSLocalizedDescriptionKey: msg}];
                dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                return;
            }
            if (rn == 0) break;
            if ((NSUInteger)rn > kTDMaxResponseBytes || resp.length > kTDMaxResponseBytes - (NSUInteger)rn) {
                close(fd);
                NSError *err = TDLocalAPIError(-4, @"Response exceeded 8 MB limit");
                dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                return;
            }
            [resp appendBytes:rbuf length:(NSUInteger)rn];
        }
        close(fd);

        const uint8_t *rbytes = resp.bytes;
        const uint8_t *sep = memmem(rbytes, resp.length, "\r\n\r\n", 4);
        if (!sep) {
            NSError *err = TDLocalAPIError(-2, @"Malformed HTTP response");
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }

        NSUInteger hdrLen = (NSUInteger)(sep - rbytes);
        NSString *hdrStr = [[NSString alloc] initWithBytes:rbytes length:hdrLen encoding:NSUTF8StringEncoding] ?: @"";
        NSInteger statusCode = 0;
        BOOL isChunked = NO;
        BOOL hasContentLength = NO;
        NSUInteger contentLength = 0;

        NSArray<NSString *> *hdrLines = [hdrStr componentsSeparatedByString:@"\r\n"];
        if (hdrLines.count > 0) {
            NSArray<NSString *> *parts = [hdrLines[0] componentsSeparatedByString:@" "];
            if (parts.count >= 2) statusCode = [parts[1] integerValue];
        }

        NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
        for (NSUInteger i = 1; i < hdrLines.count; i++) {
            NSString *line = hdrLines[i];
            NSRange colon = [line rangeOfString:@":"];
            if (colon.location == NSNotFound) continue;
            NSString *name = [[[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:ws] lowercaseString];
            NSString *value = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:ws];
            if ([name isEqualToString:@"transfer-encoding"]) {
                for (NSString *tok in [value componentsSeparatedByString:@","]) {
                    NSString *clean = [[tok stringByTrimmingCharactersInSet:ws] lowercaseString];
                    if ([clean isEqualToString:@"chunked"]) {
                        isChunked = YES;
                    }
                }
            } else if ([name isEqualToString:@"content-length"] && value.length > 0) {
                char *endptr = NULL;
                errno = 0;
                unsigned long long cl = strtoull(value.UTF8String, &endptr, 10);
                if (errno == 0 && endptr != value.UTF8String && *endptr == '\0' && cl <= kTDMaxResponseBytes) {
                    hasContentLength = YES;
                    contentLength = (NSUInteger)cl;
                }
            }
        }

        NSData *rawBody = [NSData dataWithBytes:sep + 4 length:resp.length - hdrLen - 4];
        NSData *body = nil;
        if (isChunked) {
            body = TDDecodeChunked(rawBody);
            if (!body) {
                NSError *err = TDLocalAPIError(-2, @"Malformed chunked HTTP response");
                dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                return;
            }
        } else {
            if (hasContentLength) {
                if (rawBody.length < contentLength) {
                    NSError *err = TDLocalAPIError(-2, @"Truncated HTTP response");
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                    return;
                }
                body = (rawBody.length > contentLength)
                    ? [rawBody subdataWithRange:NSMakeRange(0, contentLength)]
                    : rawBody;
            } else {
                body = rawBody;
            }
        }

        if (statusCode >= 200 && statusCode < 300) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(statusCode, body, nil); });
        } else {
            NSString *msg = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
            msg = [msg stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (msg.length == 0) msg = [NSString stringWithFormat:@"HTTP %ld", (long)statusCode];
            NSError *err = TDLocalAPIError(statusCode, msg);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(statusCode, body, err); });
        }
    });
}

- (void)fetchStatus:(void (^)(TDStatus * _Nullable status, NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/status" timeout:5 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || !body) {
            completion(nil, error ?: TDLocalAPIError(-3, @"Empty status response"));
            return;
        }
        NSError *jerr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:body options:0 error:&jerr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr ?: TDLocalAPIError(-3, @"Unexpected status JSON format"));
            return;
        }
        completion([TDStatus statusFromDict:(NSDictionary *)obj], nil);
    }];
}

- (void)fetchPrefs:(void (^)(TDPrefs * _Nullable prefs, NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/prefs" timeout:5 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || !body) {
            completion(nil, error ?: TDLocalAPIError(-3, @"Empty prefs response"));
            return;
        }
        NSError *jerr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:body options:0 error:&jerr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr ?: TDLocalAPIError(-3, @"Unexpected prefs JSON format"));
            return;
        }
        completion([TDPrefs prefsFromDict:(NSDictionary *)obj], nil);
    }];
}

- (void)fetchDERPMap:(void (^)(NSDictionary * _Nullable derpMap, NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/derpmap" timeout:5 completion:^(NSInteger code, NSData *data, NSError *error) {
        if (error || !data) {
            completion(nil, error ?: TDLocalAPIError(-3, @"Empty DERP map response"));
            return;
        }
        NSError *jerr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jerr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr ?: TDLocalAPIError(-3, @"Unexpected DERP map JSON format"));
            return;
        }
        completion((NSDictionary *)obj, nil);
    }];
}

- (void)pingIP:(NSString *)ip completion:(void (^)(TDPingResult * _Nullable result, NSError * _Nullable error))completion {
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/ping?ip=%@&type=disco", TDEscapePathSegment(ip)];
    [self directRequestMethod:@"POST" path:path timeout:6 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || !body) {
            completion(nil, error ?: TDLocalAPIError(-3, @"Empty ping response"));
            return;
        }
        NSError *jerr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:body options:0 error:&jerr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr ?: TDLocalAPIError(-3, @"Unexpected ping JSON format"));
            return;
        }
        completion([TDPingResult pingFromDict:(NSDictionary *)obj], nil);
    }];
}

- (void)patchPrefs:(NSDictionary *)maskedPrefs completion:(void (^)(TDPrefs * _Nullable prefs, NSError * _Nullable error))completion {
    NSError *jerr = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:maskedPrefs options:0 error:&jerr];
    if (!body) {
        completion(nil, jerr ?: TDLocalAPIError(-3, @"Failed to encode prefs patch"));
        return;
    }
    [[TDHelperClient shared] localAPIWithMethod:@"PATCH" path:@"/localapi/v0/prefs" body:body completion:^(NSInteger code, NSData *respData, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        if (respData.length == 0) {
            completion(nil, TDLocalAPIError(-3, @"Empty prefs response"));
            return;
        }
        NSError *parseErr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:respData options:0 error:&parseErr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, parseErr ?: TDLocalAPIError(-3, @"Unexpected prefs JSON format"));
            return;
        }
        completion([TDPrefs prefsFromDict:(NSDictionary *)obj], nil);
    }];
}

- (void)setWantRunning:(BOOL)running completion:(void (^)(NSError * _Nullable error))completion {
    NSDictionary *patch = @{
        @"WantRunning": @(running),
        @"WantRunningSet": @YES,
        @"CorpDNS": @NO,
        @"CorpDNSSet": @YES,
    };
    [self patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        completion(error);
    }];
}

- (void)disableCorpDNS:(nullable void (^)(NSError * _Nullable error))completion {
    [self patchPrefs:@{@"CorpDNS": @NO, @"CorpDNSSet": @YES} completion:^(TDPrefs *prefs, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)startWithControlURL:(nullable NSString *)controlURL authKey:(nullable NSString *)authKey completion:(void (^)(NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/prefs" timeout:5 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || body.length == 0) {
            completion(error ?: TDLocalAPIError(-3, @"Failed to read current prefs before start"));
            return;
        }
        NSError *parseErr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:body options:0 error:&parseErr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(parseErr ?: TDLocalAPIError(-3, @"Unexpected prefs JSON format"));
            return;
        }

        NSMutableDictionary *prefs = [NSMutableDictionary dictionaryWithDictionary:(NSDictionary *)obj];
        prefs[@"CorpDNS"] = @NO;
        prefs[@"WantRunning"] = @YES;
        prefs[@"LoggedOut"] = @NO;
        if (controlURL.length > 0) {
            prefs[@"ControlURL"] = controlURL;
        }
        NSMutableDictionary *opts = [NSMutableDictionary dictionary];
        opts[@"UpdatePrefs"] = prefs;
        if (authKey.length > 0) {
            opts[@"AuthKey"] = authKey;
        }
        NSError *jerr = nil;
        NSData *reqBody = [NSJSONSerialization dataWithJSONObject:opts options:0 error:&jerr];
        if (!reqBody) {
            completion(jerr ?: TDLocalAPIError(-3, @"Failed to encode start options"));
            return;
        }
        [[TDHelperClient shared] localAPIWithMethod:@"POST" path:@"/localapi/v0/start" body:reqBody completion:^(NSInteger sc, NSData *respData, NSError *startErr) {
            completion(startErr);
        }];
    }];
}

- (void)startLoginInteractive:(void (^)(NSError * _Nullable error))completion {
    [[TDHelperClient shared] localAPIWithMethod:@"POST" path:@"/localapi/v0/login-interactive" body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
}

- (void)logout:(void (^)(NSError * _Nullable error))completion {
    [[TDHelperClient shared] localAPIWithMethod:@"POST" path:@"/localapi/v0/logout" body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
}

- (void)fetchProfiles:(void (^)(NSArray<TDProfile *> * _Nullable profiles, NSString * _Nullable currentID, NSError * _Nullable error))completion {
    [[TDHelperClient shared] localAPIWithMethod:@"GET" path:@"/localapi/v0/profiles/" body:nil completion:^(NSInteger code, NSData *listData, NSError *error) {
        if (error) {
            completion(nil, nil, error);
            return;
        }
        NSMutableArray<TDProfile *> *profiles = [NSMutableArray array];
        if (listData.length > 0) {
            NSError *jerr = nil;
            id arr = [NSJSONSerialization JSONObjectWithData:listData options:0 error:&jerr];
            if (![arr isKindOfClass:[NSArray class]]) {
                completion(nil, nil, jerr ?: TDLocalAPIError(-3, @"Unexpected profiles JSON format"));
                return;
            }
            for (id item in (NSArray *)arr) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [profiles addObject:[TDProfile profileFromDict:(NSDictionary *)item]];
                }
            }
        }
        [[TDHelperClient shared] localAPIWithMethod:@"GET" path:@"/localapi/v0/profiles/current" body:nil completion:^(NSInteger c2, NSData *curData, NSError *e2) {
            if (e2) {
                completion(profiles, nil, e2);
                return;
            }
            NSString *curID = nil;
            if (curData.length > 0) {
                NSError *cerr = nil;
                id cd = [NSJSONSerialization JSONObjectWithData:curData options:0 error:&cerr];
                if (![cd isKindOfClass:[NSDictionary class]]) {
                    completion(profiles, nil, cerr ?: TDLocalAPIError(-3, @"Unexpected current profile JSON format"));
                    return;
                }
                if ([((NSDictionary *)cd)[@"ID"] isKindOfClass:[NSString class]]) {
                    curID = ((NSDictionary *)cd)[@"ID"];
                }
            }
            completion(profiles, curID, nil);
        }];
    }];
}

- (void)switchProfile:(NSString *)profileID completion:(void (^)(NSError * _Nullable error))completion {
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/profiles/%@", TDEscapePathSegment(profileID)];
    [[TDHelperClient shared] localAPIWithMethod:@"POST" path:path body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
}

- (void)createEmptyProfile:(void (^)(NSError * _Nullable error))completion {
    [[TDHelperClient shared] localAPIWithMethod:@"PUT" path:@"/localapi/v0/profiles/" body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
}

- (void)deleteProfile:(NSString *)profileID completion:(void (^)(NSError * _Nullable error))completion {
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/profiles/%@", TDEscapePathSegment(profileID)];
    [[TDHelperClient shared] localAPIWithMethod:@"DELETE" path:path body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
}

- (void)fetchWaitingFiles:(void (^)(NSArray<TDWaitingFile *> * _Nullable files, NSError * _Nullable error))completion {
    [[TDHelperClient shared] localAPIWithMethod:@"GET" path:@"/localapi/v0/files/" body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSMutableArray<TDWaitingFile *> *out = [NSMutableArray array];
        if (respData.length > 0) {
            NSError *jerr = nil;
            id obj = [NSJSONSerialization JSONObjectWithData:respData options:0 error:&jerr];
            if (![obj isKindOfClass:[NSArray class]]) {
                completion(nil, jerr ?: TDLocalAPIError(-3, @"Unexpected waiting files JSON format"));
                return;
            }
            for (id item in (NSArray *)obj) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [out addObject:[TDWaitingFile fileFromDict:(NSDictionary *)item]];
                }
            }
        }
        completion(out, nil);
    }];
}

- (void)deleteWaitingFile:(NSString *)name completion:(void (^)(NSError * _Nullable error))completion {
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/files/%@", TDEscapePathSegment(name)];
    [[TDHelperClient shared] localAPIWithMethod:@"DELETE" path:path body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
}

- (void)downloadWaitingFile:(NSString *)name toPath:(NSString *)destPath completion:(void (^)(NSError * _Nullable error))completion {
    [[TDHelperClient shared] fileGetEscapedFilename:TDEscapePathSegment(name) toPath:destPath completion:^(BOOL ok, NSString *err) {
        if (ok) completion(nil);
        else completion([NSError errorWithDomain:@"TailDeskTaildrop" code:1 userInfo:@{NSLocalizedDescriptionKey: err ?: @"Download failed"}]);
    }];
}

- (void)sendFileAtPath:(NSString *)localPath filename:(NSString *)filename toPeerID:(NSString *)peerID completion:(void (^)(NSError * _Nullable error))completion {
    [[TDHelperClient shared] filePutToPeer:TDEscapePathSegment(peerID)
                           escapedFilename:TDEscapePathSegment(filename)
                                 localPath:localPath
                                completion:^(BOOL ok, NSString *err) {
        if (ok) completion(nil);
        else completion([NSError errorWithDomain:@"TailDeskTaildrop" code:1 userInfo:@{NSLocalizedDescriptionKey: err ?: @"Upload failed"}]);
    }];
}

@end
