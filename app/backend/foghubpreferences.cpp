#include "foghubpreferences.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>

namespace {
const QStringList profileFlags = {"resume", "only_fh", "with_2fa"};
const QStringList notificationFlags = {"notify_favorite_pc", "notify_favorite_game", "notify_save",
                                       "notify_cloud_save", "notify_session", "notify_pc_offline"};
const QStringList numberFields = {"region", "interval"};

bool readValues(const QJsonObject& response, bool profile, qint64 owner, QVariantMap& values)
{
    if (response.value("result").toString() != "success") return false;
    const auto source = response.value(profile ? "user" : "notifications").toObject();
    if (profile) {
        if (source.value("id") != QJsonValue(owner)) return false;
        for (const auto& field : numberFields) {
            const auto v = source.value(field);
            if (!v.isString() && !v.isDouble() && !v.isNull() && !v.isUndefined()) return false;
            values.insert(field, v.toVariant().toString());
        }
    }
    for (const auto& field : profile ? profileFlags : notificationFlags) {
        const auto v = source.value(field);
        if (v.isBool()) values.insert(field, v.toBool());
        else if (profile && (v.isNull() || v.isUndefined())) values.insert(field, false);
        else return false;
    }
    return true;
}

QString numericChange(const QString& field, const QString& text, const QVariant& previous, QJsonObject& body)
{
    if (text == previous.toString()) return {};
    auto digits = text.trimmed();
    if (digits.isEmpty()) {
        if (field == "interval") return QStringLiteral("required");
        if (!previous.toString().isEmpty()) body.insert(field, QJsonValue::Null);
        return {};
    }
    bool ok;
    for (int i = 0; i < digits.size(); ++i) {
        const QChar ch = digits.at(i);
        if (ch.isDigit()) digits[i] = QChar(ushort('0' + ch.digitValue()));
        else if (i || (ch != '+' && ch != '-')) return QStringLiteral("integer");
    }
    const auto number = digits.toLongLong(&ok, 10);
    if (!ok) return QStringLiteral("integer");
    const QJsonValue value(number);
    // Qt 5 uses doubles for JSON. Do not send a rounded integer.
    if (value.toVariant().toLongLong(&ok) != number || !ok) return QStringLiteral("integer");
    if (QString::number(number) != previous.toString()) body.insert(field, value);
    return {};
}

QString validationField(const QJsonDocument& document, bool profile)
{
    const auto fields = profile ? profileFlags + numberFields + QStringList{"password"} : notificationFlags;
    const auto issues = document.array();
    for (const auto& issue : issues) {
        const auto field = issue.toObject().value("field").toString();
        if (fields.contains(field)) return field;
    }
    return {};
}

bool confirmsValues(const QJsonObject& source, const QJsonObject& expected, const QVariantMap& values)
{
    for (auto it = expected.begin(); it != expected.end(); ++it) {
        if (!source.contains(it.key())) return false;
        const auto actual = values.value(it.key());
        if (it.value().isBool()) {
            if (actual.toBool() != it.value().toBool() || !source.value(it.key()).isBool()) return false;
        } else if (it.value().isNull()) {
            if (!actual.toString().isEmpty()) return false;
        } else {
            bool ok;
            if (actual.toString().toLongLong(&ok) != it.value().toVariant().toLongLong() || !ok) return false;
        }
    }
    return true;
}
}

FogHubPreferences::~FogHubPreferences()
{
    cancelReply();
}

void FogHubPreferences::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    forget();
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::stateChanged, this, [this] {
            if (m_Owner && !sameOwner()) {
                forget();
                setResult(QStringLiteral("error"), QStringLiteral("session"));
            }
        });
        connect(account, &QObject::destroyed, this, [this] {
            forget();
            m_Account.clear();
            setResult(QStringLiteral("error"), QStringLiteral("session"));
            emit accountChanged();
        });
    }
    setResult(QStringLiteral("idle"));
    emit accountChanged();
}

bool FogHubPreferences::sameOwner() const
{
    return m_Owner > 0 && m_Account && m_Account->state() == "signedIn" && m_Account->m_UserId == m_Owner;
}

void FogHubPreferences::forget()
{
    cancelReply();
    m_Owner = 0;
    m_Mode.clear();
    m_Values.clear();
}

void FogHubPreferences::cancelReply()
{
    ++m_Generation;
    if (!m_Reply) return;
    auto* reply = m_Reply.data();
    m_Reply.clear();
    disconnect(reply, nullptr, this, nullptr);
    reply->abort();
    reply->deleteLater();
}

void FogHubPreferences::setResult(const QString& state, const QString& error, const QString& field)
{
    m_State = state;
    m_Error = error;
    m_ErrorField = field;
    emit changed();
}

void FogHubPreferences::load(const QString& mode)
{
    if (mode != "profile" && mode != "notifications") {
        forget();
        setResult(QStringLiteral("error"), QStringLiteral("invalid"));
        return;
    }
    if (!m_Account || m_Account->state() != "signedIn" || m_Account->m_UserId <= 0) {
        forget();
        setResult(QStringLiteral("error"), QStringLiteral("session"));
        return;
    }
    if (m_Mode == mode && sameOwner() && m_Reply) return;
    cancelReply();
    if (m_Mode != mode || !sameOwner()) m_Values.clear();
    m_Mode = mode;
    m_Owner = m_Account->m_UserId;
    request(false);
}

void FogHubPreferences::save(const QVariantMap& draft)
{
    if (m_State != "ready" || m_Reply || !sameOwner()) return;
    const bool profile = m_Mode == "profile";
    QJsonObject body;
    if (profile) {
        for (const auto& field : numberFields) {
            if (!draft.contains(field)) continue;
            const auto value = draft.value(field);
            const auto error = !value.isNull() && !value.canConvert<QString>() ? QStringLiteral("integer") :
                               numericChange(field, value.toString(), m_Values.value(field), body);
            if (!error.isEmpty()) {
                setResult(QStringLiteral("ready"), error, field);
                return;
            }
        }
    }
    for (const auto& field : profile ? profileFlags : notificationFlags) {
        if (!draft.contains(field)) continue;
        const auto value = draft.value(field);
        if (value.userType() != QMetaType::Bool) {
            setResult(QStringLiteral("ready"), QStringLiteral("validation"), field);
            return;
        }
        if (value.toBool() != m_Values.value(field).toBool()) body.insert(field, value.toBool());
    }
    if (profile) {
        const auto passwordField = draft.value("password");
        if (!passwordField.isNull() && passwordField.userType() != QMetaType::QString) {
            setResult(QStringLiteral("ready"), QStringLiteral("validation"), QStringLiteral("password"));
            return;
        }
        const auto password = passwordField.toString();
        if (!password.isEmpty()) {
            const auto length = password.toUcs4().size();
            if (length < 8 || length > 20) {
                setResult(QStringLiteral("ready"), QStringLiteral("passwordLength"), QStringLiteral("password"));
                return;
            }
            body.insert("password", password);
        }
    }
    if (body.isEmpty()) finishSave();
    else request(true, body);
}

void FogHubPreferences::request(bool writing, const QJsonObject& body)
{
    const bool profile = m_Mode == "profile";
    const QString path = profile ? (writing ? QStringLiteral("user/update") : QStringLiteral("user/me"))
                                 : QStringLiteral("user/notifications");
    auto* reply = m_Account->sendAccountForm(writing ? "PATCH" : "GET", path, body, true);
    if (!reply) {
        setResult(QStringLiteral("error"), QStringLiteral("session"));
        return;
    }
    m_Reply = reply;
    QJsonObject expected;
    for (auto it = body.begin(); it != body.end(); ++it) {
        if (it.key() != "password") expected.insert(it.key(), it.value());
    }
    connect(reply, &QNetworkReply::finished, this, [this, reply, writing, expected] { complete(reply, writing, expected); });
    setResult(writing ? QStringLiteral("saving") : QStringLiteral("loading"));
}

void FogHubPreferences::complete(QNetworkReply* reply, bool writing, const QJsonObject& expected)
{
    if (reply != m_Reply) return;
    m_Reply.clear();
    reply->deleteLater();
    if (!sameOwner()) {
        forget();
        setResult(QStringLiteral("error"), QStringLiteral("session"));
        return;
    }
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status == 401) {
        m_Account->expireSession();
        return;
    }
    const bool profile = m_Mode == "profile";
    const auto document = QJsonDocument::fromJson(reply->readAll());
    if (status == 400 || status == 422 || status == 403 || status == 429) {
        const QString error = status == 403 ? QStringLiteral("forbidden") : status == 429 ? QStringLiteral("limited")
                                                                                         : QStringLiteral("validation");
        setResult(writing ? QStringLiteral("ready") : QStringLiteral("error"), error, validationField(document, profile));
        return;
    }
    if (status < 200 || status >= 300 || reply->error() != QNetworkReply::NoError) {
        const bool network = !status || (status >= 200 && status < 300);
        setResult(QStringLiteral("error"), writing ? QStringLiteral("unconfirmed") :
                  (network ? QStringLiteral("network") : QStringLiteral("service")));
        return;
    }
    QVariantMap received;
    const auto response = document.object();
    if (profile && response.value("result").toString() == "success") {
        const auto id = response.value("user").toObject().value("id");
        bool ok;
        const auto returnedOwner = id.toVariant().toLongLong(&ok);
        if (ok && returnedOwner > 0 && id == QJsonValue(returnedOwner) && returnedOwner != m_Owner) {
            m_Account->expireSession();
            return;
        }
    }
    if (!readValues(response, profile, m_Owner, received) ||
            (writing && !confirmsValues(response.value(profile ? "user" : "notifications").toObject(), expected, received))) {
        setResult(QStringLiteral("error"), writing ? QStringLiteral("unconfirmed") : QStringLiteral("invalid"));
        return;
    }
    m_Values = received;
    if (!writing) {
        setResult(QStringLiteral("ready"));
        return;
    }
    const auto account = m_Account;
    const auto owner = m_Owner;
    finishSave();
    if (profile && account && account->state() == "signedIn" && account->m_UserId == owner) account->refresh();
}

void FogHubPreferences::finishSave()
{
    const auto generation = m_Generation;
    const QPointer<FogHubPreferences> guard(this);
    setResult(QStringLiteral("ready"));
    if (guard && m_Generation == generation && m_State == "ready" && sameOwner()) emit saved();
}
