#import <Foundation/Foundation.h>
#import "TDModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface TDLocalAPIClient : NSObject

+ (instancetype)shared;

/* Direct Unix socket calls (fast, zero-fork, PermitRead) */
- (void)fetchStatus:(void (^)(TDStatus * _Nullable status, NSError * _Nullable error))completion;
- (void)fetchPrefs:(void (^)(TDPrefs * _Nullable prefs, NSError * _Nullable error))completion;
- (void)fetchDERPMap:(void (^)(NSDictionary * _Nullable derpMap, NSError * _Nullable error))completion;
- (void)pingIP:(NSString *)ip completion:(void (^)(TDPingResult * _Nullable result, NSError * _Nullable error))completion;

/* Privileged LocalAPI calls routed via setuid-root taildesk-helper (PermitWrite) */
- (void)patchPrefs:(NSDictionary *)maskedPrefs completion:(void (^)(TDPrefs * _Nullable prefs, NSError * _Nullable error))completion;
/**
 * Updates WantRunning. Always forces CorpDNS = NO for iOS system DNS and
 * Shadowrocket coexistence.
 */
- (void)setWantRunning:(BOOL)running completion:(void (^)(NSError * _Nullable error))completion;
- (void)disableCorpDNS:(nullable void (^)(NSError * _Nullable error))completion;
- (void)startWithControlURL:(nullable NSString *)controlURL authKey:(nullable NSString *)authKey completion:(void (^)(NSError * _Nullable error))completion;
- (void)startLoginInteractive:(void (^)(NSError * _Nullable error))completion;
- (void)logout:(void (^)(NSError * _Nullable error))completion;

- (void)fetchProfiles:(void (^)(NSArray<TDProfile *> * _Nullable profiles, NSString * _Nullable currentID, NSError * _Nullable error))completion;
- (void)switchProfile:(NSString *)profileID completion:(void (^)(NSError * _Nullable error))completion;
- (void)createEmptyProfile:(void (^)(NSError * _Nullable error))completion;
- (void)deleteProfile:(NSString *)profileID completion:(void (^)(NSError * _Nullable error))completion;

/* Taildrop */
- (void)fetchWaitingFiles:(void (^)(NSArray<TDWaitingFile *> * _Nullable files, NSError * _Nullable error))completion;
- (void)deleteWaitingFile:(NSString *)name completion:(void (^)(NSError * _Nullable error))completion;
- (void)downloadWaitingFile:(NSString *)name toPath:(NSString *)destPath completion:(void (^)(NSError * _Nullable error))completion;
- (void)sendFileAtPath:(NSString *)localPath filename:(NSString *)filename toPeerID:(NSString *)peerID completion:(void (^)(NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
