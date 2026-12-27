#import "QYLyricModule.h"

@implementation QYLyricModule {
  BOOL _isSendLyricTextEvent;
  NSString *_currentLyric;
}
RCT_EXPORT_MODULE(LyricModule)

+ (BOOL)requiresMainQueueSetup { return NO; }
- (NSArray<NSString *> *)supportedEvents { return @[@"lyric-line-play", @"set-position"]; }

RCT_EXPORT_METHOD(setSendLyricTextEvent:(BOOL)isSend) {
  _isSendLyricTextEvent = isSend;
}

RCT_EXPORT_METHOD(showDesktopLyric:(NSDictionary *)options) {
  // iOS 不允许跨应用悬浮窗，桌面歌词由应用内歌词页与系统远程歌词承担
}

RCT_EXPORT_METHOD(hideDesktopLyric) {}

RCT_EXPORT_METHOD(setLyric:(NSString *)lyric translation:(NSString *)translation romalrc:(NSString *)romalrc) {
  _currentLyric = lyric ?: @"";
}

RCT_EXPORT_METHOD(play:(double)time) {
  if (_isSendLyricTextEvent && _currentLyric.length) {
    [self sendEventWithName:@"lyric-line-play" body:@{ @"text": _currentLyric, @"extendedLyrics": @[] }];
  }
}

RCT_EXPORT_METHOD(pause) {}
RCT_EXPORT_METHOD(setPlaybackRate:(double)rate) {}
RCT_EXPORT_METHOD(toggleTranslation:(BOOL)isShow) {}
RCT_EXPORT_METHOD(toggleRoma:(BOOL)isShow) {}
RCT_EXPORT_METHOD(toggleLock:(BOOL)isLock) {}
RCT_EXPORT_METHOD(setColor:(NSString *)unplay played:(NSString *)played shadow:(NSString *)shadow) {}
RCT_EXPORT_METHOD(setAlpha:(double)alpha) {}
RCT_EXPORT_METHOD(setTextSize:(double)size) {}
RCT_EXPORT_METHOD(setShowToggleAnima:(BOOL)isShow) {}
RCT_EXPORT_METHOD(setSingleLine:(BOOL)isSingle) {}
RCT_EXPORT_METHOD(setPosition:(double)x y:(double)y) {}
RCT_EXPORT_METHOD(setMaxLineNum:(double)num) {}
RCT_EXPORT_METHOD(setWidth:(double)width) {}
RCT_EXPORT_METHOD(setLyricTextPosition:(NSString *)x y:(NSString *)y) {}
RCT_EXPORT_METHOD(checkOverlayPermission) {}
RCT_EXPORT_METHOD(openOverlayPermissionActivity) {}

@end
