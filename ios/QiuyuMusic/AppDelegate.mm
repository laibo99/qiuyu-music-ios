#import "AppDelegate.h"
#import <React/RCTBundleURLProvider.h>
#import <UIKit/UIKit.h>
#import <signal.h>
#import <fcntl.h>
#import <unistd.h>

static char gQiyuCrashPath[1024] = {0};
static BOOL gQiyuHasCrashHandler = NO;

static void qySignalHandler(int sig) {
  if (gQiyuCrashPath[0]) {
    int fd = open(gQiyuCrashPath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
      char line[128];
      int n = snprintf(line, sizeof(line), "SIGNAL %d (native crash)\n", sig);
      (void)write(fd, line, (size_t)n);
      close(fd);
    }
  }
  signal(sig, SIG_DFL);
  raise(sig);
}

static void qyUncaughtExceptionHandler(NSException *exception) {
  NSString *s = [NSString stringWithFormat:@"NSException: %@\nReason: %@\nStack:\n%@",
                 exception.name, exception.reason,
                 [exception.callStackSymbols componentsJoinedByString:@"\n"]];
  [s writeToFile:[NSString stringWithUTF8String:gQiyuCrashPath]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
  if (!gQiyuHasCrashHandler) {
    gQiyuHasCrashHandler = YES;
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *logPath = [docs stringByAppendingPathComponent:@"qiuyu-crash.log"];
    strncpy(gQiyuCrashPath, logPath.UTF8String, sizeof(gQiyuCrashPath) - 1);
    NSSetUncaughtExceptionHandler(&qyUncaughtExceptionHandler);
    signal(SIGABRT, qySignalHandler);
    signal(SIGSEGV, qySignalHandler);
    signal(SIGBUS, qySignalHandler);
    signal(SIGILL, qySignalHandler);

    NSString *prev = [NSString stringWithContentsOfFile:logPath encoding:NSUTF8StringEncoding error:nil];
    if (prev.length) {
      NSString *show = prev.length > 2600 ? [prev substringToIndex:2600] : prev;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"上次崩溃原因（请截图发我）"
                                                                    message:show
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"清除日志" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
          [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
        }]];
        UIViewController *root = self.window.rootViewController;
        if (root) [root presentViewController:ac animated:YES completion:nil];
      });
    }
  }
  return [super application:application didFinishLaunchingWithOptions:launchOptions];
}

- (NSURL *)sourceURLForBridge:(RCTBridge *)bridge
{
#if DEBUG
  return [[RCTBundleURLProvider sharedSettings] jsBundleURLForBundleRoot:@"index"];
#else
  return [[NSBundle mainBundle] URLForResource:@"main" withExtension:@"jsbundle"];
#endif
}

@end
