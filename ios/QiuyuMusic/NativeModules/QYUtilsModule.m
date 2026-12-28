#import "QYUtilsModule.h"
#import <UIKit/UIKit.h>
#import <ifaddrs.h>
#import <arpa/inet.h>

@implementation QYUtilsModule
RCT_EXPORT_MODULE(UtilsModule)

+ (BOOL)requiresMainQueueSetup { return NO; }
- (NSArray<NSString *> *)supportedEvents { return @[@"screen-state", @"screen-size-changed"]; }

RCT_EXPORT_METHOD(exitApp) {
  // iOS 不允许应用主动退出，交由系统管理
}

RCT_EXPORT_METHOD(screenkeepAwake) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [UIApplication sharedApplication].idleTimerDisabled = YES;
  });
}

RCT_EXPORT_METHOD(screenUnkeepAwake) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [UIApplication sharedApplication].idleTimerDisabled = NO;
  });
}

RCT_EXPORT_METHOD(getDeviceName:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  dispatch_async(dispatch_get_main_queue(), ^{
    resolve([UIDevice currentDevice].name ?: @"iPhone");
  });
}

RCT_EXPORT_METHOD(getSupportedAbis:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  resolve(@[@"arm64"]);
}

RCT_EXPORT_METHOD(getSystemLocales:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  // 与 Android UtilsModule.getSystemLocales 一致，返回 "zh_cn" / "en_us" 字符串（不能返回数组）
  NSString *preferred = [NSLocale preferredLanguages].firstObject ?: @"zh-Hans-CN";
  NSLocale *locale = [[NSLocale alloc] initWithLocaleIdentifier:preferred];
  NSString *language = [locale objectForKey:NSLocaleLanguageCode] ?: @"zh";
  NSString *country = [locale objectForKey:NSLocaleCountryCode] ?: @"CN";
  if ([language isEqualToString:@"zh"] && [country isEqualToString:@"TW"]) country = @"TW";
  if ([language isEqualToString:@"zh"] && [country isEqualToString:@"HK"]) country = @"HK";
  NSString *result = country.length ? [NSString stringWithFormat:@"%@_%@", language.lowercaseString, country.lowercaseString] : language.lowercaseString;
  resolve(result);
}

RCT_EXPORT_METHOD(getWIFIIPV4Address:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSString *ip = @"";
  struct ifaddrs *interfaces = NULL;
  if (getifaddrs(&interfaces) == 0) {
    for (struct ifaddrs *ifa = interfaces; ifa; ifa = ifa->ifa_next) {
      if (ifa->ifa_addr && ifa->ifa_addr->sa_family == AF_INET &&
          strcmp(ifa->ifa_name, "en0") == 0) {
        char buf[INET_ADDRSTRLEN];
        inet_ntop(AF_INET, &((struct sockaddr_in *)ifa->ifa_addr)->sin_addr, buf, sizeof(buf));
        ip = [NSString stringWithUTF8String:buf];
        break;
      }
    }
    freeifaddrs(interfaces);
  }
  resolve(ip);
}

RCT_EXPORT_METHOD(getStatusBarHeight:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  CGFloat h = 0;
  if (@available(iOS 13.0, *)) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
      if ([scene isKindOfClass:[UIWindowScene class]]) {
        UIWindowScene *ws = (UIWindowScene *)scene;
        // 优先取窗口安全区顶部（iOS 27 上 statusBarFrame 在部分场景为 0）
        for (UIWindow *w in ws.windows) {
          if (w.isKeyWindow) h = MAX(h, w.safeAreaInsets.top);
        }
        h = MAX(h, ws.statusBarManager.statusBarFrame.size.height);
      }
    }
  }
  if (h <= 0) h = [UIApplication sharedApplication].statusBarFrame.size.height;
  if (h <= 0) h = 47;
  resolve(@(h));
}


RCT_EXPORT_METHOD(writeDiagnosticLog:(NSString *)line) {
  static NSString *logPath = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    logPath = [docs stringByAppendingPathComponent:@"qiuyu-diag.log"];
  });
  NSString *full = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date].description, line ?: @""];
  NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
  if (fh) { [fh seekToEndOfFile]; [fh writeData:[full dataUsingEncoding:NSUTF8StringEncoding]]; [fh closeFile]; }
  else { [full writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
}

RCT_EXPORT_METHOD(readDiagnosticLog:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
  NSMutableString *all = [NSMutableString string];
  for (NSString *name in @[@"qiuyu-userapi.log", @"qiuyu-diag.log"]) {
    NSString *p = [docs stringByAppendingPathComponent:name];
    NSString *c = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
    if (c.length) { [all appendFormat:@"=== %@ ===\n%@", name, c]; }
  }
  resolve(all.length ? all : @"(empty)");
}

RCT_EXPORT_METHOD(getWindowSize:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  // JS 侧 windowSizeTools.getWindowSize 会再除以 Dimensions.scale，
  // 与 Android 一致返回物理像素，避免 iOS 尺寸被二次缩小
  CGSize size = [UIScreen mainScreen].bounds.size;
  CGFloat scale = [UIScreen mainScreen].scale;
  resolve(@{ @"width": @(size.width * scale), @"height": @(size.height * scale) });
}

RCT_EXPORT_METHOD(listenWindowSizeChanged) {}

RCT_EXPORT_METHOD(isNotificationsEnabled:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  resolve(@(YES));
}

RCT_EXPORT_METHOD(openNotificationPermissionActivity:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  resolve(@(YES));
}

RCT_EXPORT_METHOD(shareText:(NSString *)shareTitle title:(NSString *)title text:(NSString *)text) {
  dispatch_async(dispatch_get_main_queue(), ^{
    UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[text ?: @""] applicationActivities:nil];
    UIWindow *window = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
      if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
          if (w.isKeyWindow) { window = w; break; }
        }
        break;
      }
    }
    UIViewController *root = window.rootViewController;
    if (root) [root presentViewController:vc animated:YES completion:nil];
  });
}

RCT_EXPORT_METHOD(isIgnoringBatteryOptimization:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  resolve(@(YES));
}

RCT_EXPORT_METHOD(requestIgnoreBatteryOptimization:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  resolve(@(YES));
}

RCT_EXPORT_METHOD(installApk:(NSString *)filePath fileProviderAuthority:(NSString *)authority) {}

@end
