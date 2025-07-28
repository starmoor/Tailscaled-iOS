#import "TDLocalAPIClient.h"
#import "TDHelperClient.h"
#import "TDPaths.h"
#import <sys/socket.h>
#import <sys/time.h>
#import <sys/un.h>
#import <unistd.h>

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

static NSData *TDDecodeChunked(NSData *raw) {
    const uint8_t *bytes = raw.bytes;
    NSUInteger len = raw.length;
    NSUInteger pos = 0;
    NSMutableData *out = [NSMutableData data];
    while (pos < len) {
        const uint8_t *crlf = memmem(bytes + pos, len - pos, "\r\n", 2);
        if (!crlf) break;
        NSUInteger lineLen = (NSUInteger)(crlf - (bytes + pos));
        char hexbuf[32];
        if (lineLen >= sizeof(hexbuf)) break;
        memcpy(hexbuf, bytes + pos, lineLen);
        hexbuf[lineLen] = '\0';
        char *semi = strchr(hexbuf, ';');
        if (semi) *semi = '\0';
        unsigned long chunkSize = strtoul(hexbuf, NULL, 16);
        pos = (NSUInteger)(crlf - bytes) + 2;
        if (chunkSize == 0) break;
        if (pos + chunkSize > len) chunkSize = len - pos;
        [out appendBytes:bytes + pos length:chunkSize];
        pos += chunkSize;
        if (pos + 2 <= len && bytes[pos] == '\r' && bytes[pos + 1] == '\n') {
            pos += 2;
        }
    }
    return out;
}

- (void)directRequestMethod:(NSString *)method
                       path:(NSString *)path
                    timeout:(int)timeoutSec
                 completion:(void (^)(NSInteger statusCode, NSData * _Nullable body, NSError * _Nullable error))completion {
    dispatch_async(_queue, ^{
        NSString *sockPath = [TDPaths socketPath];
        int fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) {
            NSError *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSLocalizedDescriptionKey: @"socket() failed"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }
        struct timeval tv = {.tv_sec = timeoutSec, .tv_usec = 0};
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

        struct sockaddr_un addr;
        memset(&addr, 0, sizeof(addr));
        addr.sun_family = AF_UNIX;
        const char *cpath = sockPath.UTF8String;
        if (!cpath || strlen(cpath) >= sizeof(addr.sun_path)) {
            close(fd);
            NSError *err = [NSError errorWithDomain:@"TailDeskLocalAPI" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid socket path"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }
        strcpy(addr.sun_path, cpath);

        if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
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
            if (n <= 0) {
                close(fd);
                NSError *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSLocalizedDescriptionKey: @"write() failed"}];
                dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
                return;
            }
            sent += (NSUInteger)n;
        }

        NSMutableData *resp = [NSMutableData data];
        uint8_t rbuf[8192];
        ssize_t rn;
        while ((rn = read(fd, rbuf, sizeof(rbuf))) > 0) {
            [resp appendBytes:rbuf length:(NSUInteger)rn];
            if (resp.length > 8 * 1024 * 1024) break;
        }
        close(fd);

        const uint8_t *rbytes = resp.bytes;
        const uint8_t *sep = memmem(rbytes, resp.length, "\r\n\r\n", 4);
        if (!sep) {
            NSError *err = [NSError errorWithDomain:@"TailDeskLocalAPI" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"Malformed HTTP response"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(0, nil, err); });
            return;
        }

        NSUInteger hdrLen = (NSUInteger)(sep - rbytes);
        NSString *hdrStr = [[NSString alloc] initWithBytes:rbytes length:hdrLen encoding:NSUTF8StringEncoding] ?: @"";
        NSInteger statusCode = 0;
        NSArray<NSString *> *hdrLines = [hdrStr componentsSeparatedByString:@"\r\n"];
        if (hdrLines.count > 0) {
            NSArray<NSString *> *parts = [hdrLines[0] componentsSeparatedByString:@" "];
            if (parts.count >= 2) statusCode = [parts[1] integerValue];
        }

        NSData *rawBody = [NSData dataWithBytes:sep + 4 length:resp.length - hdrLen - 4];
        NSData *body = [[hdrStr lowercaseString] containsString:@"transfer-encoding: chunked"]
                           ? TDDecodeChunked(rawBody)
                           : rawBody;

        if (statusCode >= 200 && statusCode < 300) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(statusCode, body, nil); });
        } else {
            NSString *msg = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
            msg = [msg stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (msg.length == 0) msg = [NSString stringWithFormat:@"HTTP %ld", (long)statusCode];
            NSError *err = [NSError errorWithDomain:@"TailDeskLocalAPI" code:statusCode userInfo:@{NSLocalizedDescriptionKey: msg}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(statusCode, body, err); });
        }
    });
}

- (void)fetchStatus:(void (^)(TDStatus * _Nullable status, NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/status" timeout:5 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || !body) {
            completion(nil, error);
            return;
        }
        NSError *jerr = nil;
        NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:body options:0 error:&jerr];
        if (![dict isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr);
            return;
        }
        completion([TDStatus statusFromDict:dict], nil);
    }];
}

- (void)fetchPrefs:(void (^)(TDPrefs * _Nullable prefs, NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/prefs" timeout:5 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || !body) {
            completion(nil, error);
            return;
        }
        NSError *jerr = nil;
        NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:body options:0 error:&jerr];
        if (![dict isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr);
            return;
        }
        completion([TDPrefs prefsFromDict:dict], nil);
    }];
}

- (void)fetchDERPMap:(void (^)(NSDictionary * _Nullable derpMap, NSError * _Nullable error))completion {
    [self directRequestMethod:@"GET" path:@"/localapi/v0/derpmap" timeout:5 completion:^(NSInteger code, NSData *data, NSError *error) {
        if (error || !data) {
            completion(nil, error);
            return;
        }
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        completion([obj isKindOfClass:[NSDictionary class]] ? obj : nil, nil);
    }];
}

- (void)pingIP:(NSString *)ip completion:(void (^)(TDPingResult * _Nullable result, NSError * _Nullable error))completion {
    NSString *encoded = [ip stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/ping?ip=%@&type=disco", encoded ?: ip];
    [self directRequestMethod:@"POST" path:path timeout:6 completion:^(NSInteger code, NSData *body, NSError *error) {
        if (error || !body) {
            completion(nil, error);
            return;
        }
        NSError *jerr = nil;
        NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:body options:0 error:&jerr];
        if (![dict isKindOfClass:[NSDictionary class]]) {
            completion(nil, jerr);
            return;
        }
        completion([TDPingResult pingFromDict:dict], nil);
    }];
}

- (void)patchPrefs:(NSDictionary *)maskedPrefs completion:(void (^)(TDPrefs * _Nullable prefs, NSError * _Nullable error))completion {
    NSError *jerr = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:maskedPrefs options:0 error:&jerr];
    if (!body) {
        completion(nil, jerr);
        return;
    }
    [[TDHelperClient shared] localAPIWithMethod:@"PATCH" path:@"/localapi/v0/prefs" body:body completion:^(NSInteger code, NSData *respData, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSDictionary *dict = respData.length > 0 ? [NSJSONSerialization JSONObjectWithData:respData options:0 error:nil] : nil;
        completion([dict isKindOfClass:[NSDictionary class]] ? [TDPrefs prefsFromDict:dict] : nil, nil);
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
        NSMutableDictionary *prefs = [NSMutableDictionary dictionary];
        if (!error && body.length > 0) {
            id obj = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]]) {
                [prefs addEntriesFromDictionary:(NSDictionary *)obj];
            }
        }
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
            completion(jerr);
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
        NSArray *arr = listData.length > 0 ? [NSJSONSerialization JSONObjectWithData:listData options:0 error:nil] : @[];
        NSMutableArray<TDProfile *> *profiles = [NSMutableArray array];
        if ([arr isKindOfClass:[NSArray class]]) {
            for (id item in arr) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [profiles addObject:[TDProfile profileFromDict:item]];
                }
            }
        }
        [[TDHelperClient shared] localAPIWithMethod:@"GET" path:@"/localapi/v0/profiles/current" body:nil completion:^(NSInteger c2, NSData *curData, NSError *e2) {
            NSString *curID = nil;
            if (!e2 && curData.length > 0) {
                NSDictionary *cd = [NSJSONSerialization JSONObjectWithData:curData options:0 error:nil];
                if ([cd isKindOfClass:[NSDictionary class]] && [cd[@"ID"] isKindOfClass:[NSString class]]) {
                    curID = cd[@"ID"];
                }
            }
            completion(profiles, curID, nil);
        }];
    }];
}

- (void)switchProfile:(NSString *)profileID completion:(void (^)(NSError * _Nullable error))completion {
    NSString *encoded = [profileID stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/profiles/%@", encoded ?: profileID];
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
    NSString *encoded = [profileID stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSString *path = [NSString stringWithFormat:@"/localapi/v0/profiles/%@", encoded ?: profileID];
    [[TDHelperClient shared] localAPIWithMethod:@"DELETE" path:path body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        completion(error);
    }];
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

- (void)fetchWaitingFiles:(void (^)(NSArray<TDWaitingFile *> * _Nullable files, NSError * _Nullable error))completion {
    [[TDHelperClient shared] localAPIWithMethod:@"GET" path:@"/localapi/v0/files/" body:nil completion:^(NSInteger code, NSData *respData, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        id obj = respData.length > 0 ? [NSJSONSerialization JSONObjectWithData:respData options:0 error:nil] : @[];
        NSMutableArray<TDWaitingFile *> *out = [NSMutableArray array];
        if ([obj isKindOfClass:[NSArray class]]) {
            for (id item in obj) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [out addObject:[TDWaitingFile fileFromDict:item]];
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
