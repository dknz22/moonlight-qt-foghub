#include "foghubtokenstore.h"

#ifdef Q_OS_WIN
#include <QSettings>
#include <windows.h>
#include <dpapi.h>
#include <limits>

namespace {
const QString tokenKey = QStringLiteral("foghub/protectedToken");

enum class Operation { Protect, Unprotect };

QByteArray transformToken(const QByteArray& value, Operation operation)
{
    if (value.isEmpty() || static_cast<quint64>(value.size()) > MAXDWORD) {
        return {};
    }

    // Both DPAPI calls treat the input bytes as read-only.
    DATA_BLOB input{static_cast<DWORD>(value.size()),
                    reinterpret_cast<BYTE*>(const_cast<char*>(value.constData()))};
    DATA_BLOB output{};
    const BOOL success = operation == Operation::Protect
        ? CryptProtectData(&input, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)
        : CryptUnprotectData(&input, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output);
    if (!success) {
        return {};
    }

    QByteArray result;
    using Length = decltype(result.size());
    if (output.cbData <= static_cast<quint64>((std::numeric_limits<Length>::max)())) {
        result = QByteArray(reinterpret_cast<const char*>(output.pbData), static_cast<Length>(output.cbData));
    }
    SecureZeroMemory(output.pbData, output.cbData);
    LocalFree(output.pbData);
    return result;
}
}

QByteArray FogHubTokenStore::load()
{
    QSettings settings;
    settings.setFallbacksEnabled(false);
    return transformToken(settings.value(tokenKey).toByteArray(), Operation::Unprotect);
}

void FogHubTokenStore::save(const QByteArray& token)
{
    const QByteArray protectedToken = transformToken(token, Operation::Protect);
    if (protectedToken.isEmpty()) {
        clear();
        return;
    }

    QSettings().setValue(tokenKey, protectedToken);
}

void FogHubTokenStore::clear()
{
    QSettings().remove(tokenKey);
}
#else
namespace {
QByteArray sessionToken;
}

QByteArray FogHubTokenStore::load()
{
    return sessionToken;
}

void FogHubTokenStore::save(const QByteArray& token)
{
    sessionToken = token;
}

void FogHubTokenStore::clear()
{
    sessionToken.clear();
}
#endif
