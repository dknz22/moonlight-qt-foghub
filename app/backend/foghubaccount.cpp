#include "foghubaccount.h"
#include "foghubtokenstore.h"

#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QUrlQuery>
#include <cmath>
#include <cstring>
#include <limits>

namespace {
// Payment and rental POSTs have no idempotency key. Supply a non-rewindable device rather
// than a QByteArray that the HTTP backend can replay after a connection loss.
class SingleUseUpload : public QIODevice
{
public:
    explicit SingleUseUpload(const QByteArray& data) : m_Data(data) { open(ReadOnly | Unbuffered); }
    bool isSequential() const override { return true; }
    bool reset() override { return false; }
    qint64 bytesAvailable() const override { return m_Data.size() - m_Offset + QIODevice::bytesAvailable(); }

protected:
    qint64 readData(char* destination, qint64 maxSize) override {
        const qint64 count = qMin<qint64>(maxSize, m_Data.size() - m_Offset);
        if (count == 0) return m_Offset == m_Data.size() ? -1 : 0;
        std::memcpy(destination, m_Data.constData() + m_Offset, size_t(count));
        m_Offset += count;
        return count;
    }
    qint64 writeData(const char*, qint64) override { return -1; }

private:
    const QByteArray m_Data;
    qint64 m_Offset = 0;
};

QNetworkRequest apiRequest(const QUrl& url)
{
    QNetworkRequest req(url);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    req.setAttribute(QNetworkRequest::CacheSaveControlAttribute, false);
    req.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    req.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    req.setRawHeader("Accept", "application/json");
    return req;
}

void startTimeout(QNetworkReply* reply)
{
    QTimer::singleShot(20000, reply, [reply]() {
        if (!reply->isFinished()) {
#ifdef FOGHUB_REPORTS
            reply->setProperty("fogHubTimedOut", true);
#endif
            reply->abort();
        }
    });
}

bool validToken(const QString& token)
{
    if (token.isEmpty()) return false;
    for (QChar ch : token) {
        if (ch.unicode() < '!' || ch.unicode() > '~') return false;
    }
    return true;
}

bool readInteger(const QJsonValue& value, qint64& number)
{
    if (!value.isDouble()) return false;
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    number = value.toInteger();
    return number != 0 || value.toDouble() == 0;
#else
    const double d = value.toDouble();
    // Qt 5 stores JSON numbers as doubles. Reject values that lost integer precision.
    if (std::abs(d) > 9007199254740991.0 || std::trunc(d) != d) return false;
    number = static_cast<qint64>(d);
    return true;
#endif
}
}

FogHubAccount::FogHubAccount(QObject* parent, QNetworkAccessManager* network)
    : QObject(parent),
      m_Network(network ? network : new QNetworkAccessManager(this)),
      m_ChallengeTimer(this)
{
    m_ChallengeTimer.setSingleShot(true);
    m_ChallengeTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_ChallengeTimer, &QTimer::timeout, this, [this]() {
        // A submission made before the deadline can still succeed at the server.
        if (!busy() && m_State == "codeRequired") {
            const QString previous = m_State;
            discardChallenge();
            m_Error = QStringLiteral("expired");
            notify(previous);
        }
    });

    m_Token = FogHubTokenStore::load();
    if (!m_Token.isEmpty()) {
        if (validToken(QString::fromLatin1(m_Token))) {
            m_State = QStringLiteral("restoring");
            refresh();
        } else {
            clearSession();
            m_Error = QStringLiteral("session");
        }
    }
}

FogHubAccount::~FogHubAccount()
{
    // Cancel account-owned favorite requests while the network manager is still alive.
    cancelGameWrites();
    delete m_Favorites;
    abortRequest();
}

void FogHubAccount::notify(const QString& previousState)
{
    if (previousState != m_State) emit stateChanged();
    emit changed();
}

void FogHubAccount::abortRequest()
{
    if (m_Reply) {
        auto* reply = m_Reply;
        m_Reply = nullptr;
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
}

void FogHubAccount::discardChallenge()
{
    m_ChallengeTimer.stop();
    m_Challenge.clear();
    if (m_State == "codeRequired") m_State = QStringLiteral("signedOut");
}

void FogHubAccount::clearSession()
{
    discardChallenge();
    cancelGameWrites();
    m_Token.clear();
    m_UserName.clear();
    m_UserId = 0;
    m_Balance = 0;
    m_State = QStringLiteral("signedOut");
    FogHubTokenStore::clear();
}

void FogHubAccount::login(const QString& name, const QString& password)
{
    if (busy() || m_State != "signedOut") return;
    const QString login = name.trimmed();
    if (login.isEmpty() || password.isEmpty()) {
        m_Error = QStringLiteral("credentials");
        emit changed();
        return;
    }
    request(Login, {{"login", login}, {"password", password}});
}

void FogHubAccount::confirmCode(const QString& code)
{
    if (busy() || m_State != "codeRequired") return;
    const QString value = code.trimmed();
    if (m_Deadline.hasExpired()) {
        const QString previous = m_State;
        discardChallenge();
        m_Error = QStringLiteral("expired");
        notify(previous);
    } else if (value.isEmpty()) {
        m_Error = QStringLiteral("code");
        emit changed();
    } else {
        request(Confirm, {{"two_factor_token", m_Challenge}, {"code", value}});
    }
}

void FogHubAccount::cancelCode()
{
    if (m_State != "codeRequired" && m_State != "signedOut") return;
    const QString previous = m_State;
    abortRequest();
    discardChallenge();
    m_Error.clear();
    notify(previous);
}

void FogHubAccount::refresh()
{
    if (!busy() && !m_Token.isEmpty()) request(Profile);
}

void FogHubAccount::logout()
{
    const QString previous = m_State;
    abortRequest();
    clearSession();
    m_Error.clear();
    notify(previous);
}

void FogHubAccount::request(Operation operation, const QJsonObject& body)
{
    const char* path = operation == Profile ? "me" : operation == Login ? "login" : "login-2fa";
    auto req = apiRequest(QUrl(QStringLiteral("https://foghub.ru/gamer/user/") + QLatin1String(path)));
    m_Error.clear();
    if (operation == Profile) {
        req.setRawHeader("Authorization", "Bearer " + m_Token);
        m_Reply = m_Network->get(req);
    } else {
        req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        m_Reply = m_Network->post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    }
    auto* reply = m_Reply;
    connect(reply, &QNetworkReply::finished, this, [this, operation, reply]() { complete(operation, reply); });
    startTimeout(reply);
    emit changed();
}

FogHubGameReply::FogHubGameReply(QNetworkReply* reply)
    : QObject(reply), m_Reply(reply)
{
    connect(reply, &QNetworkReply::finished, this, [this]() {
        int status = m_Reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (m_Reply->error() != QNetworkReply::NoError && status < 300) status = 0;
        m_Reply->deleteLater();
        emit completed(status, QString::fromUtf8(m_Reply->readAll()));
    });
}

void FogHubGameReply::abort()
{
    m_Reply->abort();
}

void FogHubAccount::cancelGameWrites()
{
    if (m_GameWrites.isEmpty()) return;
    const auto writes = m_GameWrites;
    m_GameWrites.clear();
    for (auto* reply : writes) {
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
    emit pendingGameFavoritesChanged();
}

void FogHubAccount::setGameFavorite(int id, bool favorite)
{
    if (id <= 0 || m_GameWrites.contains(id)) return;
    QJsonObject body{{"id", id}};
    if (!favorite) body.insert("remove", true);
    auto* reply = postOnce(WriteEndpoint::GameFavorite, body);
    if (!reply) return;
    m_GameWrites.insert(id, reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, id, favorite] {
        m_GameWrites.remove(id);
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto result = QJsonDocument::fromJson(reply->readAll()).object();
        if (status == 401) {
            expireSession();
        } else if (status == 200 && reply->error() == QNetworkReply::NoError &&
                   result.value("result").toString() == "success" &&
                   result.value("is_favorite") == QJsonValue(favorite)) {
            emit gameFavoriteChanged(id, favorite);
        } else {
            emit gameFavoriteFailed(id);
        }
        emit pendingGameFavoritesChanged();
    });
    emit pendingGameFavoritesChanged();
}

QObject* FogHubAccount::getGameCatalog(const QString& path)
{
    const QUrl route(path, QUrl::StrictMode);
    if (!route.isValid() || !route.isRelative() || !route.authority().isEmpty() || route.hasFragment() ||
            (route.path() != "game" && route.path() != "game/search" && route.path() != "game/view")) return nullptr;
    auto req = apiRequest(QUrl(QStringLiteral("https://foghub.ru/gamer/")).resolved(route));
    if (m_State == "signedIn") req.setRawHeader("Authorization", "Bearer " + m_Token);
    auto* reply = m_Network->get(req);
    startTimeout(reply);
    return new FogHubGameReply(reply);
}

QNetworkReply* FogHubAccount::getAuthenticated(ReadEndpoint endpoint, const QUrlQuery& query)
{
    if (m_State != "signedIn") return nullptr;
    QString path;
    switch (endpoint) {
    case ReadEndpoint::Sessions:   path = QStringLiteral("session"); break;
    case ReadEndpoint::Session:    path = QStringLiteral("session/view"); break;
    case ReadEndpoint::Operations: path = QStringLiteral("user/operations"); break;
    case ReadEndpoint::Plans:      path = QStringLiteral("user/plans"); break;
    case ReadEndpoint::RentalTerms: path = QStringLiteral("pc/play"); break;
    case ReadEndpoint::RentalStatus: path = QStringLiteral("pc/play-success"); break;
    case ReadEndpoint::Review: path = QStringLiteral("session/review"); break;
    case ReadEndpoint::FavoritePcs: path = QStringLiteral("pc"); break;
    case ReadEndpoint::FavoriteInfo: path = QStringLiteral("pc/view"); break;
    case ReadEndpoint::BookingInfo: path = QStringLiteral("pc/view"); break;
    case ReadEndpoint::Bookings: path = QStringLiteral("pc/bookings"); break;
    }
    QUrl url(QStringLiteral("https://foghub.ru/gamer/") + path);
    url.setQuery(query);
    auto req = apiRequest(url);
    req.setRawHeader("Authorization", "Bearer " + m_Token);
    auto* reply = m_Network->get(req);
    startTimeout(reply);
    return reply;
}

QNetworkReply* FogHubAccount::postCheckout(int planId, const QString& email)
{
    QJsonObject body{{"plan_id", planId}};
    const QString receipt = email.trimmed();
    if (!receipt.isEmpty()) body.insert("email", receipt);
    return postOnce(WriteEndpoint::Checkout, body);
}

QNetworkReply* FogHubAccount::postRental(int pcId, const QJsonObject& quote, const QString& pin)
{
    const bool resume = quote.value("resume").toBool();
    QJsonObject body{{"id", pcId}, {"gameId", quote.value("game_id")}, {"resume", resume}};
    if (!resume) body.insert("pin", pin);
    for (const auto* key : {"use_bonus", "insecure"}) {
        if (quote.contains(key)) body.insert(key, quote.value(key));
    }
    return postOnce(WriteEndpoint::Rental, body);
}

namespace {
QNetworkReply* sendJsonOnce(QNetworkAccessManager* network, QNetworkRequest req, const QJsonObject& body, bool patch)
{
    const auto json = QJsonDocument(body).toJson(QJsonDocument::Compact);
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setHeader(QNetworkRequest::ContentLengthHeader, json.size());
    req.setAttribute(QNetworkRequest::DoNotBufferUploadDataAttribute, true);
    req.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
    auto* upload = new SingleUseUpload(json);
    auto* reply = patch ? network->sendCustomRequest(req, "PATCH", upload) : network->post(req, upload);
    upload->setParent(reply);
    startTimeout(reply);
    return reply;
}
}

QNetworkReply* FogHubAccount::sendAccountForm(const QByteArray& method, const QString& path,
                                             const QJsonObject& body, bool authenticated)
{
    if (authenticated ? m_State != "signedIn" : (m_State != "signedOut" || busy())) return nullptr;
    auto req = apiRequest(QUrl(QStringLiteral("https://foghub.ru/gamer/") + path));
    if (authenticated) req.setRawHeader("Authorization", "Bearer " + m_Token);
    if (method == "GET") {
        auto* reply = m_Network->get(req);
        startTimeout(reply);
        return reply;
    }
    if (method != "POST" && method != "PATCH") return nullptr;
    return sendJsonOnce(m_Network, req, body, method == "PATCH");
}

QNetworkReply* FogHubAccount::postOnce(WriteEndpoint endpoint, const QJsonObject& body)
{
    if (m_State != "signedIn") return nullptr;
    QString path;
    switch (endpoint) {
    case WriteEndpoint::Checkout: path = QStringLiteral("user/pay"); break;
    case WriteEndpoint::Rental: path = QStringLiteral("pc/play"); break;
    case WriteEndpoint::EndRental: path = QStringLiteral("session/close"); break;
    case WriteEndpoint::Review: path = QStringLiteral("session/review"); break;
    case WriteEndpoint::GameFavorite: path = QStringLiteral("game/favorite"); break;
    case WriteEndpoint::Favorite: path = QStringLiteral("pc/favorite"); break;
    case WriteEndpoint::CreateBooking: path = QStringLiteral("pc/book"); break;
    }
    auto req = apiRequest(QUrl(QStringLiteral("https://foghub.ru/gamer/") + path));
    req.setRawHeader("Authorization", "Bearer " + m_Token);
    return sendJsonOnce(m_Network, req, body, false);
}

QNetworkReply* FogHubAccount::patchBooking(const QJsonObject& body)
{
    if (m_State != "signedIn") return nullptr;
    auto req = apiRequest(QUrl(QStringLiteral("https://foghub.ru/gamer/pc/book")));
    req.setRawHeader("Authorization", "Bearer " + m_Token);
    return sendJsonOnce(m_Network, req, body, true);
}

QNetworkReply* FogHubAccount::deleteBooking(qint64 id)
{
    if (m_State != "signedIn" || id <= 0) return nullptr;
    auto req = apiRequest(QUrl(QStringLiteral("https://foghub.ru/gamer/pc/book?id=") + QString::number(id)));
    req.setRawHeader("Authorization", "Bearer " + m_Token);
    req.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
    auto* reply = m_Network->deleteResource(req);
    startTimeout(reply);
    return reply;
}

void FogHubAccount::reportRentalEnded(qint64 owner, qint64 sessionId, int pcId)
{
    if (m_State != "signedIn" || m_UserId != owner) return;
    // A profile read dispatched before the close can carry the old balance.
    abortRequest();
    refresh();
    if (m_State == "signedIn" && m_UserId == owner) emit rentalEnded(sessionId, pcId);
}

void FogHubAccount::expireSession()
{
    const QString previous = m_State;
    abortRequest();
    clearSession();
    m_Error = QStringLiteral("session");
    notify(previous);
}

void FogHubAccount::complete(Operation operation, QNetworkReply* reply)
{
    if (reply != m_Reply) return;
    m_Reply = nullptr;
    reply->deleteLater();
    const QString previous = m_State;
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status < 200 || status >= 300) {
        handleFailure(operation, status);
    } else if (reply->error() != QNetworkReply::NoError) {
        m_Error = QStringLiteral("network");
    } else {
        handleSuccess(operation, QJsonDocument::fromJson(reply->readAll()).object());
    }
    if (m_State == "codeRequired" && m_Deadline.hasExpired()) {
        discardChallenge();
        m_Error = QStringLiteral("expired");
    }
    notify(previous);
}

void FogHubAccount::handleFailure(Operation operation, int status)
{
    if (operation == Profile && status == 401) {
        clearSession();
        m_Error = QStringLiteral("session");
    } else if (operation == Profile && status == 403) {
        m_Error = QStringLiteral("forbidden");
    } else if (status == 429) {
        if (operation == Confirm) discardChallenge();
        m_Error = QStringLiteral("limited");
    } else if (operation == Confirm && status == 410) {
        discardChallenge();
        m_Error = QStringLiteral("expired");
    } else if (operation != Profile && (status == 400 || status == 401 || status == 403)) {
        m_Error = operation == Login ? QStringLiteral("credentials") : QStringLiteral("code");
    } else {
        m_Error = status ? QStringLiteral("service") : QStringLiteral("network");
    }
}

void FogHubAccount::handleSuccess(Operation operation, const QJsonObject& body)
{
    m_Error = QStringLiteral("invalid");
    const QString result = body.value("result").toString();
    if (operation == Login && result == "2fa_required") {
        const QString challenge = body.value("two_factor_token").toString();
        qint64 seconds = 300;
        if ((body.contains("requires_2fa") && !body.value("requires_2fa").toBool()) || !validToken(challenge) ||
                (body.contains("expires_in") && !readInteger(body.value("expires_in"), seconds))) return;
        if (seconds <= 0) {
            m_Error = QStringLiteral("expired");
            return;
        }
        const int ttl = int(qMin<qint64>(seconds, (std::numeric_limits<int>::max)() / 1000)) * 1000;
        m_Challenge = challenge;
        m_Deadline = QDeadlineTimer(ttl, Qt::PreciseTimer);
        m_ChallengeTimer.start(ttl);
        m_State = QStringLiteral("codeRequired");
        m_Error.clear();
        return;
    }
    if (result != "success") return;
    const QJsonObject user = body.value("user").toObject();
    const QString name = user.value("login").toString().trimmed();
    qint64 id, balance;
    if (name.isEmpty() || !readInteger(user.value("id"), id) || id <= 0 ||
            !readInteger(user.value("balance"), balance)) return;
    if (operation != Profile) {
        const QString token = body.value("token").toString();
        if (!validToken(token) || (body.contains("token_type") &&
                body.value("token_type").toString().compare(QStringLiteral("Bearer"), Qt::CaseInsensitive) != 0)) return;
        m_Token = token.toLatin1();
        FogHubTokenStore::save(m_Token);
    } else if (m_UserId && m_UserId != id) {
        clearSession();
        m_Error = QStringLiteral("session");
        return;
    }
    discardChallenge();
    m_UserId = id;
    m_UserName = name;
    m_Balance = balance;
    m_State = QStringLiteral("signedIn");
    m_Error.clear();
}
