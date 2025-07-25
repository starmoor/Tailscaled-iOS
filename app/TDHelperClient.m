#import "TDHelperClient.h"
#import "TDPaths.h"
#import <spawn.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

@implementation TDHelperResult
@end

@implementation TDDaemonInfo
@end

@implementation TDHelperClient {
    dispatch_queue_t _queue;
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
    }
    return self;
}

static NSData *TDReadAllFD(int fd) {
    NSMutableData *data = [NSMutableData data];
    uint8_t buf[4096];
    ssize_t n;
    while ((n = read(fd, buf, sizeof(buf))) > 0) {
        [data appendBytes:buf length:(NSUInteger)n];
    }
    return data;
}

- (void)runArgs:(NSArray<NSString *> *)args
          stdin:(nullable NSData *)stdinData
     completion:(void (^)(TDHelperResult *result))completion {
    dispatch_async(_queue, ^{
        TDHelperResult *res = [TDHelperResult new];
        res.exitCode = -1;
        res.stdoutString = @"";
        res.stderrString = @"";

        NSString *helperPath = [TDPaths helperPath];
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:helperPath]) {
            res.stderrString = [NSString stringWithFormat:@"Helper not found: %@", helperPath];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(res); });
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
            dispatch_async(dispatch_get_main_queue(), ^{ completion(res); });
            return;
        }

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
            dispatch_async(dispatch_get_main_queue(), ^{ completion(res); });
            return;
        }

        if (stdinData.length > 0) {
            const uint8_t *bytes = stdinData.bytes;
            size_t total = stdinData.length;
            size_t written = 0;
            while (written < total) {
                ssize_t w = write(inPipe[1], bytes + written, total - written);
                if (w <= 0) break;
                written += (size_t)w;
            }
        }
        close(inPipe[1]);

        __block NSData *errData = nil;
        int errReadFD = errPipe[0];
        dispatch_group_t grp = dispatch_group_create();
        dispatch_group_async(grp, self->_queue, ^{
            errData = TDReadAllFD(errReadFD);
            close(errReadFD);
        });
        NSData *outData = TDReadAllFD(outPipe[0]);
        close(outPipe[0]);
        dispatch_group_wait(grp, DISPATCH_TIME_FOREVER);

        int status = 0;
        waitpid(pid, &status, 0);
        res.exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : 128;
        res.stdoutString = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] ?: @"";
        res.stderrString = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] ?: @"";

        dispatch_async(dispatch_get_main_queue(), ^{
            completion(res);
        });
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
        if (res.exitCode != 0 || res.stdoutString.length == 0) {
            completion(info);
            return;
        }
        NSData *d = [res.stdoutString dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) {
            info.running = [obj[@"daemon_running"] boolValue];
            info.port = [obj[@"port"] integerValue];
            info.tailscaledMemBytes = [obj[@"tailscaled_mem"] unsignedLongLongValue];
            info.tailscaledCpuNs = [obj[@"tailscaled_cpu_ns"] unsignedLongLongValue];
            info.tailscaledUptimeSec = [obj[@"tailscaled_uptime"] longValue];
            info.guardMemBytes = [obj[@"guard_mem"] unsignedLongLongValue];
            info.guardCpuNs = [obj[@"guard_cpu_ns"] unsignedLongLongValue];
            info.sampleNs = [obj[@"sample_ns"] unsignedLongLongValue];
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
        NSString *out = res.stdoutString;
        if (![out hasPrefix:@"STATUS "]) {
            NSString *msg = res.stderrString.length > 0 ? res.stderrString : @"localapi helper failed";
            NSError *err = [NSError errorWithDomain:@"TailDeskHelper" code:res.exitCode userInfo:@{NSLocalizedDescriptionKey: msg}];
            completion(0, nil, err);
            return;
        }
        NSRange nl = [out rangeOfString:@"\n"];
        NSInteger code = 0;
        NSString *bodyStr = @"";
        if (nl.location != NSNotFound) {
            NSString *firstLine = [out substringToIndex:nl.location];
            code = [[firstLine substringFromIndex:7] integerValue];
            bodyStr = [out substringFromIndex:nl.location + 1];
        } else {
            code = [[out substringFromIndex:7] integerValue];
        }
        NSData *bData = [bodyStr dataUsingEncoding:NSUTF8StringEncoding];
        if (code >= 200 && code < 300) {
            completion(code, bData, nil);
        } else {
            NSString *errMsg = bodyStr.length > 0 ? [bodyStr stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                                                  : [NSString stringWithFormat:@"HTTP %ld", (long)code];
            NSError *err = [NSError errorWithDomain:@"TailDeskLocalAPI" code:code userInfo:@{NSLocalizedDescriptionKey: errMsg}];
            completion(code, bData, err);
        }
    }];
}

- (void)filePutToPeer:(NSString *)peerID
      escapedFilename:(NSString *)escapedFilename
            localPath:(NSString *)localPath
           completion:(void (^)(BOOL ok, NSString * _Nullable err))completion {
    [self runArgs:@[@"file-put", peerID, escapedFilename, localPath] stdin:nil completion:^(TDHelperResult *res) {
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
    [self runArgs:@[@"file-get", escapedFilename, destPath] stdin:nil completion:^(TDHelperResult *res) {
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
    [self runArgs:@[@"netcheck"] stdin:nil completion:^(TDHelperResult *res) {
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
