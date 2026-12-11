#include "foghubaccessform.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QUrl>

namespace {
bool validPassword(const QString& value)
{
    const auto length = value.toUcs4().size();
    return length >= 8 && length <= 20;
}

QString recoveryToken(const QString& input)
{
    const QString text = input.trimmed();
    if (!text.startsWith("http:", Qt::CaseInsensitive) && !text.startsWith("https:", Qt::CaseInsensitive)) return text;
    const QUrl link(text, QUrl::StrictMode);
    if (!link.isValid() || link.host().isEmpty()) return {};
    for (const auto& pair : link.query(QUrl::FullyEncoded).toLatin1().split('&')) {
        const auto equals = pair.indexOf('=');
        if (equals < 0 || QUrl::fromPercentEncoding(pair.left(equals)) != "token") continue;
        const QString value = QUrl::fromPercentEncoding(pair.mid(equals + 1).replace('+', ' '));
        return value.trimmed().isEmpty() ? QString() : value;
    }
    return {};
}

QString validationField(const QJsonDocument& document, const QStringList& allowed)
{
    auto fields = document.array();
    if (document.isObject()) fields.append(document.object());
    for (const auto& item : fields) {
        const QString field = item.toObject().value("field").toString();
        if (allowed.contains(field)) return field;
    }
    return {};
}
}

FogHubAccessForm::~FogHubAccessForm() { abort(); }

void FogHubAccessForm::abort()
{
    if (!m_Reply) return;
    auto* reply = m_Reply.data();
    m_Reply.clear();
    disconnect(reply, nullptr, this, nullptr);
    reply->abort();
    reply->deleteLater();
}

void FogHubAccessForm::setState(const QString& state, const QString& error, const QString& field)
{
    m_State = state;
    m_Error = error;
    m_Field = field;
    emit changed();
}

void FogHubAccessForm::reset()
{
    abort();
    setState(QStringLiteral("idle"));
}

void FogHubAccessForm::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    abort();
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::changed, this, [this] {
            if (m_Reply && (m_Account->busy() || m_Account->state() != "signedOut")) reset();
        });
        connect(account, &QObject::destroyed, this, [this] {
            m_Account.clear();
            reset();
            emit accountChanged();
        });
    }
    reset();
    emit accountChanged();
}

bool FogHubAccessForm::canSubmit() const
{
    return !m_Reply && (m_State == "idle" || m_State == "error") &&
            m_Account && !m_Account->busy() && m_Account->state() == "signedOut";
}

void FogHubAccessForm::registerUser(const QString& login, const QString& password, bool agree,
                                    const QString& referral, const QString& region, bool onlyFh)
{
    if (!canSubmit()) return;
    if (login.trimmed().isEmpty()) { setState("error", "required", "login"); return; }
    if (!validPassword(password)) { setState("error", "length", "password"); return; }
    if (!agree) { setState("error", "agreement", "align"); return; }
    QJsonObject body{{"login",login.trimmed()}, {"password",password}, {"align",true}, {"only_fh",onlyFh}};
    if (!referral.isEmpty()) body.insert("referral", referral);
    if (!region.trimmed().isEmpty()) {
        bool ok;
        const auto number = region.trimmed().toLongLong(&ok);
        if (!ok) { setState("error", "integer", "region"); return; }
        body.insert("region", number);
    }
    send(Register, body);
}

void FogHubAccessForm::requestLink(const QString& login)
{
    if (!canSubmit()) return;
    if (login.trimmed().isEmpty()) { setState("error", "required", "login"); return; }
    send(Restore, {{"login", login.trimmed()}});
}

void FogHubAccessForm::changePassword(const QString& tokenOrLink, const QString& password)
{
    if (!canSubmit()) return;
    const QString token = recoveryToken(tokenOrLink);
    if (token.isEmpty()) { setState("error", "token", "token"); return; }
    if (!validPassword(password)) { setState("error", "length", "password"); return; }
    send(ChangePassword, {{"token", token}, {"password", password}});
}

void FogHubAccessForm::send(Operation operation, const QJsonObject& body)
{
    const QString path = operation == Register ? QStringLiteral("user/register") :
                         operation == Restore ? QStringLiteral("user/restore") : QStringLiteral("user/change-password");
    auto* reply = m_Account->sendAccountForm("POST", path, body, false);
    if (!reply) { setState("error", "service"); return; }
    m_Reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, operation, reply] { finish(operation, reply); });
    setState(QStringLiteral("sending"));
}

void FogHubAccessForm::finish(Operation operation, QNetworkReply* reply)
{
    if (reply != m_Reply) return;
    m_Reply.clear();
    reply->deleteLater();
    if (!m_Account || m_Account->busy() || m_Account->state() != "signedOut") { reset(); return; }
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const auto document = QJsonDocument::fromJson(reply->readAll());
    if (status >= 400 && status < 500 && status != 408) {
        if (status == 422 || status == 400) {
            const QStringList fields = operation == Register ? QStringList{"login","password","align","referral","region","only_fh"} :
                operation == Restore ? QStringList{"login"} : QStringList{"token","password"};
            setState("error", "validation", validationField(document, fields));
        } else if (status == 429) setState("error", "limited");
        else if (operation == ChangePassword && (status == 404 || status == 410)) setState("error", "token", "token");
        else setState("error", "rejected");
        return;
    }
    if (status < 200 || status >= 300 || reply->error() != QNetworkReply::NoError) {
        setState("uncertain", "unconfirmed");
        return;
    }
    const auto body = document.object();
    const QString result = body.value("result").toString();
    if (operation == Register) {
        if (result == "success" && body.value("registered").toBool() &&
                (body.value("token").isUndefined() || body.value("token").isNull())) {
            setState(QStringLiteral("registered"));
            return;
        }
        const auto previous = m_Account->state();
        const auto previousError = m_Account->m_Error;
        m_Account->handleSuccess(FogHubAccount::Login, body);
        if (m_Account->state() == "signedIn" || m_Account->state() == "codeRequired") {
            m_State = m_Account->state() == "signedIn" ? QStringLiteral("authenticated") : QStringLiteral("challenge");
            m_Account->notify(previous);
            emit changed();
        } else {
            m_Account->m_Error = previousError;
            setState("uncertain", "invalid");
        }
        return;
    }
    if (result != "success") { setState("uncertain", "invalid"); return; }
    setState(operation == Restore ? QStringLiteral("linkSent") : QStringLiteral("passwordChanged"));
}
