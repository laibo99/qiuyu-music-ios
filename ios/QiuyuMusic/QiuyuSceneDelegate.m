#import "QiuyuSceneDelegate.h"
#import "AppDelegate.h"
#import <ReactNativeNavigation/ReactNativeNavigation.h>

@implementation QiuyuSceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
  UIWindowScene *windowScene = (UIWindowScene *)scene;
  if (![windowScene isKindOfClass:[UIWindowScene class]]) return;

  AppDelegate *appDelegate = (AppDelegate *)UIApplication.sharedApplication.delegate;
  UIWindow *window = appDelegate.window;
  if (!window || window.windowScene != windowScene) {
    window = [[UIWindow alloc] initWithWindowScene:windowScene];
    window.frame = windowScene.coordinateSpace.bounds;
    appDelegate.window = window;
    self.window = window;
    [window makeKeyAndVisible];
  } else {
    self.window = window;
  }
}

@end
