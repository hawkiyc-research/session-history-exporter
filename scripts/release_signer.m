// Build-time helper for scripts/release_signing.py. It is never part of the app.
//
// Signs one app with a certificate that is imported into memory only, so the private
// key never enters a keychain. The signing calls are not public API; check this tool
// again after a major macOS update.
//
// Usage: release_signer <mode> <certificate SHA-256> [<app> <identifier>]
//   store  stdin: 64-character password + PKCS#12   check it, then save the password
//   sign   stdin: PKCS#12                           sign with the saved password
//   test   stdin: 64-character password + PKCS#12   sign with a throwaway certificate
#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>

typedef struct __SecCodeSigner *SecCodeSignerRef;
extern const CFStringRef kSecCodeSignerIdentity, kSecCodeSignerIdentifier;
OSStatus SecCodeSignerCreate(CFDictionaryRef, SecCSFlags, SecCodeSignerRef *);
OSStatus SecCodeSignerAddSignature(SecCodeSignerRef, SecStaticCodeRef, SecCSFlags);

static const NSUInteger kPasswordLength = 64;

static void check(OSStatus status, const char *step) {
    if (status == errSecSuccess) return;
    NSString *reason = CFBridgingRelease(SecCopyErrorMessageString(status, NULL));
    fprintf(stderr, "%s failed: %s (%d)\n", step, reason.UTF8String ?: "unknown error", (int)status);
    exit(1);
}

// The login keychain item that holds the password of the encrypted key file.
static NSMutableDictionary *passwordItem(NSString *fingerprint) {
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"local.sessionhistory.exporter.release-signing",
        (__bridge id)kSecAttrAccount: fingerprint,
    } mutableCopy];
}

static NSData *savedPassword(NSString *fingerprint) {
    NSMutableDictionary *query = passwordItem(fingerprint);
    query[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    check(SecItemCopyMatching((__bridge CFDictionaryRef)query, &result), "Reading the signing password");
    return CFBridgingRelease(result);
}

static void savePassword(NSString *fingerprint, NSData *password) {
    NSMutableDictionary *item = passwordItem(fingerprint);
    item[(__bridge id)kSecValueData] = password;
    item[(__bridge id)kSecAttrLabel] = @"Session History Exporter release signing";
    check(SecItemAdd((__bridge CFDictionaryRef)item, NULL), "Saving the signing password");
}

static id importIdentity(NSData *pkcs12, NSData *password, NSString *fingerprint) {
    NSDictionary *options = @{
        (__bridge id)kSecImportExportPassphrase:
            [[NSString alloc] initWithData:password encoding:NSASCIIStringEncoding],
        (__bridge id)kSecImportToMemoryOnly: @YES,
    };
    CFArrayRef items = NULL;
    check(SecPKCS12Import((__bridge CFDataRef)pkcs12, (__bridge CFDictionaryRef)options, &items),
          "Opening the signing key");
    NSArray *identities = CFBridgingRelease(items);
    id identity = identities.firstObject[(__bridge id)kSecImportItemIdentity];
    if (identities.count != 1 || !identity) {
        fprintf(stderr, "The key file must hold exactly one signing identity\n");
        exit(1);
    }

    SecCertificateRef certificate = NULL;
    check(SecIdentityCopyCertificate((__bridge SecIdentityRef)identity, &certificate), "Reading the certificate");
    NSData *der = CFBridgingRelease(SecCertificateCopyData(certificate));
    CFRelease(certificate);
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(der.bytes, (CC_LONG)der.length, digest);
    NSMutableString *actual = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [actual appendFormat:@"%02x", digest[i]];
    if (![actual isEqualToString:fingerprint]) {
        fprintf(stderr, "The key file holds a different certificate than the pinned one\n");
        exit(1);
    }
    return identity;
}

static void signApp(NSString *path, NSString *identifier, id identity) {
    NSDictionary *parameters = @{
        (__bridge id)kSecCodeSignerIdentity: identity,
        (__bridge id)kSecCodeSignerIdentifier: identifier,
    };
    SecCodeSignerRef signer = NULL;
    check(SecCodeSignerCreate((__bridge CFDictionaryRef)parameters, kSecCSDefaultFlags, &signer), "Preparing to sign");
    SecStaticCodeRef code = NULL;
    check(SecStaticCodeCreateWithPath((__bridge CFURLRef)[NSURL fileURLWithPath:path], kSecCSDefaultFlags, &code),
          "Opening the app");
    check(SecCodeSignerAddSignature(signer, code, kSecCSDefaultFlags), "Signing");
    CFRelease(code);
    CFRelease(signer);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *mode = argc > 1 ? @(argv[1]) : @"";
        BOOL store = [mode isEqualToString:@"store"];
        BOOL sign = [mode isEqualToString:@"sign"];
        BOOL test = [mode isEqualToString:@"test"];
        if (!(store || sign || test) || argc != (store ? 3 : 5)) {
            fprintf(stderr, "Run scripts/release_signing.py instead\n");
            return 2;
        }
        NSString *fingerprint = @(argv[2]);
        NSData *input = [[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
        NSUInteger offset = sign ? 0 : kPasswordLength;
        if (input.length <= offset) return 2;
        NSData *password = sign ? savedPassword(fingerprint)
                                : [input subdataWithRange:NSMakeRange(0, kPasswordLength)];
        NSData *pkcs12 = [input subdataWithRange:NSMakeRange(offset, input.length - offset)];

        id identity = importIdentity(pkcs12, password, fingerprint);
        if (store) {
            savePassword(fingerprint, password);
        } else {
            signApp(@(argv[3]), @(argv[4]), identity);
        }
        return 0;
    }
}
