#import "QiuyuSceneDelegate.h"
#import "AppDelegate.h"
#import <ReactNativeNavigation/ReactNativeNavigation.h>

@implementation QiuyuSceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
  if (![scene isKindOfClass:[UIWindowScene class]]) return;
  UIWindowScene *windowScene = (UIWindowScene *)scene;

  AppDelegate *appDelegate = (AppDelegate *)UIApplication.sharedApplication.delegate;
  UIWindow *window = appDelegate.window;

  // 关键：复用 RNN 已持有的同一个 window 对象，只给它补绑 windowScene，
  // 绝不能新建 window 替换 delegate.window，否则 RNN 的 setRoot 会渲染到旧 window 导致黑屏。
  if (!window) {
    window = [[UIWindow alloc] initWithWindowScene:windowScene];
    appDelegate.window = window;
  } else if (window.windowScene != windowScene) {
    window.windowScene = windowScene;
  }
  window.frame = windowScene.coordinateSpace.bounds;
  self.window = window;
  [window makeKeyAndVisible];
}

@end
