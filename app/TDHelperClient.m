#import "TDHelperClient.h"
#import "TDPaths.h"
#import <errno.h>
#import <fcntl.h>
#import <signal.h>
#import <spawn.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

static const NSTimeInterval kTDDefaultTimeout = 30.0;
static const NSTimeInterval kTDNetcheckTimeout = 45.0;
static const NSTimeInterval kTDFileTransferTimeout = 150.0;

@implementation TDHelperResult
@end

@implementation TDDaemonInfo
@end

@implementation TDHelperClient {
    dispatch_queue_t _queue;
    dispatch_queue_t _ioQueue;
    dispatch_semaphore_t _concurrencyLimit;
}

+ (instancetype)shared {
    static TDHelperClient *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [TDHelperClient new];
    });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.starmoor.taildesk.helper", DISPATCH_QUEUE_CONCURRENT);
        _ioQueue = dispatch_queue_create("com.starmoor.taildesk.helper.io", DISPATCH_QUEUE_CONCURRENT);
        _concurrencyLimit = dispatch_semaphore_create(6);
    }
    return self;
}

static NSData *TDReadAllFD(int fd) {
    NSMutableData *data = [NSMutableData data];
    uint8_t buf[4096];
    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        [data appendBytes:buf length:(NSUInteger)n];
    }
    return data;
}

static NSString *TDDecodeLossyUTF8(NSData * _Nullable data) {
    if (data.length == 0) return @"";
    const uint8_t *bytes = data.bytes;
    NSUInteger len = data.length;

    /* Skip leading UTF-8 continuation bytes (e.g. read-log seeking mid-character). */
    NSUInteger offset = 0;
    while (offset < len && (bytes[offset] & 0xC0) == 0x80) {
        offset++;
    }
    if (offset >= len) return @"";

    NSString *strict = [[NSString alloc] initWithBytes:bytes + offset
                                                length:len - offset
                                              encoding:NSUTF8StringEncoding];
    if (strict) return strict;

    /* Lossy fallback: copy valid UTF-8 sequences and replace invalid bytes with U+FFFD. */
    static const uint8_t kReplacement[3] = {0xEF, 0xBF, 0xBD};
    NSMutableData *sanitized = [NSMutableData dataWithCapacity:len - offset];
    NSUInteger i = offset;
    while (i < len) {
        uint8_t b0 = bytes[i];
        if (b0 < 0x80) {
            [sanitized appendBytes:&b0 length:1];
            i += 1;
        } else if ((b0 & 0xE0) == 0xC0 && i + 1 < len && (bytes[i + 1] & 0xC0) == 0x80 && b0 >= 0xC2) {
            [sanitized appendBytes:bytes + i length:2];
            i += 2;
        } else if ((b0 & 0xF0) == 0xE0 && i + 2 < len &&
                   (bytes[i + 1] & 0xC0) == 0x80 && (bytes[i + 2] & 0xC0) == 0x80 &&
                   !(b0 == 0xE0 && bytes[i + 1] < 0xA0) &&
                   !(b0 == 0xED && bytes[i + 1] >= 0xA0)) {
            [sanitized appendBytes:bytes + i length:3];
            i += 3;
        } else if ((b0 & 0xF8) == 0xF0 && i + 3 < len &&
                   (bytes[i + 1] & 0xC0) == 0x80 && (bytes[i + 2] & 0xC0) == 0x80 && (bytes[i + 3] & 0xC0) == 0x80 &&
                   b0 <= 0xF4 &&
                   !(b0 == 0xF0 && bytes[i + 1] < 0x90) &&
                   !(b0 == 0xF4 && bytes[i + 1] >= 0x90)) {
            [sanitized appendBytes:bytes + i length:4];
            i += 4;
        } else {
            [sanitized appendBytes:kReplacement length:3];
            i += 1;
        }
    }
    return [[NSString alloc] initWithData:sanitized encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithBytes:bytes + offset length:len - offset encoding:NSISOLatin1StringEncoding]
        ?: @"";
}

static NSNumber * _Nullable TDNum(NSDictionary *dict, NSString *key) {
    id val = dict[key];
    return [val isKindOfClass:[NSNumber class]] ? (NSNumber *)val : nil;
}

- (void)runArgs:(NSArray<NSString *> *)args
          stdin:(nullable NSData *)stdinData
     completion:(void (^)(TDHelperResult *result))completion {
    [self runArgs:args stdin:stdinData timeout:kTDDefaultTimeout completion:completion];
}

- (void)runArgs:(NSArray<NSString *> *)args
          stdin:(nullable NSData *)stdinData
        timeout:(NSTimeInterval)timeoutSec
     completion:(void (^)(TDHelperResult *result))completion {
    dispatch_async(_queue, ^{
        dispatch_semaphore_wait(self->_concurrencyLimit, DISPATCH_TIME_FOREVER);

        TDHelperResult *res = [TDHelperResult new];
        res.exitCode = -1;
        res.stdoutData = [NSData data];
        res.stdoutString = @"";
        res.stderrString = @"";

        void (^finish)(void) = ^{
            dispatch_semaphore_signal(self->_concurrencyLimit);
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(res);
            });
        };

        NSString *helperPath = [TDPaths helperPath];
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:helperPath]) {
            res.stderrString = [NSString stringWithFormat:@"Helper not found: %@", helperPath];
            finish();
            return;
        }

        int inPipe[2] = {-1, -1};
        int outPipe[2] = {-1, -1};
        int errPipe[2] = {-1, -1};
        if (pipe(inPipe) != 0 || pipe(outPipe) != 0 || pipe(errPipe) != 0) {
            res.stderrString = @"pipe() failed";
            if (inPipe[0] >= 0) { close(inPipe[0]); close(inPipe[1]); }
            if (outPipe[0] >= 0) { close(outPipe[0]); close(outPipe[1]); }
            if (errPipe[0] >= 0) { close(errPipe[0]); close(errPipe[1]); }
            finish();
            return;
        }
        fcntl(inPipe[1], F_SETNOSIGPIPE, 1);

        posix_spawn_file_actions_t actions;
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, inPipe[0], STDIN_FILENO);
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDOUT_FILENO);
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], STDERR_FILENO);
        posix_spawn_file_actions_addclose(&actions, inPipe[0]);
        posix_spawn_file_actions_addclose(&actions, inPipe[1]);
        posix_spawn_file_actions_addclose(&actions, outPipe[0]);
        posix_spawn_file_actions_addclose(&actions, outPipe[1]);
        posix_spawn_file_actions_addclose(&actions, errPipe[0]);
        posix_spawn_file_actions_addclose(&actions, errPipe[1]);

        NSUInteger argc = args.count + 1;
        char **argv = calloc(argc + 1, sizeof(char *));
        argv[0] = strdup(helperPath.UTF8String);
        for (NSUInteger i = 0; i < args.count; i++) {
            argv[i + 1] = strdup(args[i].UTF8String);
        }
        argv[argc] = NULL;

        pid_t pid = 0;
        int rc = posix_spawn(&pid, helperPath.UTF8String, &actions, NULL, argv, environ);
        posix_spawn_file_actions_destroy(&actions);
        for (NSUInteger i = 0; i < argc; i++) free(argv[i]);
        free(argv);

        close(inPipe[0]);
        close(outPipe[1]);
        close(errPipe[1]);

        if (rc != 0) {
            close(inPipe[1]);
            close(outPipe[0]);
            close(errPipe[0]);
            res.stderrString = [NSString stringWithFormat:@"posix_spawn failed: %d", rc];
            finish();
            return;
        }

        __block NSData *outData = nil;
        __block NSData *errData = nil;
        int inWriteFD = inPipe[1];
        int outReadFD = outPipe[0];
        int errReadFD = errPipe[0];

        dispatch_group_t grp = dispatch_group_create();

        if (stdinData.length > 0) {
            NSData *stdinCopy = [stdinData copy];
            dispatch_group_async(grp, self->_ioQueue, ^{
                const uint8_t *bytes = stdinCopy.bytes;
                size_t total = stdinCopy.length;
                size_t written = 0;
                while (written < total) {
                    ssize_t w = write(inWriteFD, bytes + written, total - written);
                    if (w < 0) {
                        if (errno == EINTR) continue;
                        break;
                    }
                    if (w == 0) break;
                    written += (size_t)w;
                }
                close(inWriteFD);
            });
        } else {
            close(inWriteFD);
        }

        dispatch_group_async(grp, self->_ioQueue, ^{
            outData = TDReadAllFD(outReadFD);
            close(outReadFD);
        });

        dispatch_group_async(grp, self->_ioQueue, ^{
            errData = TDReadAllFD(errReadFD);
            close(errReadFD);
        });

        int64_t timeoutNs = (int64_t)(MAX(1.0, timeoutSec) * (double)NSEC_PER_SEC);
        dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, timeoutNs);
        BOOL timedOut = (dispatch_group_wait(grp, deadline) != 0);

        int status = 0;
        if (timedOut) {
            kill(pid, SIGTERM);
            dispatch_time_t grace = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC));
            if (dispatch_group_wait(grp, grace) != 0) {
                kill(pid, SIGKILL);
            }
            while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
            dispatch_group_wait(grp, DISPATCH_TIME_FOREVER);

            res.exitCode = -1;
            res.stdoutData = outData ?: [NSData data];
            res.stdoutString = TDDecodeLossyUTF8(outData);
            res.stderrString = @"Request timed out";
            finish();
            return;
        }

        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
        res.exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : 128;
        res.stdoutData = outData ?: [NSData data];
        res.stdoutString = TDDecodeLossyUTF8(outData);
        res.stderrString = TDDecodeLossyUTF8(errData);

        finish();
    });
}

- (void)daemonAction:(NSString *)action completion:(void (^)(BOOL ok, NSString * _Nullable err))completion {
    [self runArgs:@[@"daemon", action] stdin:nil completion:^(TDHelperResult *res) {
        if (res.exitCode == 0) {
            completion(YES, nil);
        } else {
            NSString *msg = res.stderrString.length > 0 ? res.stderrString : res.stdoutString;
            completion(NO, msg.length > 0 ? msg : [NSString stringWithFormat:@"exit %d", res.exitCode]);
        }
    }];
}

- (void)routeCheck:(void (^)(BOOL ok, NSString *output))completion {
    [self runArgs:@[@"route-check"] stdin:nil completion:^(TDHelperResult *res) {
        NSMutableString *out = [NSMutableString string];
        if (res.stdoutString.length > 0) [out appendString:res.stdoutString];
        if (res.stderrString.length > 0) {
            if (out.length > 0) [out appendString:@"\n"];
            [out appendString:res.stderrString];
        }
        completion(res.exitCode == 0, [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
    }];
}

- (void)setPort:(NSInteger)port completion:(void (^)(BOOL ok, NSString * _Nullable err))completion {
    [self runArgs:@[@"set-port", [NSString stringWithFormat:@"%ld", (long)port]] stdin:nil completion:^(TDHelperResult *res) {
        if (res.exitCode == 0) completion(YES, nil);
        else completion(NO, res.stderrString.length > 0 ? res.stderrString : @"Failed to set port");
    }];
}

- (void)getDaemonInfo:(void (^)(TDDaemonInfo *info))completion {
    [self runArgs:@[@"get-info"] stdin:nil completion:^(TDHelperResult *res) {
        TDDaemonInfo *info = [TDDaemonInfo new];
        if (res.exitCode != 0 || res.stdoutData.length == 0) {
            completion(info);
            return;
        }
        id obj = [NSJSONSerialization JSONObjectWithData:res.stdoutData options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) {
            NSDictionary *d = (NSDictionary *)obj;
            info.running = [TDNum(d, @"daemon_running") boolValue];
            info.port = [TDNum(d, @"port") integerValue];
            info.tailscaledMemBytes = [TDNum(d, @"tailscaled_mem") unsignedLongLongValue];
            info.tailscaledCpuNs = [TDNum(d, @"tailscaled_cpu_ns") unsignedLongLongValue];
            info.tailscaledUptimeSec = [TDNum(d, @"tailscaled_uptime") longValue];
            info.guardMemBytes = [TDNum(d, @"guard_mem") unsignedLongLongValue];
            info.guardCpuNs = [TDNum(d, @"guard_cpu_ns") unsignedLongLongValue];
            info.sampleNs = [TDNum(d, @"sample_ns") unsignedLongLongValue];
        }
        completion(info);
    }];
}

- (void)readLog:(NSString *)which lines:(NSInteger)lines completion:(void (^)(NSString *content))completion {
    [self runArgs:@[@"read-log", which, [NSString stringWithFormat:@"%ld", (long)lines]] stdin:nil completion:^(TDHelperResult *res) {
        completion(res.stdoutString ?: @"");
    }];
}

- (void)clearLog:(NSString *)which completion:(void (^)(BOOL ok, NSString * _Nullable err))completion {
    [self runArgs:@[@"clear-log", which] stdin:nil completion:^(TDHelperResult *res) {
        completion(res.exitCode == 0, res.exitCode == 0 ? nil : res.stderrString);
    }];
}

- (void)localAPIWithMethod:(NSString *)method
                      path:(NSString *)path
                      body:(nullable NSData *)body
                completion:(void (^)(NSInteger statusCode, NSData * _Nullable bodyData, NSError * _Nullable error))completion {
    [self runArgs:@[@"localapi", method, path] stdin:body completion:^(TDHelperResult *res) {
        NSData *rawOut = res.stdoutData;
        const uint8_t *bytes = rawOut.bytes;
        NSUInteger len = rawOut.length;

        if (len < 7 || memcmp(bytes, "STATUS ", 7) != 0) {
            NSString *msg = res.stderrString.length > 0 ? res.stderrString : @"localapi helper failed";
            NSError *err = [NSError errorWithDomain:@"TailDeskHelper" code:res.exitCode userInfo:@{NSLocalizedDescriptionKey: msg}];
            completion(0, nil, err);
            return;
        }

        const uint8_t *nl = memchr(bytes, '\n', len);
        NSUInteger statusLen = nl ? (NSUInteger)(nl - (bytes + 7)) : (len - 7);
        NSString *statusStr = [[NSString alloc] initWithBytes:bytes + 7 length:statusLen encoding:NSUTF8StringEncoding] ?: @"";
        NSInteger code = [statusStr integerValue];

        NSData *bData = [NSData data];
        if (nl) {
            NSUInteger bodyOffset = (NSUInteger)((nl + 1) - bytes);
            if (bodyOffset < len) {
                bData = [NSData dataWithBytes:bytes + bodyOffset length:len - bodyOffset];
            }
        }

        if (code >= 200 && code < 300) {
            completion(code, bData, nil);
        } else {
            NSString *errMsg = [TDDecodeLossyUTF8(bData) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (errMsg.length == 0) {
                errMsg = [NSString stringWithFormat:@"HTTP %ld", (long)code];
            }
            NSError *err = [NSError errorWithDomain:@"TailDeskLocalAPI" code:code userInfo:@{NSLocalizedDescriptionKey: errMsg}];
            completion(code, bData, err);
        }
    }];
}

- (void)filePutToPeer:(NSString *)peerID
      escapedFilename:(NSString *)escapedFilename
            localPath:(NSString *)localPath
           completion:(void (^)(BOOL ok, NSString * _Nullable err))completion {
    [self runArgs:@[@"file-put", peerID, escapedFilename, localPath] stdin:nil timeout:kTDFileTransferTimeout completion:^(TDHelperResult *res) {
        if (res.exitCode == 0) {
            completion(YES, nil);
        } else {
            NSString *msg = res.stderrString.length > 0 ? res.stderrString : res.stdoutString;
            msg = [msg stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            completion(NO, msg.length > 0 ? msg : @"Taildrop upload failed");
        }
    }];
}

- (void)fileGetEscapedFilename:(NSString *)escapedFilename
                        toPath:(NSString *)destPath
                    completion:(void (^)(BOOL ok, NSString * _Nullable err))completion {
    [self runArgs:@[@"file-get", escapedFilename, destPath] stdin:nil timeout:kTDFileTransferTimeout completion:^(TDHelperResult *res) {
        if (res.exitCode == 0) {
            completion(YES, nil);
        } else {
            NSString *msg = res.stderrString.length > 0 ? res.stderrString : res.stdoutString;
            msg = [msg stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            completion(NO, msg.length > 0 ? msg : @"Taildrop download failed");
        }
    }];
}

- (void)runNetcheck:(void (^)(NSDictionary * _Nullable report, NSError * _Nullable error))completion {
    [self runArgs:@[@"netcheck"] stdin:nil timeout:kTDNetcheckTimeout completion:^(TDHelperResult *res) {
        if (res.exitCode != 0 || res.stdoutString.length == 0) {
            NSError *err = [NSError errorWithDomain:@"TailDeskNetcheck"
                                               code:res.exitCode
                                           userInfo:@{NSLocalizedDescriptionKey: res.stderrString.length > 0 ? res.stderrString : @"netcheck failed"}];
            completion(nil, err);
            return;
        }
        NSRange brace = [res.stdoutString rangeOfString:@"{"];
        NSString *jsonStr = (brace.location != NSNotFound) ? [res.stdoutString substringFromIndex:brace.location] : res.stdoutString;
        NSData *data = [jsonStr dataUsingEncoding:NSUTF8StringEncoding];
        NSError *jErr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jErr];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, jErr ?: [NSError errorWithDomain:@"TailDeskNetcheck" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid JSON"}]);
            return;
        }
        completion(obj, nil);
    }];
}

@end
