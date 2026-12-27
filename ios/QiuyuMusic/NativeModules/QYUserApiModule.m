#import "QYUserApiModule.h"
#import <JavaScriptCore/JavaScriptCore.h>
#import <CommonCrypto/CommonCrypto.h>
#import <Security/Security.h>
#import <UIKit/UIKit.h>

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
    (__bridge id)kSecAttrKeySizeInBits: @2048,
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

- (NSString *)jsonString:(NSString *)str {
  NSData *json = [NSJSONSerialization dataWithJSONObject:str ?: @"" options:0 error:nil];
  return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] ?: @"\"\"";
}

- (void)emitAction:(NSString *)action data:(NSString *)data {
  NSMutableDictionary *body = [NSMutableDictionary dictionary];
  body[@"action"] = action ?: @"";
  if (data) body[@"data"] = data;
  [self sendEventWithName:@"api-action" body:body];
}

RCT_EXPORT_MODULE(UserApiModule)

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
    ctx[@"console"] = @{
      @"log": ^(NSString *msg) { [weakSelf emitAction:@"log" data:[NSString stringWithFormat:@"{\"type\":\"log\",\"log\":%@}", [weakSelf jsonString:msg ?: @""]]]; },
      @"info": ^(NSString *msg) { [weakSelf emitAction:@"log" data:[NSString stringWithFormat:@"{\"type\":\"info\",\"log\":%@}", [weakSelf jsonString:msg ?: @""]]]; },
      @"warn": ^(NSString *msg) { [weakSelf emitAction:@"log" data:[NSString stringWithFormat:@"{\"type\":\"warn\",\"log\":%@}", [weakSelf jsonString:msg ?: @""]]]; },
      @"error": ^(NSString *msg) { [weakSelf emitAction:@"log" data:[NSString stringWithFormat:@"{\"type\":\"error\",\"log\":%@}", [weakSelf jsonString:msg ?: @""]]]; },
    };
    ctx[@"__lx_native_call__"] = ^(NSString *key, NSString *action, NSString *data) {
      if (![weakSelf.secretKey isEqualToString:key]) return;
      [weakSelf emitAction:action data:data];
    };
    ctx[@"__lx_native_call__utils_str2b64"] = ^NSString *(NSString *str) {
      return qyBase64Encode([str dataUsingEncoding:NSUTF8StringEncoding]);
    };
    ctx[@"__lx_native_call__utils_b642buf"] = ^NSString *(NSString *b64) {
      NSData *data = qyBase64Decode(b64);
      NSMutableArray *arr = [NSMutableArray arrayWithCapacity:data.length];
      const uint8_t *bytes = data.bytes;
      for (NSUInteger i = 0; i < data.length; i++) [arr addObject:@(bytes[i])];
      NSData *json = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
      return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] ?: @"[]";
    };
    ctx[@"__lx_native_call__utils_str2md5"] = ^NSString *(NSString *encoded) {
      NSString *decoded = [encoded stringByRemovingPercentEncoding] ?: encoded;
      return qyMD5Hex([decoded dataUsingEncoding:NSUTF8StringEncoding]);
    };
    ctx[@"__lx_native_call__utils_aes_encrypt"] = ^NSString *(NSString *data, NSString *key, NSString *iv, NSString *mode) {
      BOOL ecb = qyIsAESECB(mode);
      NSData *keyData = qyBase64Decode(key);
      NSData *ivData = qyBase64Decode(iv);
      NSMutableData *finalIv = [NSMutableData dataWithLength:16];
      if (ivData.length) memcpy(finalIv.mutableBytes, ivData.bytes, MIN(ivData.length, 16));
      return qyAESEncrypt(qyBase64Decode(data), keyData, ecb ? nil : finalIv, mode);
    };
    ctx[@"__lx_native_call__utils_rsa_encrypt"] = ^NSString *(NSString *data, NSString *key, NSString *padding) {
      return qyRSAEncrypt(qyBase64Decode(data), key, [padding containsString:@"NoPadding"]);
    };
    ctx[@"__lx_native_call__set_timeout"] = ^(NSNumber *tid, NSNumber *delay) {
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0, delay.integerValue) * NSEC_PER_MSEC)),
                     dispatch_get_main_queue(), ^{
        [weakSelf callJS:@"__set_timeout__" data:tid.stringValue];
      });
    };
    ctx.exceptionHandler = ^(JSContext *context, JSValue *exception) {
      NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"type": @"error", @"log": exception.toString}
                                                      options:0 error:nil];
      NSString *str = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] ?: @"{}";
      [weakSelf emitAction:@"log" data:str];
    };

    NSString *preloadPath = [[NSBundle mainBundle] pathForResource:@"user-api-preload" ofType:@"js"];
    NSString *preload = preloadPath ? [NSString stringWithContentsOfFile:preloadPath encoding:NSUTF8StringEncoding error:nil] : nil;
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
    JSValue *scriptResult = [ctx evaluateScript:info[@"script"] ?: @""];
    if (scriptResult.exception) {
      [weakSelf emitAction:@"init" data:@"{\"info\":null,\"status\":false,\"errorMessage\":\"Script execution failed\"}"];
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
