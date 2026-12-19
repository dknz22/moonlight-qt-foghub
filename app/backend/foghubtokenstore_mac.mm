#include "foghubtokenstore.h"

#include <QDebug>
#include <QSettings>
#import <Foundation/Foundation.h>
#import <Security/Security.h>

namespace {
// A locked keychain or a denied prompt must not restore a previous login
// after the user signs out or switches accounts.
const QString restoreKey = QStringLiteral("foghub/restoreKeychainSession");
#ifdef FOGHUB_KEYCHAIN_TEST
NSString* const service = @"FogHub Cloud Play Keychain Test";
#else
NSString* const service = @"FogHub Cloud Play";
#endif

NSMutableDictionary* sessionQuery()
{
    return [NSMutableDictionary dictionaryWithDictionary:@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: service,
        (__bridge id)kSecAttrAccount: @"gamer-session"
    }];
}
}

QByteArray FogHubTokenStore::load()
{
    if (!QSettings().value(restoreKey, false).toBool()) return {};

    @autoreleasepool {
        NSMutableDictionary* query = sessionQuery();
        query[(__bridge id)kSecReturnData] = @YES;
        query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
        CFTypeRef result = nullptr;
        OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
        if (status != errSecSuccess) {
            if (status != errSecItemNotFound)
                qWarning() << "FogHub Keychain read failed:" << status;
            return {};
        }
        QByteArray token = QByteArray::fromCFData(static_cast<CFDataRef>(result));
        CFRelease(result);
        return token;
    }
}

void FogHubTokenStore::save(const QByteArray& token)
{
    if (token.isEmpty()) {
        clear();
        return;
    }
    @autoreleasepool {
        NSMutableDictionary* query = sessionQuery();
        NSDictionary* values = @{(__bridge id)kSecValueData: token.toNSData()};
        OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query,
                                        (__bridge CFDictionaryRef)values);
        if (status == errSecItemNotFound) {
            [query addEntriesFromDictionary:values];
            status = SecItemAdd((__bridge CFDictionaryRef)query, nullptr);
        }
        QSettings().setValue(restoreKey, status == errSecSuccess);
        if (status != errSecSuccess)
            qWarning() << "FogHub Keychain save failed:" << status;
    }
}

void FogHubTokenStore::clear()
{
    QSettings().setValue(restoreKey, false);
    @autoreleasepool {
        OSStatus status = SecItemDelete((__bridge CFDictionaryRef)sessionQuery());
        if (status != errSecSuccess && status != errSecItemNotFound)
            qWarning() << "FogHub Keychain delete failed:" << status;
    }
}
