#include "foghubrentalpairing.h"
#include "computermanager.h"

#include <QHostAddress>
#include <QCryptographicHash>
#include <QNetworkAccessManager>
#include <QSet>
#include <QSettings>
#include <QSslConfiguration>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <algorithm>

namespace {
NvAddress quotedAddress(const QString& authority)
{
    const QUrl url(QStringLiteral("http://") + authority, QUrl::StrictMode);
    if (!url.isValid() || url.host().isEmpty() || url.port() <= 0 || url.port() > 65535 || !url.userInfo().isEmpty() ||
            !url.path().isEmpty() || url.hasQuery() || url.hasFragment() || authority.contains('@')) {
        return {};
    }
    return NvAddress(url.host(), static_cast<quint16>(url.port()));
}

bool sameAddress(const NvAddress& left, const NvAddress& right)
{
    if (left.port() != right.port()) return false;
    if (left.address().compare(right.address(), Qt::CaseInsensitive) == 0) return true;
    const QHostAddress ip(left.address());
    const QHostAddress other(right.address());
    return !ip.isNull() && ip == other && ip.scopeId() == other.scopeId();
}

QString bindingKey(qint64 owner, int pcId)
{
    return QStringLiteral("foghub/pairedHosts/%1/%2").arg(owner).arg(pcId);
}

QString ownerKey(int pcId)
{
    return QStringLiteral("foghub/pairedHostOwners/%1").arg(pcId);
}

bool matchesIdentity(const QVariantMap& binding, const QString& uuid, const QByteArray& fingerprint)
{
    return binding.value("uuid").toString() == uuid && binding.value("sha256").toByteArray() == fingerprint;
}

QSet<int> registeredPcs(const QString& uuid, const QSslCertificate& cert)
{
    QSet<int> pcs;
    if (uuid.isEmpty() || cert.isNull()) return pcs;
    const auto fingerprint = cert.digest(QCryptographicHash::Sha256);
    QSettings settings;
    settings.beginGroup(QStringLiteral("foghub/pairedHosts"));
    for (const auto& owner : settings.childGroups()) {
        if (owner.toLongLong() <= 0) continue;
        settings.beginGroup(owner);
        for (const auto& key : settings.childKeys()) {
            const auto pcId = key.toInt();
            if (pcId > 0 && matchesIdentity(settings.value(key).toMap(), uuid, fingerprint)) pcs.insert(pcId);
        }
        settings.endGroup();
    }
    return pcs;
}

struct SavedHost {
    NvAddress address;
    QString uuid;
    QSslCertificate cert;
    quint16 httpsPort = 0;
    bool trueUid = true;
};

void saveBinding(qint64 owner, int pcId, qint64 sessionId, const SavedHost& host)
{
    const QVariantMap binding = {
        {QStringLiteral("uuid"), host.uuid},
        {QStringLiteral("sha256"), host.cert.digest(QCryptographicHash::Sha256)},
        {QStringLiteral("address"), host.address.toString()},
        {QStringLiteral("httpsPort"), host.httpsPort},
        {QStringLiteral("session"), sessionId}
    };
    QSettings settings;
    settings.setValue(bindingKey(owner, pcId), binding);
    settings.setValue(ownerKey(pcId), owner);
}

// The same endpoint may have been used by more than one saved computer.
// Prefer the account's proven identity. Without one, require a unique native pair.
NvComputer* findHost(ComputerManager* manager, const NvAddress& address, const QVariant& record, SavedHost& result)
{
    if (!manager || address.isNull()) return nullptr;
    const auto binding = record.toMap();
    const auto hosts = manager->getComputers();
    NvComputer* found = nullptr;
    for (auto* host : hosts) {
        const auto addresses = host->uniqueAddresses();
        if (std::none_of(addresses.cbegin(), addresses.cend(), [&](const NvAddress& endpoint) {
            return sameAddress(endpoint, address);
        })) continue;
        QReadLocker lock(&host->lock);
        if (host->uuid.isEmpty() || host->serverCert.isNull()) continue;
        if (record.isValid() && !matchesIdentity(binding, host->uuid, host->serverCert.digest(QCryptographicHash::Sha256))) continue;
        if (found) return nullptr;
        found = host;
        quint16 port = 0;
        if (sameAddress(host->activeAddress, address)) port = host->activeHttpsPort;
        if (!port && sameAddress(quotedAddress(binding.value("address").toString()), address)) {
            const auto savedPort = binding.value("httpsPort").toUInt();
            if (savedPort <= 65535) port = static_cast<quint16>(savedPort);
        }
        if (!port) port = host->activeHttpsPort;
        result = {address, host->uuid, host->serverCert, port, !host->isNvidiaServerSoftware};
        if (!result.httpsPort) result.httpsPort = DEFAULT_HTTPS_PORT;
    }
    return found;
}

NvComputer* savedHost(ComputerManager* manager, FogHubRentalTerms* terms, SavedHost& result)
{
    if (!terms || terms->activeOwnerId() <= 0 || terms->activePcId() <= 0 || terms->sessionId() <= 0) return nullptr;
    const auto record = QSettings().value(bindingKey(terms->activeOwnerId(), terms->activePcId()));
    QString authority = terms->activeAddress();
    if (terms->activeBindingOnly()) {
        const auto binding = record.toMap();
        if (!authority.isEmpty() || !record.isValid() ||
                (binding.contains("session") && binding.value("session").toLongLong() != terms->sessionId())) return nullptr;
        authority = binding.value("address").toString();
    }
    return findHost(manager, quotedAddress(authority), record, result);
}

bool repeatHost(ComputerManager* manager, qint64 owner, int pcId, const QString& authority, SavedHost& result)
{
    if (!manager || owner <= 0 || pcId <= 0) return false;
    QSettings settings;
    const auto record = settings.value(bindingKey(owner, pcId));
    if (!record.isValid()) return false;
    const auto lastOwner = settings.value(ownerKey(pcId));
    if (lastOwner.isValid()) {
        if (lastOwner.toLongLong() != owner) return false;
    } else {
        // Older profiles only recorded owner/PC pairs. Multiple owners leave the current one unknown.
        settings.beginGroup(QStringLiteral("foghub/pairedHosts"));
        for (const auto& group : settings.childGroups()) {
            if (group.toLongLong() != owner && settings.contains(group + '/' + QString::number(pcId))) return false;
        }
    }
    const auto address = quotedAddress(record.toMap().value("address").toString());
    if (!authority.isEmpty() && !sameAddress(address, quotedAddress(authority))) return false;
    if (!findHost(manager, address, record, result)) return false;
    // One saved Moonlight identity must identify a single FogHub PC.
    return registeredPcs(result.uuid, result.cert).size() == 1;
}
}

// NvHTTP::getServerInfo can retry over HTTP. Use its HTTPS-only request directly,
// deny redirects, and require the leaf pin even when Qt trusts the issuing CA.
class FogHubHostCheck : public QObject, public QRunnable
{
    Q_OBJECT
public:
    FogHubHostCheck(const SavedHost& host, const QSharedPointer<QAtomicInt>& stop)
        : m_Host(host), m_Stop(stop) {}
    void run() override
    {
        if (m_Stop->loadAcquire()) return;
        QNetworkAccessManager network;
        network.setRedirectPolicy(QNetworkRequest::ManualRedirectPolicy);
        NvHTTP http(m_Host.address, m_Host.httpsPort, m_Host.cert, m_Host.trueUid, &network);
        bool pinned = false;
#ifdef FOGHUB_REPORTS
        bool mismatch = false;
#endif
        bool responseOk = false;
        connect(&network, &QNetworkAccessManager::encrypted, &network, [&](QNetworkReply* reply) {
            pinned = reply->sslConfiguration().peerCertificate() == m_Host.cert;
#ifdef FOGHUB_REPORTS
            mismatch = !pinned;
#endif
            if (!pinned || m_Stop->loadAcquire()) reply->abort();
        });
        connect(&network, &QNetworkAccessManager::finished, &network, [&](QNetworkReply* reply) {
            responseOk = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
        });
        QString verified;
        try {
            const auto xml = http.openConnectionToString(http.m_BaseUrlHttps, "serverinfo", QString(), 6000, NvHTTP::NVLL_NONE);
            NvHTTP::verifyResponseStatus(xml);
            if (pinned && responseOk && NvHTTP::getXmlString(xml, "uniqueid") == m_Host.uuid &&
                    NvHTTP::getXmlString(xml, "PairStatus") == "1") verified = xml;
        } catch (const QtNetworkReplyException& e) {
#ifdef FOGHUB_REPORTS
            *diagnostic = e.diagnostic;
#endif
        } catch (const GfeHttpResponseException& e) {
#ifdef FOGHUB_REPORTS
            *diagnostic = e.diagnostic;
#endif
        }
#ifdef FOGHUB_REPORTS
        if (mismatch) *diagnostic = {FogReport::Reason::Certificate};
        else if (verified.isEmpty() && diagnostic->reason == FogReport::Reason::Ignore)
            *diagnostic = {FogReport::Reason::Identity};
#endif
        emit checked(verified);
    }
signals:
    void checked(QString verifiedXml);
#ifdef FOGHUB_REPORTS
public:
    const QSharedPointer<FogReport::Failure> diagnostic = QSharedPointer<FogReport::Failure>::create();
#endif
private:
    const SavedHost m_Host;
    const QSharedPointer<QAtomicInt> m_Stop;
};

// ComputerManager owns the asynchronous pairing and saves the certificate. Keep the PIN
// with that operation so returning to the same rental does not start another handshake.
class FogHubPairingAttempt : public QObject
{
    Q_OBJECT
public:
    FogHubPairingAttempt(ComputerManager* manager, const NvAddress& address, qint64 owner, int pcId)
        : QObject(manager), address(address), owner(owner), pcId(pcId), manager(manager) {}

    void start(QObject* computerList)
    {
        SavedHost old;
        if (repeatHost(manager, owner, pcId, {}, old)) {
            auto* previous = findHost(manager, old.address, QSettings().value(bindingKey(owner, pcId)), old);
            bool removed = false;
            if (!previous || !computerList || !QMetaObject::invokeMethod(computerList, "forgetFogHubHost", Qt::DirectConnection,
                    Q_RETURN_ARG(bool, removed), Q_ARG(QString, old.uuid), Q_ARG(QSslCertificate, old.cert)) || !removed) {
                finish(QStringLiteral("failed"));
                return;
            }
            waitForRemoval(previous, QDeadlineTimer(10000));
        } else discover();
    }

    void waitForRemoval(NvComputer* previous, QDeadlineTimer deadline)
    {
        if (state != "searching" || !observers) return;
        if (manager->getComputers().contains(previous)) {
            if (deadline.hasExpired()) finish(QStringLiteral("failed"));
            else QTimer::singleShot(100, this, [this, previous, deadline] { waitForRemoval(previous, deadline); });
            return;
        }
        discover();
    }

    void discover()
    {
#ifdef FOGHUB_REPORTS
        connect(manager, &ComputerManager::discoveryDiagnostic, this, [this](const NvAddress& endpoint, FogReport::Failure error) {
            if (state == "searching" && sameAddress(address, endpoint)) discoveryError = error;
        });
        connect(manager, &ComputerManager::pairingDiagnostic, this, [this](NvComputer* host, FogReport::Failure error) {
            if (state == "pin" && host == target) pairingError = error;
        });
#endif
        connect(manager, &ComputerManager::computerStateChanged, this, &FogHubPairingAttempt::consider);
        connect(manager, &ComputerManager::pairingCompleted, this, [this](NvComputer* computer, const QString& error) {
            if (state != "pin" || computer != target) return;
            bool paired = false;
            if (error.isEmpty() && manager->getComputers().contains(computer)) {
                QReadLocker lock(&computer->lock);
                paired = computer->uuid == uuid && !computer->serverCert.isNull() &&
                         sameAddress(computer->activeAddress, address);
                if (paired) pairedHost = {address, uuid, computer->serverCert, computer->activeHttpsPort,
                                          !computer->isNvidiaServerSoftware};
            }
            if (paired && authorizedSession > 0) saveBinding(owner, pcId, authorizedSession, pairedHost);
            finish(paired ? QStringLiteral("paired") : QStringLiteral("failed"));
        });

        const auto hosts = manager->getComputers();
        // A saved host can be offline or currently using a different address.
        // Its personal pairing must not be overwritten when this endpoint appears again.
        for (NvComputer* host : hosts) {
            const auto addresses = host->uniqueAddresses();
            QReadLocker lock(&host->lock);
            if (host->serverCert.isNull()) continue;
            for (const NvAddress& endpoint : addresses) {
                if (sameAddress(endpoint, address)) {
                    lock.unlock();
                    finish(QStringLiteral("known"));
                    return;
                }
            }
        }
        for (NvComputer* host : hosts) {
            consider(host);
            if (state != "searching") return;
        }
        // The global add-completed signal has no host identity. Only accept the
        // matching computerStateChanged event, or let discovery time out.
        QTimer::singleShot(10000, this, [this] {
            if (state != "searching") return;
#ifdef FOGHUB_REPORTS
            if (observers) {
                if (discoveryError.reason == FogReport::Reason::Ignore) discoveryError = {FogReport::Reason::Timeout};
                discoveryError.send(FogReport::Stage::Discovery);
            }
#endif
            finish(QStringLiteral("failed"));
        });
        manager->addNewHost(address, false);
    }

    bool matches(FogHubRentalTerms* terms) const
    {
        return terms && terms->pairingOwnerId() == owner && terms->pairingPcId() == pcId &&
               sameAddress(address, quotedAddress(terms->pairingAddress()));
    }

    void submit(FogHubRentalTerms* terms, const QString& code)
    {
        stopWatchingReceipt();
        receipt = terms;
        connect(terms, &FogHubRentalTerms::changed, this, [this] {
            if (matches(receipt) && receipt->startedHere() && receipt->sessionId() > 0) {
                authorizedSession = receipt->sessionId();
                if (state == "paired") saveBinding(owner, pcId, authorizedSession, pairedHost);
#ifdef FOGHUB_REPORTS
                if (state == "failed" && observers) pairingError.send(FogReport::Stage::Pairing);
#endif
            } else if (matches(receipt) && (receipt->startState() == "checking" || receipt->startState() == "starting")) {
                return;
            }
            stopWatchingReceipt();
            if (!observers && state != "pin") deleteLater();
        });
        connect(terms, &QObject::destroyed, this, [this] {
            receipt.clear();
            if (!observers && state != "pin") deleteLater();
        });
        terms->confirmStart(code);
    }

    void release()
    {
        if (--observers == 0 && state != "pin" && !(state == "paired" && receipt)) {
            // A navigation away during discovery cannot start a background handshake.
            disconnect(manager, nullptr, this, nullptr);
            state = QStringLiteral("retired");
            deleteLater();
        }
    }

    const NvAddress address;
    const qint64 owner;
    const int pcId;
    int observers = 0;
    QString state = QStringLiteral("searching");
    QString pin;

signals:
    void changed();

private:
    void consider(NvComputer* computer)
    {
        if (state != "searching") return;
        {
            QReadLocker lock(&computer->lock);
            if (!sameAddress(computer->activeAddress, address) || computer->state != NvComputer::CS_ONLINE)
                return;
            if (computer->uuid.isEmpty()) return;
            if (!computer->serverCert.isNull() || computer->pairState == NvComputer::PS_PAIRED) {
                lock.unlock();
                // A local pairing is not proof of a FogHub account-to-PC binding.
                finish(QStringLiteral("known"));
                return;
            }
            uuid = computer->uuid;
        }
        target = computer;
        pin = manager->generatePinString();
        state = QStringLiteral("pin");
        manager->pairHost(computer, pin);
        emit changed();
    }

    void finish(const QString& result)
    {
        disconnect(manager, nullptr, this, nullptr);
        state = result;
#ifdef FOGHUB_REPORTS
        if (state == "failed" && authorizedSession && observers) pairingError.send(FogReport::Stage::Pairing);
#endif
        pin.clear();
        emit changed();
        if (!observers && !(state == "paired" && receipt)) deleteLater();
    }

    void stopWatchingReceipt()
    {
        if (receipt) disconnect(receipt, nullptr, this, nullptr);
        receipt.clear();
    }

    ComputerManager* const manager;
    NvComputer* target = nullptr;
    QString uuid;
    SavedHost pairedHost;
    QPointer<FogHubRentalTerms> receipt;
    qint64 authorizedSession = 0;
#ifdef FOGHUB_REPORTS
    FogReport::Failure discoveryError;
    FogReport::Failure pairingError;
#endif
};

FogHubRentalPairing::~FogHubRentalPairing()
{
    detach();
}

bool FogHubRentalPairing::isSavedCloudHost(const QString& uuid, const QSslCertificate& cert)
{
    return !registeredPcs(uuid, cert).isEmpty();
}

int FogHubRentalPairing::savedCloudPcId(const QString& uuid, const QSslCertificate& cert)
{
    const auto ids = registeredPcs(uuid, cert);
    return ids.size() == 1 ? *ids.constBegin() : 0;
}

bool FogHubRentalPairing::hasRepeatBinding(QObject* object, FogHubRentalTerms* terms, int pcId)
{
    m_RepeatHint.terms.clear();
    SavedHost host;
    if (!terms || !repeatHost(qobject_cast<ComputerManager*>(object), terms->signedInOwnerId(), pcId, {}, host)) return false;
    m_RepeatHint = {terms, terms->signedInOwnerId(), pcId, host.uuid, host.cert};
    return true;
}

void FogHubRentalPairing::startRepeat(ComputerManager* computerManager, FogHubRentalTerms* terms)
{
    const QPointer<ComputerManager> manager = computerManager;
    const QPointer<FogHubRentalTerms> quote = terms;
    const auto approved = quote->approvalQuote();
    const auto owner = quote->pairingOwnerId();
    const auto pcId = quote->pairingPcId();
    const auto authority = quote->pairingAddress();
    SavedHost expected;
    if (m_RepeatHint.terms != terms || m_RepeatHint.owner != owner || m_RepeatHint.pcId != pcId ||
            !repeatHost(manager, owner, pcId, authority, expected) ||
            m_RepeatHint.uuid != expected.uuid || m_RepeatHint.cert != expected.cert) {
        setState(QStringLiteral("pairChanged"));
        return;
    }

    // FogHub can suspend Sunshine's paired identity between rentals. Read only the
    // local pair before buying. openForActive later checks the restored identity over pinned TLS.
    const auto bound = [=] {
        SavedHost current;
        return quote && quote->signedInOwnerId() == owner && quote->pairingOwnerId() == owner &&
               quote->pairingPcId() == pcId && quote->approvalQuote() == approved &&
               repeatHost(manager, owner, pcId, authority, current) &&
               current.uuid == expected.uuid && current.cert == expected.cert;
    };
    const QPointer<FogHubRentalPairing> self = this;
    const auto generation = m_Generation;
    const auto consent = [=] {
        return self && self->m_Generation == generation && bound();
    };
    m_Terms = terms;
    connect(terms, &QObject::destroyed, this, &FogHubRentalPairing::reset);
    setState(QStringLiteral("submitted"));
    if (!consent()) {
        if (self && self->m_Generation == generation) setState(QStringLiteral("pairChanged"));
        return;
    }

    // A confirmed new session replaces the previous session number even when the
    // page was left after the POST. A session discovered during preflight cannot do this.
    const QPointer<QObject> receipt = new QObject(terms);
    const auto recordReceipt = [=] {
        if (!receipt || !quote) return;
        if (quote->startState() == "checking" || quote->startState() == "starting") return;
        if (quote->startedHere() && quote->sessionId() > 0 && bound())
            saveBinding(owner, pcId, quote->sessionId(), expected);
        QObject::disconnect(quote, nullptr, receipt, nullptr);
        receipt->deleteLater();
    };
    connect(terms, &FogHubRentalTerms::changed, receipt, recordReceipt);
    terms->confirmResume(consent);
    if (quote && quote->startState() == "idle") recordReceipt();
}

void FogHubRentalPairing::startForTerms(QObject* object, FogHubRentalTerms* terms, QObject* computerList)
{
    auto* manager = qobject_cast<ComputerManager*>(object);
    if (!terms || !terms->canStart()) return;
    const NvAddress address = quotedAddress(terms->pairingAddress());
    if (!manager || address.isNull() || terms->pairingOwnerId() <= 0 || terms->pairingPcId() <= 0) {
        detach();
        setState(QStringLiteral("failed"));
        return;
    }
    if (m_Attempt && m_Terms == terms && m_Attempt->parent() == manager &&
            m_State == "searching" && m_Attempt->matches(terms) && m_Approval == terms->approvalQuote())
        return;
    detach();
    if (terms->resume()) {
        startRepeat(manager, terms);
        return;
    }
    const auto attempts = manager->findChildren<FogHubPairingAttempt*>(QString(), Qt::FindDirectChildrenOnly);
    for (auto* running : attempts) {
        if ((running->state != "searching" && running->state != "pin") ||
                !sameAddress(address, running->address)) continue;
        if (!running->matches(terms)) {
            setState(QStringLiteral("inUse"));
            return;
        }
        m_Attempt = running;
        break;
    }
    const bool fresh = !m_Attempt;
    if (fresh) m_Attempt = new FogHubPairingAttempt(manager, address, terms->pairingOwnerId(), terms->pairingPcId());
    m_Terms = terms;
    m_Approval = terms->approvalQuote();
    ++m_Attempt->observers;
    connect(m_Attempt, &FogHubPairingAttempt::changed, this, &FogHubRentalPairing::update);
    connect(m_Attempt, &QObject::destroyed, this, &FogHubRentalPairing::reset);
    connect(terms, &FogHubRentalTerms::changed, this, &FogHubRentalPairing::update);
    connect(terms, &QObject::destroyed, this, &FogHubRentalPairing::reset);
    auto* attached = m_Attempt.data();
    update();
    if (fresh && m_Attempt == attached) attached->start(computerList);
}

void FogHubRentalPairing::update()
{
    if (!m_Attempt || !m_Attempt->matches(m_Terms) || (!m_Approval.isEmpty() &&
            (!m_Terms->canStart() || m_Terms->approvalQuote() != m_Approval))) {
        reset();
        return;
    }
    if (m_Attempt->state == "pin") {
        if (m_Approval.isEmpty()) return;
        const auto approved = m_Approval;
        const auto code = m_Attempt->pin;
        const auto generation = m_Generation;
        m_Approval = {};
        setState(QStringLiteral("submitted"));
        // A state listener may have navigated away or invalidated this consent.
        if (generation == m_Generation && m_Terms && m_Terms->canStart() &&
                m_Terms->approvalQuote() == approved) m_Attempt->submit(m_Terms, code);
        return;
    }
    setState(m_Attempt->state);
}

void FogHubRentalPairing::detach()
{
    ++m_Generation;
    if (m_StopCheck) m_StopCheck->storeRelease(1);
    m_StopCheck.clear();
    m_Approval = {};
    if (m_Terms) disconnect(m_Terms, nullptr, this, nullptr);
    m_Terms.clear();
    if (m_Attempt) {
        disconnect(m_Attempt, nullptr, this, nullptr);
        m_Attempt->release();
        m_Attempt.clear();
    }
}

void FogHubRentalPairing::reset()
{
    detach();
    setState(QStringLiteral("idle"));
}

void FogHubRentalPairing::setState(const QString& state)
{
    if (state == m_State) return;
    m_State = state;
    emit changed();
}

bool FogHubRentalPairing::hasSavedHost(QObject* object, FogHubRentalTerms* terms)
{
    auto* manager = qobject_cast<ComputerManager*>(object);
    if (manager != m_WatchedManager) {
        if (m_WatchedManager) disconnect(m_WatchedManager, nullptr, this, nullptr);
        m_WatchedManager = manager;
        if (manager) {
            connect(manager, &ComputerManager::pairingCompleted, this, &FogHubRentalPairing::changed, Qt::QueuedConnection);
            connect(manager, &ComputerManager::computerStateChanged, this, &FogHubRentalPairing::changed, Qt::QueuedConnection);
        }
    }
    SavedHost host;
    return savedHost(manager, terms, host) != nullptr;
}

void FogHubRentalPairing::openForActive(QObject* object, FogHubRentalTerms* terms)
{
    if (m_State == "checkingHost" && m_Terms == terms) return;
    detach();
    const QPointer<ComputerManager> manager = qobject_cast<ComputerManager*>(object);
    SavedHost expected;
    if (!terms || !terms->activeAccessVerified() || !savedHost(manager, terms, expected)) {
        setState(QStringLiteral("hostUnavailable"));
        return;
    }
    const auto owner = terms->activeOwnerId();
    const auto pcId = terms->activePcId();
    const auto session = terms->sessionId();
    const auto authority = terms->activeAddress();
    const bool bindingOnly = terms->activeBindingOnly();
    const auto validAccess = [terms, owner, pcId, session, authority, bindingOnly] {
        return terms->activeAccessVerified() && terms->activeOwnerId() == owner &&
               terms->activePcId() == pcId && terms->sessionId() == session &&
               terms->activeAddress() == authority && terms->activeBindingOnly() == bindingOnly;
    };
    m_Terms = terms;
    connect(terms, &QObject::destroyed, this, &FogHubRentalPairing::reset);
    connect(terms, &FogHubRentalTerms::changed, this, [this, validAccess] {
        if (!validAccess()) reset();
    });
    const auto generation = m_Generation;
    setState(QStringLiteral("checkingHost"));
    if (generation != m_Generation) return;
    m_StopCheck.reset(new QAtomicInt(0));
    auto* check = new FogHubHostCheck(expected, m_StopCheck);
#ifdef FOGHUB_REPORTS
    const auto diagnostic = check->diagnostic;
#endif
    connect(check, &FogHubHostCheck::checked, this, [=](const QString& xml) {
        if (generation != m_Generation) return;
        if (!m_Terms || !validAccess()) {
            setState(QStringLiteral("hostUnavailable"));
            return;
        }
        SavedHost current;
        auto* selected = savedHost(manager, m_Terms, current);
        if (xml.isEmpty() || !selected || current.uuid != expected.uuid || current.cert != expected.cert ||
                current.httpsPort != expected.httpsPort) {
#ifdef FOGHUB_REPORTS
            if (xml.isEmpty()) diagnostic->send(FogReport::Stage::Access);
#endif
            setState(QStringLiteral("hostUnavailable"));
            return;
        }
        // Apply the same authenticated server information as Moonlight's normal host poll.
        // This also initializes the active address on a freshly loaded portable profile.
        NvHTTP http(expected.address, expected.httpsPort, expected.cert, expected.trueUid);
        NvComputer verified(http, xml);
        verified.activeHttpsPort = expected.httpsPort;
        const bool changed = selected->update(verified);
        saveBinding(owner, pcId, session, expected);
        QString name;
        {
            QReadLocker lock(&selected->lock);
            name = selected->name;
        }
        if (changed) manager->clientSideAttributeUpdated(selected);
        if (generation != m_Generation) return;
        setState(QStringLiteral("ready"));
        if (generation != m_Generation) return;
        if (!manager || !m_Terms || !validAccess()) {
            setState(QStringLiteral("hostUnavailable"));
            return;
        }
        // AppModel::initialize reads this sorted list at creation. Recompute the index
        // after any host rename and open synchronously from the signal.
        const int index = manager->getComputers().indexOf(selected);
        if (index >= 0) emit hostReady(index, name);
        else setState(QStringLiteral("hostUnavailable"));
    }, Qt::QueuedConnection);
    QThreadPool::globalInstance()->start(check);
}

#include "foghubrentalpairing.moc"
