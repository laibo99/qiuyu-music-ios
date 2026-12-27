#import "AppDelegate.h"
#import <React/RCTBundleURLProvider.h>
#import <UIKit/UIKit.h>
#import <signal.h>
#import <fcntl.h>
#import <unistd.h>

static char gQiyuCrashPath[1024] = {0};
static char gQiyuBootPath[1024] = {0};
static BOOL gQiyuHasCrashHandler = NO;
static UIWindow *gQiyuAlertWindow = nil;

static void qyWriteText(const char *path, NSString *text, BOOL append) {
  if (!path || path[0] == 0) return;
  int fd = open(path, append ? (O_WRONLY | O_CREAT | O_APPEND) : (O_WRONLY | O_CREAT | O_TRUNC), 0644);
  if (fd < 0) return;
  NSData *d = [text dataUsingEncoding:NSUTF8StringEncoding];
  (void)write(fd, d.bytes, d.length);
  close(fd);
}

static void qyBoot(NSString *step) {
  NSString *line = [NSString stringWithFormat:@"%@ %.3f %@\n",
                    [NSDate date], [[NSProcessInfo processInfo] systemUptime], step];
  qyWriteText(gQiyuBootPath, line, YES);
}

static void qySignalHandler(int sig) {
  NSString *s = [NSString stringWithFormat:@"SIGNAL %d (%@)\n", sig, [NSThread callStackSymbols].description];
  qyWriteText(gQiyuCrashPath, s, NO);
  signal(sig, SIG_DFL);
  raise(sig);
}

static void qyUncaughtExceptionHandler(NSException *exception) {
  NSString *s = [NSString stringWithFormat:@"NSException: %@\nReason: %@\nStack:\n%@\n",
                 exception.name, exception.reason,
                 [exception.callStackSymbols componentsJoinedByString:@"\n"]];
  qyWriteText(gQiyuCrashPath, s, NO);
}

@implementation AppDelegate

- (void)qyShowCrashAlert:(NSString *)message logPath:(NSString *)logPath {
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    if (gQiyuAlertWindow) return;
    UIViewController *root = UIApplication.sharedApplication.delegate.window.rootViewController;
    if (root) {
      NSString *show0 = message.length > 3200 ? [message substringToIndex:3200] : message;
      UIAlertController *ac0 = [UIAlertController alertControllerWithTitle:@"上次崩溃原因（请截图发我）"
                                                                   message:show0
                                                            preferredStyle:UIAlertControllerStyleAlert];
      [ac0 addAction:[UIAlertAction actionWithTitle:@"清除日志" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
      }]];
      [root presentViewController:ac0 animated:NO completion:nil];
      return;
    }
    gQiyuAlertWindow = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    gQiyuAlertWindow.windowLevel = UIWindowLevelAlert + 100;
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    gQiyuAlertWindow.rootViewController = vc;
    [gQiyuAlertWindow makeKeyAndVisible];

    NSString *show = message.length > 3200 ? [message substringToIndex:3200] : message;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"上次崩溃原因（请截图发我）"
                                                                message:show
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除日志" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
      gQiyuAlertWindow.hidden = YES;
      gQiyuAlertWindow = nil;
    }]];
    [vc presentViewController:ac animated:NO completion:nil];
  });
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
  if (!gQiyuHasCrashHandler) {
    gQiyuHasCrashHandler = YES;
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *logPath = [docs stringByAppendingPathComponent:@"qiuyu-crash.log"];
    NSString *bootPath = [docs stringByAppendingPathComponent:@"qiuyu-boot.log"];
    strncpy(gQiyuCrashPath, logPath.UTF8String, sizeof(gQiyuCrashPath) - 1);
    strncpy(gQiyuBootPath, bootPath.UTF8String, sizeof(gQiyuBootPath) - 1);
    [[NSFileManager defaultManager] removeItemAtPath:bootPath error:nil];
    NSSetUncaughtExceptionHandler(&qyUncaughtExceptionHandler);
    signal(SIGABRT, qySignalHandler);
    signal(SIGSEGV, qySignalHandler);
    signal(SIGBUS, qySignalHandler);
    signal(SIGILL, qySignalHandler);
    qyBoot(@"didFinishLaunching begin");

  // 秋雨音乐：iOS 27 Scene Lifecycle 适配
  // 在 RNN bootstrap 之前准备好绑定 UIWindowScene 的 window，
  // 避免 ReactNativeNavigation.mainWindow 自建一个未绑定 scene 的 window 导致黑屏
  for (UIScene *scene in application.connectedScenes) {
    if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
      UIWindowScene *ws = (UIWindowScene *)scene;
      if (!self.window || self.window.windowScene != ws) {
        self.window = [[UIWindow alloc] initWithWindowScene:ws];
        self.window.frame = ws.coordinateSpace.bounds;
      }
      break;
    }
  }

    NSString *prev = [NSString stringWithContentsOfFile:logPath encoding:NSUTF8StringEncoding error:nil];
    if (prev.length) {
      NSString *boot = [NSString stringWithContentsOfFile:bootPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
      [self qyShowCrashAlert:[NSString stringWithFormat:@"%@\n\n上次启动轨迹:\n%@", prev, boot] logPath:logPath];
      [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
    }
  }
  BOOL ok = [super application:application didFinishLaunchingWithOptions:launchOptions];
  qyBoot(@"didFinishLaunching end");
  return ok;
}

- (NSURL *)sourceURLForBridge:(RCTBridge *)bridge
{
  qyBoot(@"sourceURLForBridge");
#if DEBUG
  return [[RCTBundleURLProvider sharedSettings] jsBundleURLForBundleRoot:@"index"];
#else
  return [[NSBundle mainBundle] URLForResource:@"main" withExtension:@"jsbundle"];
#endif
}

@end
