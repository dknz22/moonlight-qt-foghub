#include "foghubrentalterms.h"
#include "foghubreport.h"
#include "foghubpcfeatures.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLockFile>
#include <QSettings>
#include <QTimer>
#include <QUuid>
#include <QUrlQuery>
#include <limits>
#include <utility>

QJsonObject FogHubRentalTerms::parseVoiceLink(QString value)
{
    value = value.trimmed();
    if (value.isEmpty() || value.size() > 2048) return {};
    if (!value.contains("://")) value.prepend("fogmic://");
    const QUrl url(value, QUrl::StrictMode);
    if (!url.isValid() || url.scheme() != "fogmic") return {};
    const QHostAddress host(url.host());
    const auto user = url.userName(QUrl::FullyDecoded);
    const auto password = url.password(QUrl::FullyDecoded);
    if (host.isNull() || host.isLoopback() || host.isMulticast() ||
            host.isLinkLocal() || host.isEqual(QHostAddress::AnyIPv4) || host.isEqual(QHostAddress::AnyIPv6) ||
            url.port() <= 0 || user.isEmpty() || password.isEmpty() || url.hasFragment() ||
            url.hasQuery() || (!url.path().isEmpty() && url.path() != "/")) return {};
    return {{"host", host.toString()}, {"port", url.port()}, {"user", user}, {"password", password}};
}

namespace {
QJsonObject voiceEndpoint(const QJsonObject& response)
{
    // PcPlaySuccessResponse carries the credentials at the top level only.
    // The pc flags, session metadata and url_moonlight are never destinations.
    return FogHubRentalTerms::parseVoiceLink(response.value("url_microphone").toString());
}

QVariant integer(const QJsonValue& value)
{
    if (!value.isDouble()) return {};
    bool ok;
    const qint64 number = value.toVariant().toLongLong(&ok);
    return ok && QJsonValue(number) == value ? QVariant(number) : QVariant();
}

qint64 affordableMinutes(qint64 balance, qint64 price)
{
    if (price == 0) return -1;
    if (balance <= 0) return 0;
    const auto maximum = (std::numeric_limits<qint64>::max)();
    if (balance <= maximum / 60) return balance * 60 / price;

    const qint64 hours = balance / price;
    if (hours > maximum / 60) return maximum;
    quint64 minutes = quint64(hours) * 60;
    // Divide the fractional hour exactly without multiplying its numerator by 60.
    // Two remainders below a signed 64-bit price always fit in an unsigned sum.
    const quint64 remainder = quint64(balance % price);
    quint64 carry = 0;
    for (int i = 0; i < 60; ++i) {
        carry += remainder;
        if (carry >= quint64(price)) {
            carry -= quint64(price);
            ++minutes;
        }
    }
    return qint64(qMin(minutes, quint64(maximum)));
}

QString checkedAddress(const QString& address)
{
    for (QChar ch : address) {
        if (!(ch.isLetterOrNumber() || QStringLiteral(".-:[]").contains(ch))) return {};
    }
    const QUrl url(QStringLiteral("moonlight://") + address, QUrl::StrictMode);
    if (!url.isValid() || url.host().isEmpty() || url.port() <= 0 || url.port() > 65535) return {};
    return url.authority(QUrl::FullyEncoded);
}

QString httpError(int status)
{
    switch (status) {
    case 0: return QStringLiteral("network");
    case 400: case 422: return QStringLiteral("invalid");
    case 401: return QStringLiteral("session");
    case 403: return QStringLiteral("forbidden");
    case 404: return QStringLiteral("missing");
    case 409: return QStringLiteral("busy");
    case 429: return QStringLiteral("limited");
    default: return QStringLiteral("service");
    }
}

// Claim the PC before an irreversible POST, including across portable-client
// restarts. A late reply cannot mutate a newer attempt's record.
bool replaceGuard(const QString& key, const QString& expected, const QVariantMap& next)
{
    QSettings settings;
    const auto hash = QCryptographicHash::hash((settings.fileName() + key).toUtf8(), QCryptographicHash::Sha256);
    QLockFile lock(QDir::temp().filePath(QStringLiteral("moonlight-rental-") + QString::fromLatin1(hash.toHex()) + ".lock"));
    if (!lock.tryLock(0)) return false;
    settings.sync();
    const auto current = settings.value(key);
    if (settings.status() != QSettings::NoError || (current.isValid() && expected.isEmpty()) ||
            current.toMap().value("attempt").toString() != expected) return false;
    if (next.isEmpty()) settings.remove(key);
    else settings.setValue(key, next);
    settings.sync();
    return settings.status() == QSettings::NoError;
}

qint64 sessionNumber(const QJsonObject& row, int pc, int game)
{
    if (integer(row.value("pc_id")).toLongLong() != pc ||
            (game && integer(row.value("game_id")).toLongLong() != game)) return 0;
    const auto id = integer(row.value("id")).toLongLong();
    return id > 0 ? id : 0;
}

int sessionGame(const QJsonObject& row)
{
    const auto value = row.value("game_id");
    if (value.isUndefined() || value.isNull()) return 0;
    const auto game = integer(value).toLongLong();
    return game > 0 && game <= (std::numeric_limits<int>::max)() ? int(game) : -1;
}

QVariantMap pcInfoFrom(const QJsonObject& pc)
{
    auto info = fogHubPcFeatures(pc);
    for (const auto& pair : {qMakePair("merchant", "merchant"), qMakePair("region_name", "region"),
                             qMakePair("gpu", "gpu"),
                             qMakePair("cpu", "cpu"), qMakePair("status_text", "statusText")}) {
        const QString value = pc.value(pair.first).toString().trimmed();
        if (!value.isEmpty()) info.insert(pair.second, value);
    }
    for (const auto& pair : {qMakePair("rating_total", "rating"), qMakePair("rating_hardware", "hardwareRating")}) {
        const double value = pc.value(pair.first).toDouble(-1);
        if (value >= 0 && value <= 5) info.insert(pair.second, value);
    }
    const auto ping = integer(pc.value("ping"));
    if (ping.isValid() && ping.toLongLong() >= 0 && ping.toLongLong() <= (std::numeric_limits<int>::max)())
        info.insert("ping", qMax(4, ping.toInt()));
    const auto status = integer(pc.value("status"));
    if (status.isValid() && status.toLongLong() >= 0 && status.toLongLong() <= (std::numeric_limits<int>::max)())
        info.insert("statusCode", status.toInt());
    return info;
}

bool readGameInfo(const QJsonObject& body, qint64 selected, QVariantMap& info)
{
    const auto value = body.value("game");
    if (value.isUndefined() || value.isNull()) return true;
    if (!value.isObject()) return false;
    const auto game = value.toObject();
    const auto id = game.value("game_id");
    if (!id.isNull() && !id.isUndefined() && (!integer(id).isValid() || integer(id).toLongLong() != selected)) return false;
    if (selected <= 0 || selected > (std::numeric_limits<int>::max)()) return false;
    info.insert("id", int(selected));
    const auto name = game.value("name").toString().trimmed();
    if (!name.isEmpty()) info.insert("name", name);
    const auto launcher = game.value("launcher_type").toString().trimmed();
    if (!launcher.isEmpty() && integer(id).toLongLong() == selected) info.insert("launcher", launcher);
    return true;
}

bool readSessionCount(const QJsonObject& body, bool active, int pc, int game, qint64& total, qint64& firstId)
{
    const auto meta = body.value("_meta").toObject();
    const auto rows = body.value("items").toArray();
    const auto pages = integer(meta.value("pageCount"));
    const auto count = active && !meta.contains("totalCount") ? QVariant(qint64(rows.size()))
                                                              : integer(meta.value("totalCount"));
    if (!body.value("items").isArray() || integer(meta.value("currentPage")).toLongLong() != 1 ||
            !pages.isValid() || !count.isValid() || count.toLongLong() < 0) return false;
    total = count.toLongLong();
    // Closed rows use one per page. The active query uses two to detect ambiguity.
    if ((active && total > 1) || (total == 0 ? (pages.toLongLong() != 0 && pages.toLongLong() != 1)
                                              : pages.toLongLong() != total) ||
            rows.size() != (total > 0 ? 1 : 0)) return false;
    if (rows.isEmpty()) return true;
    const auto row = rows.first().toObject();
    firstId = sessionNumber(row, pc, active ? 0 : game);
    return firstId && integer(row.value("status")).toLongLong() == (active ? 1 : 2);
}
}

FogHubRentalTerms::~FogHubRentalTerms()
{
    reset();
}

void FogHubRentalTerms::abortReply()
{
    if (auto* reply = m_Reply.data()) {
        m_Reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
}

void FogHubRentalTerms::reset()
{
    m_VoiceEndpoint = {};
    abortReply();
    clearQuote();
    m_StartState = QStringLiteral("idle");
    m_StartError.clear();
    m_Pin.clear();
    m_Attempt.clear();
    m_Pc = m_RequestedGame = m_Game = 0;
    m_ClosedBefore = -1;
    m_SessionId = 0;
    m_CreatedAt = 0;
    m_ResumeAfter = 0;
    m_Recovering = false;
    m_UserCheck = false;
    m_BonusChoice = -1;
    m_PreferResume = false;
    m_ResumedSession = false;
    m_StillBound = {};
    m_ExpectedSession = 0;
    m_StartedHere = false;
    clearAccess();
}

void FogHubRentalTerms::clearQuote()
{
    m_Quote = {};
    m_PcName.clear();
    m_PcInfo.clear();
    m_GameInfo.clear();
    m_Price = -1;
    m_Balance = 0;
    m_Minutes = -1;
    m_Bonus = -1;
    m_State = QStringLiteral("idle");
}

void FogHubRentalTerms::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    reset();
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::stateChanged, this, [this]() {
            if (m_Account && m_Account->state() == "signedIn") {
                if (m_State == "session") m_State = QStringLiteral("idle");
            } else {
                reset();
                m_State = QStringLiteral("session");
            }
            emit changed();
        });
        connect(account, &QObject::destroyed, this, [this]() {
            m_Account.clear();
            reset();
            emit accountChanged();
            emit changed();
        });
    }
    emit accountChanged();
    emit changed();
}

void FogHubRentalTerms::load(int pcId, int gameId, bool preferResume)
{
    select(pcId, gameId, 0, preferResume);
}

void FogHubRentalTerms::loadSession(int pcId, qint64 sessionId)
{
    select(pcId, 0, sessionId > 0 ? sessionId : -1, false);
}

void FogHubRentalTerms::select(int pcId, int gameId, qint64 expectedSession, bool preferResume)
{
    if (m_Pc == pcId && m_RequestedGame == gameId && m_ExpectedSession == expectedSession &&
            m_StartState == "starting") return;
    const int choice = !expectedSession && !m_ExpectedSession && m_Pc == pcId && m_RequestedGame == gameId ? m_BonusChoice : -1;
    reset();
    if (pcId <= 0 || gameId < 0 || expectedSession < 0) {
        m_State = QStringLiteral("invalid");
    } else if (!m_Account || m_Account->state() != "signedIn") {
        m_State = QStringLiteral("session");
    } else {
        m_Pc = pcId;
        m_RequestedGame = gameId;
        m_ExpectedSession = expectedSession;
        m_PreferResume = preferResume;
        m_BonusChoice = choice;
        const auto record = QSettings().value(guardKey());
        if (expectedSession) {
            if (record.toMap().value("session").toLongLong() == expectedSession) restoreGuard(record.toMap());
            m_SessionId = expectedSession;
            m_StartState = QStringLiteral("checking");
            m_State = QStringLiteral("loading");
            read(Step::KnownSession);
        } else if (record.isValid()) {
            restoreGuard(record.toMap());
            beginCheck(false);
            return;
        } else {
            m_State = QStringLiteral("loading");
            read(Step::Discover);
        }
    }
    emit changed();
}

bool FogHubRentalTerms::canStart() const
{
    return !m_ExpectedSession && !m_SessionId && !m_Quote.isEmpty() && !m_Reply && m_State == "ready" && m_StartError != "binding" &&
            (m_StartState == "idle" || m_StartState == "changed" || m_StartState == "error");
}

void FogHubRentalTerms::setUseBonus(bool spend)
{
    if (!canStart() || m_Bonus <= 0 || m_BonusChoice == int(spend)) return;
    m_BonusChoice = int(spend);
    m_Quote.insert("use_bonus", spend);
    emit changed();
}

qint64 FogHubRentalTerms::signedInOwnerId() const
{
    return m_Account && m_Account->state() == "signedIn" ? m_Account->m_UserId : 0;
}

QString FogHubRentalTerms::pairingAddress() const { return m_Quote.value("url_moonlight").toString(); }
int FogHubRentalTerms::pairingPcId() const { return pairingAddress().isEmpty() ? 0 : m_Pc; }
qint64 FogHubRentalTerms::pairingOwnerId() const { return pairingPcId() && m_Account ? m_Account->m_UserId : 0; }

QString FogHubRentalTerms::activeAddress() const
{
    return activePcId() ? m_ActiveAddress : QString();
}

int FogHubRentalTerms::activePcId() const
{
    return m_AccessState == "ready" && m_StartState == "active" && m_Account &&
            m_Account->state() == "signedIn" ? m_Pc : 0;
}
qint64 FogHubRentalTerms::activeOwnerId() const { return activePcId() ? m_Account->m_UserId : 0; }
bool FogHubRentalTerms::activeBindingOnly() const { return activePcId() && m_BindingOnly; }
bool FogHubRentalTerms::activeAccessVerified() const
{
    return activePcId() && !m_GrantExpiry.hasExpired();
}

void FogHubRentalTerms::clearAccess()
{
    ++m_AccessGeneration;
    m_GrantExpiry = QDeadlineTimer(0);
    m_OpenRequested = false;
    m_BindingOnly = false;
    m_ActiveAddress.clear();
    m_AccessState = QStringLiteral("idle");
    m_AccessError.clear();
}

void FogHubRentalTerms::requestActiveAccess()
{
    // Only the optional microphone refresh can run while access is ready.
    // A user-initiated check fetches the same report and must take priority.
    if (m_Reply && activePcId()) abortReply();
    if (m_Reply || !m_Account || m_Account->state() != "signedIn" ||
            m_StartState != "active" || m_SessionId <= 0) return;
    beginAccess(true);
    emit changed();
}

bool FogHubRentalTerms::waitingForRestore() const
{
    return m_AccessState == "checking" && m_ResumeAfter > QDateTime::currentMSecsSinceEpoch();
}

void FogHubRentalTerms::beginAccess(bool userRequested)
{
    clearAccess();
    m_OpenRequested = userRequested;
    m_AccessState = QStringLiteral("checking");
    const auto remaining = qBound(qint64(0), m_ResumeAfter - QDateTime::currentMSecsSinceEpoch(), qint64(25000));
    if (!remaining) {
        read(Step::AccessReport);
        return;
    }
    const auto generation = m_AccessGeneration;
    QTimer::singleShot(int(remaining), Qt::PreciseTimer, this, [this, generation] {
        if (generation == m_AccessGeneration) {
            read(Step::AccessReport);
            emit changed();
        }
    });
}

void FogHubRentalTerms::denyAccess(const QString& reason)
{
    m_VoiceEndpoint = {};
    clearAccess();
    m_AccessState = QStringLiteral("error");
    m_AccessError = reason;
    if (reason == "closed" || reason == "changed") {
        m_StartState = QStringLiteral("error");
        m_StartError = reason;
    }
}

void FogHubRentalTerms::receiveAccess(Step step, const QJsonObject& body)
{
    if (body.value("result").toString() != "success") { denyAccess(QStringLiteral("invalid")); return; }
    if (step != Step::VerifyAccess && integer(body.value("pc").toObject().value("id")).toLongLong() != m_Pc) {
        denyAccess(QStringLiteral("changed"));
        return;
    }
    if (step == Step::AccessAddress) {
        const int game = sessionGame(body);
        QVariantMap details;
        if (game < 0 || (m_Game && game != m_Game) || !readGameInfo(body, game, details)) {
            denyAccess(QStringLiteral("invalid"));
            return;
        }
        m_PcInfo.insert(pcInfoFrom(body.value("pc").toObject()));
        if (!details.isEmpty()) m_GameInfo = details;
        const auto address = body.value("url_moonlight");
        m_BindingOnly = address.isUndefined() || address.isNull() ||
                (address.isString() && address.toString().isEmpty());
        m_ActiveAddress = checkedAddress(address.toString());
        if (!m_BindingOnly && m_ActiveAddress.isEmpty()) { denyAccess(QStringLiteral("invalid")); return; }
        if (m_OpenRequested || m_BindingOnly) { read(Step::VerifyAccess); return; }
        m_AccessState = QStringLiteral("ready");
        return;
    }
    const auto row = body.value("session").toObject();
    const auto game = sessionGame(row);
    if (sessionNumber(row, m_Pc, 0) != m_SessionId || game < 0 || (m_Game && game && m_Game != game)) {
        denyAccess(QStringLiteral("changed"));
        return;
    }
    const auto status = integer(row.value("status")).toLongLong();
    if (status == 2) { denyAccess(QStringLiteral("closed")); return; }
    if (status != 1 && (step == Step::VerifyAccess || row.contains("status"))) {
        denyAccess(QStringLiteral("invalid"));
        return;
    }
    if (step == Step::AccessReport) {
        const auto voice = voiceEndpoint(body);
        if (!voice.isEmpty()) m_VoiceEndpoint = voice;
        if (game) m_Game = game;
        const auto pc = body.value("pc").toObject();
        m_PcInfo.insert(pcInfoFrom(pc));
        const auto name = pc.value("name").toString().trimmed();
        if (!name.isEmpty()) m_PcName = name;
        read(Step::AccessAddress);
        return;
    }
    m_AccessState = QStringLiteral("ready");
    if (!m_OpenRequested) return;
    m_OpenRequested = false;
    m_GrantExpiry = QDeadlineTimer(30000);
    emit changed();
    if (activeAccessVerified()) emit activeAccessReady();
}

QString FogHubRentalTerms::guardKey() const
{
    return QStringLiteral("foghub/rentalAttempts/%1/%2").arg(m_Account->m_UserId).arg(m_Pc);
}

void FogHubRentalTerms::restoreGuard(const QVariantMap& record)
{
    m_Attempt = record.value("attempt").toString();
    m_Game = record.value("game").toInt();
    m_ClosedBefore = record.value("closed", -1).toLongLong();
    m_SessionId = record.value("session").toLongLong();
    m_ResumedSession = m_SessionId > 0 && record.value("resume").toBool();
    m_ResumeAfter = record.value("resumeAfter").toLongLong();
    m_CreatedAt = record.value("created").toLongLong();
    m_Recovering = true;
    m_Pin.clear();
    m_StillBound = {};
    m_StartState = QStringLiteral("uncertain");
}

void FogHubRentalTerms::confirmStart(const QString& pin)
{
    if (!canStart() || !requiresPin() || resume()) return;
    bool valid = pin.size() == 4;
    for (QChar ch : pin) valid = valid && ch >= QLatin1Char('0') && ch <= QLatin1Char('9');
    if (!valid) {
        m_StartState = QStringLiteral("error");
        m_StartError = QStringLiteral("pin");
    } else {
        m_Pin = pin;
        checkNewRental();
        return;
    }
    emit changed();
}

void FogHubRentalTerms::confirmResume(std::function<bool()> stillBound)
{
    if (!canStart() || !resume() || requiresPin()) return;
    if (!stillBound || !stillBound()) {
        m_StartState = QStringLiteral("error");
        m_StartError = QStringLiteral("binding");
        emit changed();
        return;
    }
    m_StillBound = std::move(stillBound);
    checkNewRental();
}

void FogHubRentalTerms::checkNewRental()
{
    const auto record = QSettings().value(guardKey());
    if (record.isValid()) {
        restoreGuard(record.toMap());
        beginCheck(false);
        return;
    }
    m_StartError.clear();
    m_StartState = QStringLiteral("checking");
    read(Step::Active);
    emit changed();
}

void FogHubRentalTerms::checkStartStatus()
{
    beginCheck(true);
}

void FogHubRentalTerms::cancelStartCheck()
{
    if (m_AccessState == "checking") {
        abortReply();
        clearAccess();
        emit changed();
        return;
    }
    if (activeAccessVerified()) {
        m_GrantExpiry = QDeadlineTimer(0);
        emit changed();
        return;
    }
    if (m_StartState != "checking" || m_Recovering) return;
    abortReply();
    m_Pin.clear();
    m_StillBound = {};
    m_StartState = QStringLiteral("idle");
    m_StartError.clear();
    emit changed();
}

void FogHubRentalTerms::beginCheck(bool userRequested)
{
    if (m_Reply || !m_Account || m_Account->state() != "signedIn" ||
            (m_StartState != "uncertain" && m_StartState != "active")) return;
    if ((m_Game <= 0 && m_SessionId <= 0) || (m_Attempt.isEmpty() && m_SessionId <= 0)) {
        m_StartState = QStringLiteral("uncertain");
        m_StartError = QStringLiteral("invalid");
        emit changed();
        return;
    }
    m_Recovering = true;
    m_UserCheck = userRequested;
    m_StartState = QStringLiteral("checking");
    m_StartError.clear();
    read(m_SessionId ? Step::KnownSession : Step::Active);
    emit changed();
}

void FogHubRentalTerms::read(Step step)
{
    using Endpoint = FogHubAccount::ReadEndpoint;
    QUrlQuery query;
    auto endpoint = Endpoint::RentalTerms;
    if (step == Step::Active || step == Step::Discover || step == Step::ClosedCount) {
        const bool active = step != Step::ClosedCount;
        endpoint = Endpoint::Sessions;
        query.addQueryItem("pc_id", QString::number(m_Pc));
        if (!active) query.addQueryItem("game_id", QString::number(m_Game));
        query.addQueryItem("status", active ? "1" : "2");
        query.addQueryItem("per-page", active ? "2" : "1");
        query.addQueryItem("fields", "id,pc_id,game_id,status");
    } else if (step == Step::KnownSession || step == Step::VerifyAccess) {
        endpoint = Endpoint::Session;
        query.addQueryItem("id", QString::number(m_SessionId));
        query.addQueryItem("fields", "id,pc_id,game_id,status");
    } else if (step == Step::AccessReport || step == Step::VoiceReport) {
        endpoint = Endpoint::RentalStatus;
        query.addQueryItem("id", QString::number(m_Pc));
        if (m_ResumedSession) query.addQueryItem("withResume", "1");
    } else {
        if (step == Step::Quote) m_State = QStringLiteral("loading");
        query.addQueryItem("id", QString::number(m_Pc));
        const int game = step == Step::Quote ? m_RequestedGame : m_Game;
        if (game > 0) query.addQueryItem("gameId", QString::number(game));
        const bool repeat = step == Step::Quote ? m_PreferResume : step == Step::AccessAddress || resume();
        query.addQueryItem("resume", repeat ? "1" : "0");
    }
    watch(m_Account->getAuthenticated(endpoint, query), step);
}

void FogHubRentalTerms::watch(QNetworkReply* reply, Step step)
{
    m_Reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply, step]() { complete(reply, step); });
}

void FogHubRentalTerms::complete(QNetworkReply* reply, Step step)
{
    if (reply != m_Reply) return;
    m_Reply.clear();
    reply->deleteLater();
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const bool success = status >= 200 && status < 300;
    const bool validTransport = success && reply->error() == QNetworkReply::NoError;
    const auto body = validTransport ? QJsonDocument::fromJson(reply->readAll()).object() : QJsonObject();
    if (step == Step::Submit) submitted(status, validTransport, body);
    else if (status == 401) { m_Account->expireSession(); return; }
    else if (step == Step::VoiceReport) {
        const auto row = body.value("session").toObject();
        const auto game = sessionGame(row);
        if (validTransport && body.value("result").toString() == "success" && activePcId() &&
                integer(body.value("pc").toObject().value("id")).toLongLong() == m_Pc &&
                sessionNumber(row, m_Pc, 0) == m_SessionId && game >= 0 && (!game || !m_Game || m_Game == game) &&
                (!row.contains("status") || integer(row.value("status")).toLongLong() == 1))
            m_VoiceEndpoint = voiceEndpoint(body);
        return;
    }
    else if (step == Step::AccessAddress && !validTransport &&
             (status == 0 || status == 409 || (status >= 500 && status < 600))) {
        // The authorized report identified this user's exact active rental.
        // Reconfirm the session before permitting only its saved local binding.
        m_BindingOnly = true;
        read(Step::VerifyAccess);
    }
    else if (!validTransport) {
#ifdef FOGHUB_REPORTS
        if (m_OpenRequested && (step == Step::AccessReport || step == Step::AccessAddress || step == Step::VerifyAccess))
            FogReport::Failure::access(status, reply->property("fogHubTimedOut").toBool() ?
                QNetworkReply::TimeoutError : reply->error(), reply->errorString()).send(FogReport::Stage::Access);
#endif
        fail(step, success ? QStringLiteral("network") : httpError(status));
    }
    else {
#ifdef FOGHUB_REPORTS
        if (m_OpenRequested && body.isEmpty() &&
                (step == Step::AccessReport || step == Step::AccessAddress || step == Step::VerifyAccess))
            FogReport::Failure(FogReport::Reason::Malformed, status).send(FogReport::Stage::Access);
#endif
        receive(step, body);
    }
    emit changed();
}

void FogHubRentalTerms::fail(Step step, const QString& error)
{
    m_Pin.clear();
    m_StillBound = {};
    if (step == Step::AccessReport || step == Step::AccessAddress || step == Step::VerifyAccess) {
        denyAccess(error);
        return;
    }
    if (step == Step::Discover || step == Step::Quote || step == Step::VerifyQuote) {
        clearQuote();
        m_State = error;
    }
    if (step != Step::Quote && step != Step::Discover) {
        m_StartError = error;
        m_StartState = m_Recovering && !m_ExpectedSession ? QStringLiteral("uncertain") : QStringLiteral("error");
        if (m_ExpectedSession) m_State = error;
    }
}

void FogHubRentalTerms::receive(Step step, const QJsonObject& body)
{
    if (step == Step::AccessReport || step == Step::AccessAddress || step == Step::VerifyAccess) {
        receiveAccess(step, body);
        return;
    }
    if (step == Step::Quote) {
        accept(body, m_Pc, m_RequestedGame);
        return;
    }
    if (step == Step::KnownSession) {
        const auto row = body.value("session").toObject();
        const auto status = integer(row.value("status")).toLongLong();
        if (body.value("result").toString() != "success" || sessionNumber(row, m_Pc, 0) != m_SessionId ||
                sessionGame(row) < 0 || (status != 1 && status != 2)) {
            fail(step, m_ExpectedSession ? QStringLiteral("changed") : QStringLiteral("invalid"));
            return;
        }
        m_Game = sessionGame(row);
        if (status == 1) { activate(m_SessionId); return; }
        if (m_ExpectedSession) { fail(step, QStringLiteral("closed")); return; }
    } else if (step == Step::Discover || step == Step::Active || step == Step::ClosedCount) {
        qint64 count = 0, id = 0;
        if (!readSessionCount(body, step != Step::ClosedCount, m_Pc, m_Game, count, id)) {
            fail(step, QStringLiteral("invalid"));
            return;
        }
        if (step != Step::ClosedCount) {
            if (!id) { read(step == Step::Discover ? Step::Quote : Step::ClosedCount); return; }
            const auto row = body.value("items").toArray().first().toObject();
            if (sessionGame(row) < 0) { fail(step, QStringLiteral("invalid")); return; }
            m_Game = sessionGame(row);
            activate(id);
            return;
        }
        if (!m_Recovering) {
            m_ClosedBefore = count;
            read(Step::VerifyQuote);
            return;
        }
        // An empty active list alone is also possible while the POST is in flight.
        const bool quiet = m_UserCheck && m_CreatedAt > 0 &&
                m_CreatedAt <= QDateTime::currentMSecsSinceEpoch() - 60000 && count == m_ClosedBefore;
        if (m_ClosedBefore < 0 || (count <= m_ClosedBefore && !quiet)) {
            m_StartState = QStringLiteral("uncertain");
            return;
        }
    } else if (step == Step::VerifyQuote) {
        const auto previous = m_Quote;
        auto binding = std::move(m_StillBound);
        accept(body, m_Pc, m_Game);
        if (m_State != "ready" || m_Quote.isEmpty()) {
            m_Pin.clear();
            m_StartState = QStringLiteral("error");
            if (m_StartError.isEmpty()) m_StartError = m_State;
            return;
        }
        if (previous != m_Quote) {
            m_Pin.clear();
            m_StartState = QStringLiteral("changed");
            return;
        }
        if (resume() && (!binding || !binding())) {
            m_StartState = QStringLiteral("error");
            m_StartError = QStringLiteral("binding");
            return;
        }
        const QString attempt = QUuid::createUuid().toString();
        m_CreatedAt = QDateTime::currentMSecsSinceEpoch();
        const QVariantMap guard{{"attempt", attempt}, {"game", m_Game}, {"closed", m_ClosedBefore},
                                {"created", m_CreatedAt}, {"rate", m_Price}, {"initialBalance", m_Balance},
                                {"bonusMinutes", useBonus() ? qMax(0, m_Bonus) : 0}};
        if (!replaceGuard(guardKey(), {}, guard)) {
            m_Pin.clear();
            const auto record = QSettings().value(guardKey());
            if (record.isValid()) restoreGuard(record.toMap());
            else fail(step, QStringLiteral("service"));
            return;
        }
        m_Attempt = attempt;
        m_StartState = QStringLiteral("starting");
        auto* reply = m_Account->postRental(m_Pc, m_Quote, m_Pin);
        m_Pin.clear();
        watch(reply, Step::Submit);
        return;
    } else { return; }

    // The exact session closed, a new completed rental appeared, or the user
    // explicitly rechecked after the provider's submission window went quiet.
    if (!m_Attempt.isEmpty() && !replaceGuard(guardKey(), m_Attempt, {})) {
        fail(step, QStringLiteral("service"));
        return;
    }
    const int pc = m_Pc, game = m_RequestedGame;
    load(pc, game, m_PreferResume);
}

void FogHubRentalTerms::activate(qint64 id)
{
    m_Pin.clear();
    m_StillBound = {};
    m_SessionId = id;
    m_StartState = QStringLiteral("active");
    m_StartError.clear();
    if (!m_StartedHere) clearQuote();
    if (!m_Attempt.isEmpty()) {
        // Preserve the original tariff and selected bonus across reconnects.
        auto record = QSettings().value(guardKey()).toMap();
        record.insert("resume", m_ResumedSession);
        record.insert("session", id);
        record.insert("resumeAfter", m_ResumeAfter);
        replaceGuard(guardKey(), m_Attempt, record);
    }
    if (m_StartedHere && m_ResumedSession) {
        // The fresh quote and exact receipt already identify this rental. The
        // host may be restarting. Opening it still requires new authorized GETs.
        clearAccess();
        m_ActiveAddress = pairingAddress();
        m_AccessState = QStringLiteral("ready");
    } else beginAccess(false);
}

void FogHubRentalTerms::submitted(int status, bool validTransport, const QJsonObject& body)
{
    if (status == 400 || status == 401 || status == 403 || status == 404 || status == 429) {
        replaceGuard(guardKey(), m_Attempt, {});
        m_Attempt.clear();
        if (status == 401) { m_Account->expireSession(); return; }
        m_StartError = status == 400 ? (resume() ? QStringLiteral("binding") : QStringLiteral("pin")) : httpError(status);
        m_StartState = QStringLiteral("error");
        return;
    }
    const auto row = body.value("session").toObject();
    const qint64 id = sessionNumber(row, m_Pc, 0);
    const int game = sessionGame(row);
    if (validTransport && id && game >= 0 && (!game || game == m_Game) && body.value("result").toString() == "success" &&
            body.value("with_resume") == QJsonValue(resume()) &&
            integer(body.value("pc").toObject().value("id")).toLongLong() == m_Pc &&
            (!row.contains("status") || integer(row.value("status")).toLongLong() == 1) &&
            (!row.contains("insecure") || !m_Quote.contains("insecure") || row.value("insecure") == QJsonValue(insecure())) &&
            (!row.contains("use_bonus") || !m_Quote.contains("use_bonus") || row.value("use_bonus") == QJsonValue(useBonus()))) {
        m_VoiceEndpoint = voiceEndpoint(body);
        m_StartedHere = true;
        m_ResumedSession = resume();
        if (m_ResumedSession) m_ResumeAfter = QDateTime::currentMSecsSinceEpoch() + 25000;
        activate(id);
        return;
    }
    m_Recovering = true;
    m_StartState = QStringLiteral("uncertain");
}

QJsonObject FogHubRentalTerms::takeVoiceEndpoint()
{
    return activePcId() ? std::exchange(m_VoiceEndpoint, QJsonObject()) : QJsonObject();
}

void FogHubRentalTerms::refreshVoiceEndpoint()
{
    if (!m_Reply && activePcId() && m_SessionId > 0) read(Step::VoiceReport);
}

void FogHubRentalTerms::accept(const QJsonObject& body, int pcId, int gameId)
{
    clearQuote();
    m_StartError.clear();
    m_State = QStringLiteral("invalid");
    const auto pc = body.value("pc").toObject();
    const auto selectedGame = integer(body.value("game_id")).toLongLong();
    QVariantMap game;
    if (body.value("result").toString() != "success" || integer(pc.value("id")).toLongLong() != pcId ||
            (gameId > 0 && selectedGame != gameId) || !readGameInfo(body, selectedGame, game)) return;
    const auto rawStatus = pc.value("status");
    const auto status = integer(rawStatus);
    if (!rawStatus.isNull() && !rawStatus.isUndefined() && (!status.isValid() || status.toLongLong() < 0)) return;
    const auto price = integer(body.value("price"));
    const auto balance = integer(body.value("balance"));
    if (!price.isValid() || price.toLongLong() < 0 || !balance.isValid()) return;
    const auto rawBonus = body.value("bonus_minutes");
    if (!rawBonus.isUndefined() && !rawBonus.isNull()) {
        const auto bonus = integer(rawBonus);
        if (!bonus.isValid() || bonus.toLongLong() < 0 ||
                bonus.toLongLong() > (std::numeric_limits<int>::max)()) return;
        m_Bonus = bonus.toInt();
    }
    m_PcName = pc.value("name").toString().trimmed();
    m_PcInfo = pcInfoFrom(pc);
    m_GameInfo = game;
    if (m_RequestedGame > 0) m_GameInfo.insert("id", m_RequestedGame);
    m_Price = price.toLongLong();
    m_Balance = balance.toLongLong();
    m_Minutes = affordableMinutes(m_Balance, m_Price);
    m_State = status.toLongLong() == 5 ? QStringLiteral("busy") : QStringLiteral("ready");
    if (m_State != "ready") return;
    const auto address = checkedAddress(body.value("url_moonlight").toString());
    const auto repeat = body.value("resume"), pin = body.value("requires_pin");
    m_StartError = QStringLiteral("unsupported");
    if (status.toLongLong() != 1 || selectedGame < 1 || selectedGame > (std::numeric_limits<int>::max)() || address.isEmpty() ||
            !repeat.isBool() || !pin.isBool() || repeat == pin || (repeat.toBool() && !m_PreferResume) ||
            m_Bonus < 0) return;
    for (const auto* key : {"insecure", "allow_insecure", "use_bonus"}) {
        if (body.contains(key) && !body.value(key).isBool()) return;
    }
    if (body.value("insecure").toBool() && !body.value("allow_insecure").toBool()) {
        m_StartError = QStringLiteral("insecure");
        return;
    }
    m_StartError.clear();
    m_Game = int(selectedGame);
    for (const auto* key : {"game_id", "price", "balance", "bonus_minutes", "requires_pin", "resume",
                            "use_bonus", "allow_insecure", "insecure"}) {
        if (body.contains(key)) m_Quote.insert(key, body.value(key));
    }
    if (!m_Bonus && (m_BonusChoice >= 0 || body.value("use_bonus").toBool())) m_BonusChoice = 0;
    if (m_BonusChoice >= 0) m_Quote.insert("use_bonus", bool(m_BonusChoice));
    m_Quote.insert("url_moonlight", address);
    m_Quote.insert("pc_name", m_PcName);
    if (!m_GameInfo.isEmpty()) m_Quote.insert("game", QJsonObject::fromVariantMap(m_GameInfo));
}
