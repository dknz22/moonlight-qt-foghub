#include "foghubrentalend.h"

#include <QJsonDocument>
#include <QNetworkReply>
#include <QUrlQuery>

namespace {
qint64 integer(const QJsonValue& value)
{
    if (!value.isDouble()) return -1;
    bool ok;
    const qint64 number = value.toVariant().toLongLong(&ok);
    return ok && QJsonValue(number) == value ? number : -1;
}

QString requestError(int status)
{
    switch (status) {
    case 0: return QStringLiteral("network");
    case 401: return QStringLiteral("session");
    case 403: return QStringLiteral("forbidden");
    case 404: return QStringLiteral("missing");
    case 429: return QStringLiteral("limited");
    default: return QStringLiteral("service");
    }
}
}

// Keep a dispatched close with the signed-in account. Both entry points can
// observe its result even when the page that confirmed it has been destroyed.
class FogHubEndAttempt : public QObject
{
    Q_OBJECT
public:
    FogHubEndAttempt(FogHubAccount* account, qint64 sessionId, int pcId)
        : QObject(account), session(sessionId), pc(pcId), m_Account(account), m_Owner(account->m_UserId)
    {
        connect(account, &FogHubAccount::stateChanged, this, [this] {
            if (!current()) {
                retired = true;
                abort();
                setState(QStringLiteral("error"), QStringLiteral("session"));
                deleteLater();
            }
        });
    }

    ~FogHubEndAttempt() override { abort(); }

    void attach() { ++m_Observers; }

    void prepare()
    {
        if (state == "error" && current() && !m_Reply) setState(QStringLiteral("ready"));
    }

    void detach(QObject* page)
    {
        --m_Observers;
        if (state == "checking" && m_Initiator == page) {
            abort();
            setState(QStringLiteral("ready"));
        }
        discardIfUnused();
    }

    void confirm(QObject* page)
    {
        if (!current() || state != "ready" || m_Reply) return;
        m_Initiator = page;
        m_Rejection.clear();
        read(Step::Preflight);
    }

    void check()
    {
        if (!current() || m_Reply || state == "closed") return;
        m_Rejection.clear();
        read(Step::Verify);
    }

    const qint64 session;
    const int pc;
    bool retired = false;
    QString state = QStringLiteral("ready");
    QString error;

signals:
    void changed();

private:
    enum class Step { Preflight, Submit, Verify };

    bool current() const
    {
        return !retired && m_Account && m_Account->state() == "signedIn" && m_Account->m_UserId == m_Owner;
    }

    void discardIfUnused()
    {
        if (!m_Observers && !m_Reply && state != "closed" && state != "uncertain") {
            retired = true;
            deleteLater();
        }
    }

    void abort()
    {
        m_Initiator.clear();
        auto* reply = m_Reply.data();
        if (!reply) return;
        m_Reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }

    void setState(const QString& next, const QString& reason = {})
    {
        state = next;
        error = reason;
        emit changed();
    }

    void read(Step step)
    {
        QUrlQuery query;
        query.addQueryItem("id", QString::number(session));
        query.addQueryItem("fields", "id,pc_id,status");
        watch(m_Account->getAuthenticated(FogHubAccount::ReadEndpoint::Session, query), step);
    }

    void watch(QNetworkReply* reply, Step step)
    {
        m_Reply = reply;
        connect(reply, &QNetworkReply::finished, this, [this, reply, step] { complete(reply, step); });
        setState(step == Step::Preflight ? QStringLiteral("checking") :
                 step == Step::Submit ? QStringLiteral("ending") : QStringLiteral("verifying"));
    }

    void complete(QNetworkReply* reply, Step step)
    {
        if (m_Reply != reply || !current()) return;
        m_Reply.clear();
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 401) { m_Account->expireSession(); return; }
        const bool ok = status >= 200 && status < 300 && reply->error() == QNetworkReply::NoError;
        const auto body = ok ? QJsonDocument::fromJson(reply->readAll()).object() : QJsonObject();
        const auto row = body.value("session").toObject();
        const auto id = integer(row.value("id"));
        const auto machine = integer(row.value("pc_id"));
        const auto rentalStatus = integer(row.value("status"));
        const bool exact = body.value("result").toString() == "success" && id == session && machine == pc;

        if (exact && rentalStatus == 2) {
            m_Initiator.clear();
            const bool alreadyClosed = !m_PossibleWrite;
            m_PossibleWrite = false;
            state = QStringLiteral("closed");
            error = alreadyClosed ? QStringLiteral("alreadyClosed") : QString();
            m_Account->reportRentalEnded(m_Owner, session, pc);
            emit changed();
        } else if (step == Step::Submit) {
            if (status == 403 || status == 404 || status == 429) {
                m_PossibleWrite = false;
                m_Rejection = requestError(status);
            }
            read(Step::Verify);
        } else if (exact && rentalStatus == 1) {
            if (step == Step::Preflight && m_Initiator) {
                m_Initiator.clear();
                m_PossibleWrite = true;
                watch(m_Account->postOnce(FogHubAccount::WriteEndpoint::EndRental, {{"id", session}}), Step::Submit);
            } else {
                m_PossibleWrite = false;
                setState(m_Rejection.isEmpty() ? QStringLiteral("ready") : QStringLiteral("error"),
                         m_Rejection.isEmpty() ? QStringLiteral("active") : m_Rejection);
            }
        } else {
            m_Initiator.clear();
            QString reason = QStringLiteral("invalid");
            if (!m_Rejection.isEmpty()) reason = m_Rejection;
            else if (!ok) reason = status >= 200 && status < 300 ? QStringLiteral("network") : requestError(status);
            else if (id > 0 && machine > 0 && (id != session || machine != pc)) reason = QStringLiteral("changed");
            setState(m_PossibleWrite ? QStringLiteral("uncertain") : QStringLiteral("error"), reason);
        }
        discardIfUnused();
    }

    QPointer<FogHubAccount> m_Account;
    const qint64 m_Owner;
    QPointer<QNetworkReply> m_Reply;
    QPointer<QObject> m_Initiator;
    int m_Observers = 0;
    bool m_PossibleWrite = false;
    QString m_Rejection;
};

FogHubRentalEnd::~FogHubRentalEnd() { detach(); }

void FogHubRentalEnd::detach()
{
    if (auto* attempt = m_Attempt.data()) {
        m_Attempt.clear();
        disconnect(attempt, nullptr, this, nullptr);
        attempt->detach(this);
    }
    m_InputError.clear();
}

void FogHubRentalEnd::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    detach();
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::stateChanged, this, [this] {
            if (m_Account->state() != "signedIn") cancel();
        });
        connect(account, &QObject::destroyed, this, [this] {
            m_Account.clear();
            detach();
            emit accountChanged();
            emit changed();
        });
    }
    emit accountChanged();
    emit changed();
}

qint64 FogHubRentalEnd::sessionId() const { return m_Attempt ? m_Attempt->session : 0; }
int FogHubRentalEnd::pcId() const { return m_Attempt ? m_Attempt->pc : 0; }
QString FogHubRentalEnd::state() const
{
    if (m_Attempt) return m_Attempt->state;
    return m_InputError.isEmpty() ? QStringLiteral("idle") : QStringLiteral("error");
}
QString FogHubRentalEnd::error() const { return m_Attempt ? m_Attempt->error : m_InputError; }

void FogHubRentalEnd::prepare(qint64 sessionId, int pcId)
{
    if (m_Attempt && m_Attempt->session == sessionId && m_Attempt->pc == pcId) {
        m_Attempt->prepare();
        return;
    }
    detach();
    if (!m_Account || m_Account->state() != "signedIn") m_InputError = QStringLiteral("session");
    else if (sessionId <= 0 || pcId <= 0) m_InputError = QStringLiteral("invalid");
    else {
        const auto attempts = m_Account->findChildren<FogHubEndAttempt*>(QString(), Qt::FindDirectChildrenOnly);
        for (auto* attempt : attempts) {
            if (!attempt->retired && attempt->session == sessionId && attempt->pc == pcId) {
                m_Attempt = attempt;
                break;
            }
        }
        if (!m_Attempt) m_Attempt = new FogHubEndAttempt(m_Account, sessionId, pcId);
        m_Attempt->attach();
        connect(m_Attempt, &FogHubEndAttempt::changed, this, &FogHubRentalEnd::changed);
    }
    emit changed();
}

void FogHubRentalEnd::confirm(qint64 sessionId, int pcId)
{
    if (m_Attempt && m_Attempt->session == sessionId && m_Attempt->pc == pcId) m_Attempt->confirm(this);
}

void FogHubRentalEnd::checkStatus() { if (m_Attempt) m_Attempt->check(); }

void FogHubRentalEnd::cancel()
{
    detach();
    emit changed();
}

#include "foghubrentalend.moc"
