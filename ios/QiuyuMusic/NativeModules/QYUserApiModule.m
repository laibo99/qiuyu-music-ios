#import "QYUserApiModule.h"
#import <JavaScriptCore/JavaScriptCore.h>
#import <CommonCrypto/CommonCrypto.h>
#import <Security/Security.h>
#import <UIKit/UIKit.h>

static NSString *qySafeStr(id value);

@interface QYUserApiModule ()
@property (nonatomic, strong) JSContext *context;
@property (nonatomic, copy) NSString *secretKey;
@property (nonatomic, strong) dispatch_queue_t jsQueue;
@end

static NSData *qyBase64Decode(NSString *s) {
  if (![s isKindOfClass:[NSString class]]) return [NSData data];
  NSString *clean = [[s stringByReplacingOccurrencesOfString:@"\n" withString:@""]
                     stringByReplacingOccurrencesOfString:@"\r" withString:@""];
  return [[NSData alloc] initWithBase64EncodedString:clean options:NSDataBase64DecodingIgnoreUnknownCharacters] ?: [NSData data];
}

static NSString *qyBase64Encode(NSData *data) {
  return [data base64EncodedStringWithOptions:0] ?: @"";
}

static NSString *qyMD5Hex(NSData *data) {
  unsigned char digest[CC_MD5_DIGEST_LENGTH];
  CC_MD5(data.bytes, (CC_LONG)data.length, digest);
  NSMutableString *out = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
  for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", digest[i]];
  return out;
}

static BOOL qyIsAESECB(NSString *mode) {
  // JS 侧 AES_MODE.ECB_128_NoPadding 实际传 'AES'，Android Cipher.getInstance("AES") 为 AES/ECB/PKCS5Padding
  return [mode containsString:@"ECB"] || [mode isEqualToString:@"AES"];
}

static NSString *qyAESEncrypt(NSData *data, NSData *key, NSData *iv, NSString *mode) {
  BOOL ecb = qyIsAESECB(mode);
  BOOL noPadding = [mode containsString:@"NoPadding"] && ![mode isEqualToString:@"AES"];
  CCOptions options = (ecb ? kCCOptionECBMode : 0) | (noPadding ? 0 : kCCOptionPKCS7Padding);
  NSData *input = data;
  if (noPadding && (data.length % kCCBlockSizeAES128) != 0) {
    NSUInteger pad = kCCBlockSizeAES128 - (data.length % kCCBlockSizeAES128);
    NSMutableData *padded = [data mutableCopy];
    [padded appendData:[NSMutableData dataWithLength:pad]];
    input = padded;
  }
  size_t outLen = input.length + kCCBlockSizeAES128;
  NSMutableData *out = [NSMutableData dataWithLength:outLen];
  CCCryptorStatus status = CCCrypt(kCCEncrypt, kCCAlgorithmAES, options,
                                   key.bytes, kCCKeySizeAES128, ecb ? NULL : iv.bytes,
                                   input.bytes, input.length, out.mutableBytes, outLen, &outLen);
  if (status != kCCSuccess) return @"";
  out.length = outLen;
  return qyBase64Encode(out);
}

static NSString *qyRSAEncrypt(NSData *data, NSString *publicKeyBase64, BOOL noPadding) {
  NSData *keyData = qyBase64Decode(publicKeyBase64);
  CFDictionaryRef attrs = (__bridge CFDictionaryRef)@{
    (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
    (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic,
  };
  CFErrorRef err = NULL;
  SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)keyData, attrs, &err);
  if (!key) return @"";
  size_t blockSize = SecKeyGetBlockSize(key);
  NSMutableData *result = [NSMutableData data];
  for (NSUInteger offset = 0; offset < data.length; offset += blockSize) {
    NSUInteger maxChunk = noPadding ? blockSize : (blockSize - 42);
    if (data.length - offset > maxChunk) { CFRelease(key); return @""; }
    NSUInteger len = MIN(maxChunk, data.length - offset);
    NSData *chunk = [data subdataWithRange:NSMakeRange(offset, len)];
    uint8_t *outBuf = malloc(blockSize);
    size_t outLen = blockSize;
    OSStatus st = SecKeyEncrypt(key, noPadding ? kSecPaddingNone : kSecPaddingOAEP,
                                chunk.bytes, chunk.length, outBuf, &outLen);
    if (st == errSecSuccess) [result appendBytes:outBuf length:outLen];
    free(outBuf);
  }
  CFRelease(key);
  return qyBase64Encode(result);
}

@implementation QYUserApiModule

+ (BOOL)requiresMainQueueSetup { return NO; }

- (instancetype)init {
  if ((self = [super init])) {
    _jsQueue = dispatch_queue_create("cn.qiuyu.music.userapi", DISPATCH_QUEUE_SERIAL);
    _secretKey = [[NSUUID UUID] UUIDString];
  }
  return self;
}

- (NSArray<NSString *> *)supportedEvents {
  return @[@"api-action"];
}

static NSString *qyJSONString(NSString *str) {
  NSMutableString *out = [NSMutableString stringWithCapacity:(str.length + 2) * 2];
  [out appendFormat:@"%c", 34];
  for (NSUInteger i = 0; i < str.length; i++) {
    unichar c = [str characterAtIndex:i];
    if (c == 34) [out appendFormat:@"%c%c", 92, 34];
    else if (c == 92) [out appendFormat:@"%c%c", 92, 92];
    else if (c == 10) [out appendFormat:@"%c%c", 92, 110];
    else if (c == 13) [out appendFormat:@"%c%c", 92, 114];
    else if (c == 9) [out appendFormat:@"%c%c", 92, 116];
    else if (c == 8) [out appendFormat:@"%c%c", 92, 98];
    else if (c == 12) [out appendFormat:@"%c%c", 92, 102];
    else if (c < 32) [out appendFormat:@"%c%04x", 92, c];
    else [out appendFormat:@"%C", c];
  }
  [out appendFormat:@"%c", 34];
  return out;
}

- (NSString *)jsonString:(NSString *)str {
  return qyJSONString(qySafeStr(str));
}

- (void)qyLog:(NSString *)line {
  static NSString *logPath = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    logPath = [docs stringByAppendingPathComponent:@"qiuyu-userapi.log"];
  });
  NSString *full = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date].description, line];
  NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
  if (fh) { [fh seekToEndOfFile]; [fh writeData:[full dataUsingEncoding:NSUTF8StringEncoding]]; [fh closeFile]; }
  else { [full writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
}

- (void)emitAction:(NSString *)action data:(NSString *)data {
  if (!self.bridge) return;
  NSString *act = action ?: @"";
  NSString *dat = data ?: @"";
  // 与 Android JsHandler 一致：统一切主线程发送 RN 事件，避免 JSCore 队列与 RN JS 线程错乱
  dispatch_async(dispatch_get_main_queue(), ^{
    if (!self.bridge) return;
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"action"] = act;
    if (data) body[@"data"] = dat;
    // 诊断日志：记录音源事件，便于定位取链卡住的真实原因
    static NSString *logPath = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
      logPath = [docs stringByAppendingPathComponent:@"qiuyu-userapi.log"];
    });
    NSString *line = [NSString stringWithFormat:@"[%@] %@ %@\n",
                      [NSDate date].description, act, [dat substringToIndex:MIN(dat.length, 600)]];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
    if (fh) {
      [fh seekToEndOfFile];
      [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
      [fh closeFile];
    } else {
      [line writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    [self sendEventWithName:@"api-action" body:body];
  });
}

static NSString *qySafeStr(id value) {
  if (value == nil || value == [NSNull null]) return @"";
  if ([value isKindOfClass:[NSString class]]) return value;
  if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
  return [value description];
}

RCT_EXPORT_MODULE(UserApiModule)

- (void)emitConsole:(NSString *)type args:(NSArray *)args {
  NSMutableArray *parts = [NSMutableArray arrayWithCapacity:args.count];
  for (id arg in args ?: @[]) [parts addObject:qySafeStr(arg)];
  NSString *msg = [parts componentsJoinedByString:@" "];
  [self emitAction:@"log" data:[NSString stringWithFormat:@"{\"type\":\"%@\",\"log\":%@}", type, [self jsonString:msg]]];
}

RCT_EXPORT_METHOD(loadScript:(NSDictionary *)info) {
  dispatch_async(self.jsQueue, ^{
    JSContext *ctx = [[JSContext alloc] init];
    self.context = ctx;
    // 沙箱：移除浏览器/Node 能力
    ctx[@"require"] = nil;
    ctx[@"process"] = nil;
    ctx[@"Buffer"] = nil;
    ctx[@"fetch"] = nil;
    ctx[@"XMLHttpRequest"] = nil;
    ctx[@"WebSocket"] = nil;
    ctx[@"window"] = nil;
    ctx[@"document"] = nil;
    ctx[@"localStorage"] = nil;
    ctx[@"global"] = nil;

    __weak typeof(self) weakSelf = self;
    ctx[@"__lx_console__"] = ^(NSString *type, NSString *msg) {
      [weakSelf emitAction:@"log" data:[NSString stringWithFormat:@"{\"type\":\"%@\",\"log\":%@}", qySafeStr(type), [weakSelf jsonString:qySafeStr(msg)]]];
    };
    [ctx evaluateScript:@"var console = { log: function(){ globalThis.__lx_console__('log', Array.prototype.join.call(arguments,' ')); }, info: function(){ globalThis.__lx_console__('info', Array.prototype.join.call(arguments,' ')); }, warn: function(){ globalThis.__lx_console__('warn', Array.prototype.join.call(arguments,' ')); }, error: function(){ globalThis.__lx_console__('error', Array.prototype.join.call(arguments,' ')); } };"];
    ctx[@"__lx_native_call__"] = ^(id key, id action, id data) {
      if (![weakSelf.secretKey isEqualToString:qySafeStr(key)]) return;
      [weakSelf emitAction:qySafeStr(action) data:data ? qySafeStr(data) : nil];
    };
    ctx[@"__lx_native_call__utils_str2b64"] = ^NSString *(id str) {
      return qyBase64Encode([qySafeStr(str) dataUsingEncoding:NSUTF8StringEncoding]);
    };
    ctx[@"__lx_native_call__utils_b642buf"] = ^NSString *(id b64) {
      NSData *data = qyBase64Decode(qySafeStr(b64));
      NSMutableArray *arr = [NSMutableArray arrayWithCapacity:data.length];
      const uint8_t *bytes = data.bytes;
      for (NSUInteger i = 0; i < data.length; i++) [arr addObject:@(bytes[i])];
      NSData *json = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
      return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] ?: @"[]";
    };
    ctx[@"__lx_native_call__utils_str2md5"] = ^NSString *(id encoded) {
      NSString *raw = qySafeStr(encoded);
      // 与 Android URLDecoder.decode 完全一致：裸 + 视为空格，%2B 解码回 +
      NSString *plusReplaced = [raw stringByReplacingOccurrencesOfString:@"+" withString:@" "];
      NSString *decoded = [plusReplaced stringByRemovingPercentEncoding] ?: plusReplaced;
      return qyMD5Hex([decoded dataUsingEncoding:NSUTF8StringEncoding]);
    };
    ctx[@"__lx_native_call__utils_aes_encrypt"] = ^NSString *(id data, id key, id iv, id mode) {
      NSString *m = qySafeStr(mode);
      BOOL ecb = qyIsAESECB(m);
      NSData *keyData = qyBase64Decode(qySafeStr(key));
      NSData *ivData = qyBase64Decode(qySafeStr(iv));
      NSMutableData *finalIv = [NSMutableData dataWithLength:16];
      if (ivData.length) memcpy(finalIv.mutableBytes, ivData.bytes, MIN(ivData.length, 16));
      return qyAESEncrypt(qyBase64Decode(qySafeStr(data)), keyData, ecb ? nil : finalIv, m);
    };
    ctx[@"__lx_native_call__utils_rsa_encrypt"] = ^NSString *(id data, id key, id padding) {
      return qyRSAEncrypt(qyBase64Decode(qySafeStr(data)), qySafeStr(key), [qySafeStr(padding) containsString:@"NoPadding"]);
    };
    // 秋雨音乐：音源 HTTP 请求原生自闭环（参照歌一刀 KMusic 的 JSCore+URLSession 方案）
    // 直接由 NSURLSession 发请求并在 jsQueue 回调 JSCore，绕开 RN EventEmitter 往返，
    // 解决真机上「换任意音源均无法取链」的问题。
    ctx[@"__lx_native_call__http_request"] = ^(id urlObj, id optionsObj, id keyObj) {
      NSString *urlStr = qySafeStr(urlObj);
      NSString *optsStr = qySafeStr(optionsObj);
      NSString *reqKey = qySafeStr(keyObj);
      NSData *optsData = [optsStr dataUsingEncoding:NSUTF8StringEncoding];
      NSDictionary *opts = [NSJSONSerialization JSONObjectWithData:optsData options:0 error:nil] ?: @{};
      NSURL *url = [NSURL URLWithString:urlStr];
      if (!url) {
        [weakSelf callJS:@"__http_response__" data:[NSString stringWithFormat:@"{\"requestKey\":%@,\"error\":\"invalid url\"}", qyJSONString(reqKey)]];
        return;
      }
      NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
      req.HTTPMethod = [qySafeStr(opts[@"method"]) uppercaseString] ?: @"GET";
      req.timeoutInterval = MIN(60, MAX(1, [qySafeStr(opts[@"timeout"]) doubleValue] / 1000.0 ?: 15));
      NSDictionary *headers = [opts[@"headers"] isKindOfClass:[NSDictionary class]] ? opts[@"headers"] : @{};
      for (NSString *k in headers) {
        NSString *v = qySafeStr(headers[k]);
        if (v.length) [req setValue:v forHTTPHeaderField:k];
      }
      id body = opts[@"body"];
      if (!body && opts[@"form"]) {
        NSMutableArray *pairs = [NSMutableArray array];
        NSDictionary *form = opts[@"form"];
        for (NSString *k in form) {
          NSString *ek = [k stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: k;
          NSString *ev = [qySafeStr(form[k]) stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: @"";
          [pairs addObject:[NSString stringWithFormat:@"%@=%@", ek, ev]];
        }
        body = [pairs componentsJoinedByString:@"&"];
        if (![req valueForHTTPHeaderField:@"Content-Type"]) [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
      }
      if (body) {
        if ([body isKindOfClass:[NSData class]]) {
          req.HTTPBody = body;
        } else if ([body isKindOfClass:[NSString class]]) {
          req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
        } else {
          req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        }
      }
      [weakSelf qyLog:[NSString stringWithFormat:@"HTTP REQ %@ %@ body=%lu", req.HTTPMethod, urlStr, (unsigned long)req.HTTPBody.length]];
      NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *hr = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        [weakSelf qyLog:[NSString stringWithFormat:@"HTTP RESP %@ status=%ld len=%lu err=%@", urlStr, (long)(hr ? hr.statusCode : 0), (unsigned long)data.length, error.localizedDescription ?: @""]];
        NSString *payload;
        if (error) {
          payload = [NSString stringWithFormat:@"{\"requestKey\":%@,\"error\":%@}", qyJSONString(reqKey), qyJSONString(error.localizedDescription ?: @"request failed")];
        } else {
          NSHTTPURLResponse *httpResp = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
          NSString *text = [[NSString alloc] initWithData:data ?: [NSData data] encoding:NSUTF8StringEncoding] ?: @"";
          id parsedBody = text;
          NSData *td = [text dataUsingEncoding:NSUTF8StringEncoding];
          id json = [NSJSONSerialization JSONObjectWithData:td options:0 error:nil];
          if (json) parsedBody = json;
          NSMutableDictionary *h = [NSMutableDictionary dictionary];
          for (NSString *hk in httpResp.allHeaderFields) {
            h[hk] = qySafeStr(httpResp.allHeaderFields[hk]);
          }
          NSDictionary *resp = @{
            @"statusCode": @(httpResp ? httpResp.statusCode : 200),
            @"statusMessage": @"",
            @"headers": h,
            @"body": parsedBody ?: @"",
          };
          NSData *jd = [NSJSONSerialization dataWithJSONObject:resp options:0 error:nil];
          NSString *rj = [[NSString alloc] initWithData:jd encoding:NSUTF8StringEncoding] ?: @"{}";
          payload = [NSString stringWithFormat:@"{\"requestKey\":%@,\"error\":null,\"response\":%@}", qyJSONString(reqKey), rj];
        }
        [weakSelf callJS:@"__http_response__" data:payload];
      }];
      [task resume];
    };
    ctx[@"__lx_native_call__set_timeout"] = ^(id tid, id delay) {
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0, qySafeStr(delay).integerValue) * NSEC_PER_MSEC)),
                     dispatch_get_main_queue(), ^{
        [weakSelf callJS:@"__set_timeout__" data:qySafeStr(tid)];
      });
    };
    ctx.exceptionHandler = ^(JSContext *context, JSValue *exception) {
      NSString *str = [NSString stringWithFormat:@"{\"type\":\"error\",\"log\":%@}", qyJSONString(exception.toString ?: @"unknown")];
      [weakSelf emitAction:@"log" data:str];
    };

    [ctx evaluateScript:@"if(!globalThis.performance) globalThis.performance={now:function(){return Date.now();}}; if(typeof globalThis.atob=='undefined'){globalThis.atob=function(s){var c='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=',o='';s=String(s).replace(/=+$/,'');for(var bc=0,bs=0,b,i=0;b=s.charAt(i++);~b&&(bs=bc%4?bs*64+b:b,bc++%4)?o+=String.fromCharCode(255&bs>>(-2*bc&6)):0){b=c.indexOf(b);}return o;};} "];
    NSString *preloadPath = [[NSBundle mainBundle] pathForResource:@"user-api-preload" ofType:@"js"];
    NSString *preload = preloadPath ? [NSString stringWithContentsOfFile:preloadPath encoding:NSUTF8StringEncoding error:nil] : nil;
    @try {
      if (!preload) { [self emitAction:@"init" data:@"{\"status\":false,\"errorMessage\":\"Missing preload script\"}"]; return; }
      [ctx evaluateScript:preload];
      JSValue *setup = ctx[@"lx_setup"];
      if (!setup) { [self emitAction:@"init" data:@"{\"status\":false,\"errorMessage\":\"Missing lx_setup\"}"]; return; }
      [setup callWithArguments:@[
        self.secretKey,
        info[@"id"] ?: @"",
        info[@"name"] ?: @"",
        info[@"description"] ?: @"",
        info[@"version"] ?: @"",
        info[@"author"] ?: @"",
        info[@"homepage"] ?: @"",
        info[@"script"] ?: @"",
      ]];
      [ctx evaluateScript:info[@"script"] ?: @""];
      if (ctx.exception) {
        [weakSelf emitAction:@"init" data:@"{\"info\":null,\"status\":false,\"errorMessage\":\"Script execution failed\"}"];
      }
    } @catch (NSException *e) {
      [weakSelf emitAction:@"init" data:[NSString stringWithFormat:@"{\"info\":null,\"status\":false,\"errorMessage\":\"JSCore exception: %@\"}", qySafeStr(e.reason)]];
    }
  });
}

- (void)callJS:(NSString *)action data:(nullable NSString *)data {
  dispatch_async(self.jsQueue, ^{
    JSValue *fn = self.context[@"__lx_native__"];
    if (!fn) return;
    NSArray *args = data ? @[self.secretKey, action, data] : @[self.secretKey, action];
    [fn callWithArguments:args];
  });
}

RCT_EXPORT_METHOD(sendAction:(NSString *)action info:(NSString *)info) {
  [self callJS:action data:info];
}

RCT_EXPORT_METHOD(destroy) {
  dispatch_async(self.jsQueue, ^{
    self.context = nil;
  });
}

@end
