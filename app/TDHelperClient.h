#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDHelperResult : NSObject
@property (nonatomic, assign) int exitCode;
@property (nonatomic, copy) NSData *stdoutData;
@property (nonatomic, copy) NSString *stdoutString;
@property (nonatomic, copy) NSString *stderrString;
@end

@interface TDDaemonInfo : NSObject
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) NSInteger port;
@property (nonatomic, assign) unsigned long long tailscaledMemBytes;
@property (nonatomic, assign) unsigned long long tailscaledCpuNs;
@property (nonatomic, assign) long tailscaledUptimeSec;
@property (nonatomic, assign) unsigned long long guardMemBytes;
@property (nonatomic, assign) unsigned long long guardCpuNs;
@property (nonatomic, assign) unsigned long long sampleNs;
@end

@interface TDHelperClient : NSObject

+ (instancetype)shared;

- (void)runArgs:(NSArray<NSString *> *)args
          stdin:(nullable NSData *)stdinData
     completion:(void (^)(TDHelperResult *result))completion;

- (void)daemonAction:(NSString *)action completion:(void (^)(BOOL ok, NSString * _Nullable err))completion;
- (void)routeCheck:(void (^)(BOOL ok, NSString *output))completion;
- (void)setPort:(NSInteger)port completion:(void (^)(BOOL ok, NSString * _Nullable err))completion;
- (void)getDaemonInfo:(void (^)(TDDaemonInfo *info))completion;
- (void)readLog:(NSString *)which lines:(NSInteger)lines completion:(void (^)(NSString *content))completion;
- (void)clearLog:(NSString *)which completion:(void (^)(BOOL ok, NSString * _Nullable err))completion;

- (void)localAPIWithMethod:(NSString *)method
                      path:(NSString *)path
                      body:(nullable NSData *)body
                completion:(void (^)(NSInteger statusCode, NSData * _Nullable bodyData, NSError * _Nullable error))completion;

- (void)filePutToPeer:(NSString *)peerID
      escapedFilename:(NSString *)escapedFilename
            localPath:(NSString *)localPath
           completion:(void (^)(BOOL ok, NSString * _Nullable err))completion;

- (void)fileGetEscapedFilename:(NSString *)escapedFilename
                        toPath:(NSString *)destPath
                    completion:(void (^)(BOOL ok, NSString * _Nullable err))completion;

- (void)runNetcheck:(void (^)(NSDictionary * _Nullable report, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
