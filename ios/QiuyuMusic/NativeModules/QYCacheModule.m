#import "QYCacheModule.h"

@implementation QYCacheModule
RCT_EXPORT_MODULE(CacheModule)

+ (BOOL)requiresMainQueueSetup { return NO; }

- (unsigned long long)dirSize:(NSString *)path {
  unsigned long long total = 0;
  NSArray *files = [[NSFileManager defaultManager] subpathsOfDirectoryAtPath:path error:nil];
  for (NSString *f in files) {
    NSString *p = [path stringByAppendingPathComponent:f];
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:nil];
    total += [attr[NSFileSize] unsignedLongLongValue];
  }
  return total;
}

RCT_EXPORT_METHOD(getAppCacheSize:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
  resolve(@([self dirSize:caches]));
}

RCT_EXPORT_METHOD(clearAppCache:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
  [[NSFileManager defaultManager] removeItemAtPath:caches error:nil];
  [[NSFileManager defaultManager] createDirectoryAtPath:caches withIntermediateDirectories:YES attributes:nil error:nil];
  resolve(nil);
}

@end
