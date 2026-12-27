#import "QYCryptoModule.h"
#import <CommonCrypto/CommonCrypto.h>
#import <Security/Security.h>

static NSData *qyCryptBase64(NSString *s) {
  if (![s isKindOfClass:[NSString class]]) return [NSData data];
  return [[NSData alloc] initWithBase64EncodedString:s options:NSDataBase64DecodingIgnoreUnknownCharacters] ?: [NSData data];
}

static NSString *qyCryptHex(NSData *data) {
  NSMutableString *s = [NSMutableString stringWithCapacity:data.length * 2];
  const uint8_t *b = data.bytes;
  for (NSUInteger i = 0; i < data.length; i++) [s appendFormat:@"%02x", b[i]];
  return s;
}

static BOOL qyCryptIsECB(NSString *mode) {
  return [mode containsString:@"ECB"] || [mode isEqualToString:@"AES"];
}

static NSString *qyCryptAES(NSData *data, NSData *key, NSData *iv, NSString *mode, BOOL encrypt) {
  BOOL ecb = qyCryptIsECB(mode);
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
  CCCryptorStatus st = CCCrypt(encrypt ? kCCEncrypt : kCCDecrypt, kCCAlgorithmAES, options,
                               key.bytes, kCCKeySizeAES128, ecb ? NULL : iv.bytes,
                               input.bytes, input.length, out.mutableBytes, outLen, &outLen);
  if (st != kCCSuccess) return @"";
  out.length = outLen;
  if (encrypt) return [out base64EncodedStringWithOptions:0];
  return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: @"";
}

static NSData *qyCryptRSA(NSData *data, NSString *keyBase64, BOOL encrypt, BOOL noPadding) {
  NSData *keyData = qyCryptBase64(keyBase64);
  BOOL isPublic = encrypt;
  CFDictionaryRef attrs = (__bridge CFDictionaryRef)@{
    (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
    (__bridge id)kSecAttrKeyClass: (__bridge id)(isPublic ? kSecAttrKeyClassPublic : kSecAttrKeyClassPrivate),
    (__bridge id)kSecAttrKeySizeInBits: @2048,
  };
  CFErrorRef err = NULL;
  SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)keyData, attrs, &err);
  if (!key) return [NSData data];
  size_t blockSize = SecKeyGetBlockSize(key);
  NSMutableData *out = [NSMutableData data];
  if (encrypt) {
    for (NSUInteger off = 0; off < data.length; off += blockSize) {
      NSUInteger maxChunk = noPadding ? blockSize : (blockSize - 42);
      if (data.length - off > maxChunk) { CFRelease(key); return [NSData data]; }
      NSUInteger len = MIN(maxChunk, data.length - off);
      NSData *chunk = [data subdataWithRange:NSMakeRange(off, len)];
      uint8_t *buf = malloc(blockSize); size_t n = blockSize;
      if (SecKeyEncrypt(key, noPadding ? kSecPaddingNone : kSecPaddingOAEP, chunk.bytes, chunk.length, buf, &n) == errSecSuccess)
        [out appendBytes:buf length:n];
      free(buf);
    }
  } else {
    for (NSUInteger off = 0; off < data.length; off += blockSize) {
      NSData *chunk = [data subdataWithRange:NSMakeRange(off, MIN(blockSize, data.length - off))];
      uint8_t *buf = malloc(blockSize); size_t n = blockSize;
      if (SecKeyDecrypt(key, noPadding ? kSecPaddingNone : kSecPaddingOAEP, chunk.bytes, chunk.length, buf, &n) == errSecSuccess)
        [out appendBytes:buf length:n];
      free(buf);
    }
  }
  CFRelease(key);
  return out;
}

@implementation QYCryptoModule
RCT_EXPORT_MODULE(CryptoModule)

+ (BOOL)requiresMainQueueSetup { return NO; }

RCT_EXPORT_BLOCKING_SYNCHRONOUS_METHOD(aesEncryptSync:(NSString *)data key:(NSString *)key iv:(NSString *)iv mode:(NSString *)mode) {
  NSData *ivData = iv.length ? qyCryptBase64(iv) : nil;
  return qyCryptAES(qyCryptBase64(data), qyCryptBase64(key), ivData, mode, YES);
}

RCT_EXPORT_BLOCKING_SYNCHRONOUS_METHOD(aesDecryptSync:(NSString *)data key:(NSString *)key iv:(NSString *)iv mode:(NSString *)mode) {
  NSData *ivData = iv.length ? qyCryptBase64(iv) : nil;
  return qyCryptAES(qyCryptBase64(data), qyCryptBase64(key), ivData, mode, NO);
}

RCT_EXPORT_METHOD(aesEncrypt:(NSString *)data key:(NSString *)key iv:(NSString *)iv mode:(NSString *)mode resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSData *ivData = iv.length ? qyCryptBase64(iv) : nil;
  resolve(qyCryptAES(qyCryptBase64(data), qyCryptBase64(key), ivData, mode, YES));
}

RCT_EXPORT_METHOD(aesDecrypt:(NSString *)data key:(NSString *)key iv:(NSString *)iv mode:(NSString *)mode resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSData *ivData = iv.length ? qyCryptBase64(iv) : nil;
  resolve(qyCryptAES(qyCryptBase64(data), qyCryptBase64(key), ivData, mode, NO));
}

RCT_EXPORT_BLOCKING_SYNCHRONOUS_METHOD(rsaEncryptSync:(NSString *)data key:(NSString *)key padding:(NSString *)padding) {
  return [qyCryptRSA(qyCryptBase64(data), key, YES, [padding containsString:@"NoPadding"]) base64EncodedStringWithOptions:0];
}

RCT_EXPORT_BLOCKING_SYNCHRONOUS_METHOD(rsaDecryptSync:(NSString *)data key:(NSString *)key padding:(NSString *)padding) {
  NSData *out = qyCryptRSA(qyCryptBase64(data), key, NO, [padding containsString:@"NoPadding"]);
  return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: @"";
}

RCT_EXPORT_METHOD(rsaEncrypt:(NSString *)data key:(NSString *)key padding:(NSString *)padding resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  resolve([qyCryptRSA(qyCryptBase64(data), key, YES, [padding containsString:@"NoPadding"]) base64EncodedStringWithOptions:0]);
}

RCT_EXPORT_METHOD(rsaDecrypt:(NSString *)data key:(NSString *)key padding:(NSString *)padding resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSData *out = qyCryptRSA(qyCryptBase64(data), key, NO, [padding containsString:@"NoPadding"]);
  resolve([[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: @"");
}

RCT_EXPORT_METHOD(sha1:(NSString *)text resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
  unsigned char digest[CC_SHA1_DIGEST_LENGTH];
  CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
  resolve(qyCryptHex([NSData dataWithBytes:digest length:CC_SHA1_DIGEST_LENGTH]));
}

RCT_EXPORT_METHOD(generateRsaKey:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject) {
  NSDictionary *attrs = @{
    (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
    (__bridge id)kSecAttrKeySizeInBits: @2048,
  };
  CFErrorRef err = NULL;
  SecKeyRef priv = SecKeyCreateRandomKey((__bridge CFDictionaryRef)attrs, &err);
  if (!priv) { reject(@"RSA", @"generate key failed", nil); return; }
  SecKeyRef pub = SecKeyCopyPublicKey(priv);
  NSData *pubData = (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(pub, &err);
  NSData *privData = (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(priv, &err);
  resolve(@{ @"publicKey": [pubData base64EncodedStringWithOptions:0],
             @"privateKey": [privData base64EncodedStringWithOptions:0] });
  CFRelease(pub); CFRelease(priv);
}

@end
