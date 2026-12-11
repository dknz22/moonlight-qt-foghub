#include "foghubbookings.h"
#include "foghubbookingschedule.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QSet>
#include <QUrlQuery>

namespace Schedule = FogHubBookingSchedule;

namespace {
QString httpError(int status)
{
    switch (status) {
    case 0: return QStringLiteral("network");
    case 400: case 422: return QStringLiteral("validation");
    case 403: return QStringLiteral("forbidden");
    case 404: return QStringLiteral("missing");
    case 409: return QStringLiteral("changed");
    case 429: return QStringLiteral("limited");
    default: return QStringLiteral("service");
    }
}

QString validationField(const QJsonDocument& document)
{
    QSet<QString> fields;
    for (const auto& entry : document.array()) fields.insert(entry.toObject().value("field").toString());
    fields.insert(document.object().value("field").toString());
    for (const auto& field : {QStringLiteral("length"), QStringLiteral("time"), QStringLiteral("date")})
        if (fields.contains(field)) return field;
    return fields.contains("date_start") ? QStringLiteral("date") : QString();
}

struct Snapshot {
    Schedule::Rules rules;
    QVariantList all;
    QList<QVariantList> pages;
    QHash<qint64, QVariantMap> byId;
    int total = -1, pageCount = -1;

    QVariantMap approval() const {
        return {{"name", rules.pcName}, {"days", rules.days}, {"max", rules.maxLength}, {"fee", rules.penalty},
                {"delay", rules.delay}, {"canCreate", rules.canCreate}};
    }
};

struct Change {
    QString action, date;
    qint64 id = 0, acknowledgedId = 0;
    int hour = 0, length = 0;
    QVariantMap original, approval;
};
}

// Keep a dispatched mutation with its account/PC until it has been checked.
// Leaving a page before dispatch cancels the checks that could authorize it.
class FogHubBookingRequest : public QObject
{
    Q_OBJECT
public:
    FogHubBookingRequest(FogHubAccount* account, int id)
        : QObject(account), pc(id), m_Account(account), m_Owner(account->m_UserId)
    {
        connect(account, &FogHubAccount::stateChanged, this, [this] {
            if (!current()) retire();
        });
    }
    ~FogHubBookingRequest() override { abort(); }

    void attach() { ++m_Observers; }
    void detach(QObject* page) {
        --m_Observers;
        if (m_Initiator == page) {
            m_Initiator.clear();
            if (state == "checking" && !m_Pending) {
                abort();
                setState(QStringLiteral("ready"));
            }
        }
        discardIfUnused();
    }

    void refresh() {
        if (!m_Reply && current()) read(m_Pending ? Verify : View);
    }
    bool editable() const { return current() && loaded && state == "ready" && !m_Reply && !m_Pending; }
    void check(QObject* page, const Change& proposed) {
        if (!editable()) return;
        const QString invalid = checkAgainst(snapshot, proposed);
        if (!invalid.isEmpty()) { setState(QStringLiteral("ready"), invalid); return; }
        m_Change = proposed;
        m_Initiator = page;
        read(Check);
    }
    const int pc;
    bool retired = false, loaded = false;
    QString state = QStringLiteral("idle"), error, field;
    Snapshot snapshot;
signals:
    void changed();
    void saved(const QString& action);

private:
    enum Purpose { View, Check, Verify };
    enum Request { Info, List, Mutation };

    bool current() const {
        return !retired && m_Account && m_Account->state() == "signedIn" && m_Account->m_UserId == m_Owner;
    }
    void setState(const QString& next, const QString& reason = {}, const QString& input = {}) {
        state = next;
        error = reason;
        field = input;
        emit changed();
    }
    void abort() {
        auto* reply = m_Reply.data();
        if (!reply) return;
        m_Reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
    void retire() {
        retired = true;
        abort();
        deleteLater();
    }
    void discardIfUnused() {
        if (!m_Observers && !m_Pending) retire();
    }
    void read(Purpose purpose) {
        if (!current() || m_Reply) return;
        m_Purpose = purpose;
        m_Scan = {};
        m_Retried = false;
        QUrlQuery query;
        query.addQueryItem("id", QString::number(pc));
        watch(m_Account->getAuthenticated(FogHubAccount::ReadEndpoint::BookingInfo, query), Info);
        setState(purpose == View ? QStringLiteral("loading") :
                 purpose == Check ? QStringLiteral("checking") : QStringLiteral("verifying"));
    }
    void readPage() {
        QUrlQuery query;
        query.addQueryItem("id", QString::number(pc));
        query.addQueryItem("page", QString::number(m_Scan.pages.size() + 1));
        query.addQueryItem("per-page", "24");
        watch(m_Account->getAuthenticated(FogHubAccount::ReadEndpoint::Bookings, query), List);
    }
    void watch(QNetworkReply* reply, Request request) {
        Q_ASSERT(reply);
        m_Reply = reply;
        connect(reply, &QNetworkReply::finished, this, [this, reply, request] {
            if (reply != m_Reply || !current()) return;
            m_Reply.clear();
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (status == 401) { m_Account->expireSession(); return; }
            const bool ok = status >= 200 && status < 300 && reply->error() == QNetworkReply::NoError;
            const auto body = QJsonDocument::fromJson(reply->readAll());
            if (request == Mutation) {
                wrote(ok, status, body);
                return;
            }
            if (!ok) {
                fail(status >= 200 && status < 300 ? QStringLiteral("network") : httpError(status));
                return;
            }
            if (request == Info) readInfo(body.object());
            else receivedPage(body.object());
        });
    }
    void fail(const QString& reason) {
        m_Scan = {};
        setState(m_Pending ? QStringLiteral("uncertain") : QStringLiteral("error"), reason);
        discardIfUnused();
    }
    void readInfo(const QJsonObject& body) {
        if (!Schedule::parseInfo(body, pc, m_Scan.rules)) { fail(QStringLiteral("invalid")); return; }
        if (!m_Scan.rules.enabled) {
            snapshot = m_Scan;
            loaded = false;
            if (m_Pending) fail(QStringLiteral("forbidden"));
            else setState(QStringLiteral("disabled"));
            return;
        }
        readPage();
    }
    void drift() {
        if (m_Retried) { fail(QStringLiteral("changed")); return; }
        const auto rules = m_Scan.rules;
        m_Scan = {};
        m_Scan.rules = rules;
        m_Retried = true;
        readPage();
    }
    void receivedPage(const QJsonObject& body) {
        const auto meta = body.value("_meta").toObject();
        const int page = meta.value("currentPage").toInt(-1);
        const int pages = meta.value("pageCount").toInt(-1);
        const int total = meta.value("totalCount").toInt(-1);
        if (!body.value("items").isArray() || (body.contains("result") && body.value("result").toString() != "success")
                || page < 1 || pages < 0 || (meta.contains("totalCount") && total < 0)) {
            fail(QStringLiteral("invalid"));
            return;
        }
        const auto items = body.value("items").toArray();
        if (page != m_Scan.pages.size() + 1 || page > qMax(1, pages) || (pages == 0 && !items.isEmpty())
                || (page < pages && items.isEmpty()) || (m_Scan.pageCount >= 0 && m_Scan.pageCount != pages)
                || (m_Scan.total >= 0 && m_Scan.total != total)) { drift(); return; }
        m_Scan.pageCount = pages;
        m_Scan.total = total;
        QVariantList rows;
        for (const auto& item : items) {
            const auto row = Schedule::parseRow(item.toObject(), pc);
            if (row.isEmpty()) { fail(QStringLiteral("invalid")); return; }
            const auto id = row.value("id").toLongLong();
            if (m_Scan.byId.contains(id)) { drift(); return; }
            rows.append(row);
            m_Scan.byId.insert(id, row);
        }
        m_Scan.pages.append(rows);
        m_Scan.all.append(rows);
        if (page < pages) { readPage(); return; }
        if (m_Scan.total >= 0 && m_Scan.total != m_Scan.all.size()) { drift(); return; }
        snapshot = std::move(m_Scan);
        loaded = true;
        if (m_Purpose == Check) {
            const auto invalid = checkAgainst(snapshot, m_Change);
            if (!invalid.isEmpty()) setState(QStringLiteral("ready"), invalid);
            else if (m_Initiator) dispatch();
            else setState(QStringLiteral("ready"));
        } else if (m_Purpose == Verify) {
            const bool matched = reconciled();
            const QString action = m_Change.action;
            m_Pending = false;
            m_Change = {};
            setState(QStringLiteral("ready"), matched ? QString() : QStringLiteral("unconfirmed"));
            if (matched && current()) emit saved(action);
            discardIfUnused();
        } else {
            setState(QStringLiteral("ready"));
        }
    }
    static QString checkAgainst(const Snapshot& snapshot, const Change& change) {
        if (change.id < 0) return QStringLiteral("invalid");
        if (!change.id && !snapshot.rules.canCreate) return QStringLiteral("forbidden");
        if (change.approval != snapshot.approval()) return QStringLiteral("changed");
        if (change.id) {
            const auto row = snapshot.byId.value(change.id);
            if (!row.value("editable").toBool() || !change.original.value("editable").toBool()
                    || row.value("startStamp") != change.original.value("startStamp")
                    || row.value("endStamp") != change.original.value("endStamp")
                    || row.value("length") != change.original.value("length")) return QStringLiteral("changed");
        }
        if (change.action == "removed") return {};
        if (!Schedule::validateSlot(change.date, change.hour, change.length, snapshot.rules.days, snapshot.rules.maxLength)
                || !Schedule::isFree(snapshot.all, change.id, change.date, change.hour, change.length))
            return QStringLiteral("slot");
        return {};
    }
    void dispatch() {
        if (!current() || m_Pending || !m_Initiator) return;
        QNetworkReply* reply;
        if (m_Change.action == "removed") {
            reply = m_Account->deleteBooking(m_Change.id);
        } else {
            const auto body = Schedule::body(pc, m_Change.id, m_Change.date, m_Change.hour, m_Change.length);
            if (body.isEmpty()) { fail(QStringLiteral("invalid")); return; }
            reply = m_Change.id ? m_Account->patchBooking(body) :
                m_Account->postOnce(FogHubAccount::WriteEndpoint::CreateBooking, body);
        }
        if (!reply) { fail(QStringLiteral("session")); return; }
        m_Pending = true;
        watch(reply, Mutation);
        setState(QStringLiteral("saving"));
    }
    void wrote(bool ok, int status, const QJsonDocument& document) {
        if (!ok && status >= 400 && status < 500) {
            m_Pending = false;
            const auto error = httpError(status);
            const bool reload = status == 403 || status == 404 || status == 409;
            setState(reload ? QStringLiteral("error") : QStringLiteral("ready"), error,
                     error == "validation" ? validationField(document) : QString());
            discardIfUnused();
            return;
        }
        const auto body = document.object();
        if (ok && m_Change.action != "removed" && body.value("result").toString() == "success") {
            const auto row = Schedule::parseRow(body.value("booking").toObject(), pc);
            const qint64 id = row.value("id").toLongLong();
            if ((!m_Change.id || m_Change.id == id) &&
                    Schedule::matchesPlannedSlot(row, m_Change.date, m_Change.hour, m_Change.length))
                m_Change.acknowledgedId = id;
        }
        // Even a disconnected or malformed reply can follow an applied change.
        // Verify against the full schedule without dispatching the mutation again.
        read(Verify);
    }
    bool reconciled() const {
        if (m_Change.action == "removed") return !snapshot.byId.contains(m_Change.id);
        const qint64 id = m_Change.id ? m_Change.id : m_Change.acknowledgedId;
        if (id) return Schedule::matchesPlannedSlot(snapshot.byId.value(id), m_Change.date, m_Change.hour, m_Change.length);
        int matches = 0;
        for (const auto& row : snapshot.all) {
            if (Schedule::matchesPlannedSlot(row.toMap(), m_Change.date, m_Change.hour, m_Change.length)) ++matches;
        }
        return matches == 1;
    }
    QPointer<FogHubAccount> m_Account;
    const qint64 m_Owner;
    QPointer<QNetworkReply> m_Reply;
    QPointer<QObject> m_Initiator;
    Purpose m_Purpose = View;
    Change m_Change;
    Snapshot m_Scan;
    bool m_Pending = false, m_Retried = false;
    int m_Observers = 0;
};

FogHubBookings::~FogHubBookings() { detach(); }

void FogHubBookings::detach()
{
    if (auto* worker = m_Request.data()) {
        m_Request.clear();
        disconnect(worker, nullptr, this, nullptr);
        worker->detach(this);
    }
    m_Page = 1;
    m_Editing = -1;
    m_Original.clear();
    m_Approval.clear();
    m_InputError.clear();
}

void FogHubBookings::setAccount(FogHubAccount* account)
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

void FogHubBookings::load(int pc)
{
    if (m_Request && pcId() == pc) { refresh(); return; }
    detach();
    if (!m_Account || m_Account->state() != "signedIn") m_InputError = QStringLiteral("session");
    else if (pc <= 0) m_InputError = QStringLiteral("invalid");
    else {
        const auto workers = m_Account->findChildren<FogHubBookingRequest*>(QString(), Qt::FindDirectChildrenOnly);
        for (auto* worker : workers) {
            if (!worker->retired && worker->pc == pc) { m_Request = worker; break; }
        }
        if (!m_Request) m_Request = new FogHubBookingRequest(m_Account, pc);
        m_Request->attach();
        connect(m_Request, &FogHubBookingRequest::changed, this, &FogHubBookings::changed);
        connect(m_Request, &FogHubBookingRequest::saved, this, &FogHubBookings::saved);
        if (m_Request->state == "idle") { refresh(); return; }
    }
    emit changed();
}

int FogHubBookings::pcId() const { return m_Request ? m_Request->pc : 0; }
QString FogHubBookings::pcName() const { return m_Request ? m_Request->snapshot.rules.pcName : QString(); }
QString FogHubBookings::state() const {
    return m_Request ? m_Request->state : (m_InputError.isEmpty() ? QStringLiteral("idle") : QStringLiteral("error"));
}
QString FogHubBookings::error() const { return m_Request ? m_Request->error : m_InputError; }
QString FogHubBookings::errorField() const { return m_Request ? m_Request->field : QString(); }
bool FogHubBookings::loaded() const { return m_Request && m_Request->loaded; }
bool FogHubBookings::canCreate() const { return loaded() && m_Request->snapshot.rules.canCreate; }
int FogHubBookings::days() const { return loaded() ? m_Request->snapshot.rules.days : 0; }
int FogHubBookings::maxLength() const { return loaded() ? m_Request->snapshot.rules.maxLength : 0; }
qint64 FogHubBookings::penalty() const { return loaded() ? m_Request->snapshot.rules.penalty : 0; }
int FogHubBookings::delay() const { return loaded() ? m_Request->snapshot.rules.delay : 0; }
QString FogHubBookings::firstDate() const { return loaded() ? Schedule::firstDate() : QString(); }
QString FogHubBookings::lastDate() const { return loaded() ? Schedule::lastDate(days()) : QString(); }
bool FogHubBookings::validSlot(const QString& date, int hour, int length) const {
    return loaded() && Schedule::validateSlot(date, hour, length, days(), maxLength());
}
bool FogHubBookings::slotAvailable(qint64 id, const QString& date, int hour, int length) const {
    return state() == "ready" && validSlot(date, hour, length) && Schedule::isFree(m_Request->snapshot.all, id, date, hour, length);
}
QVariantList FogHubBookings::allRows() const { return loaded() ? m_Request->snapshot.all : QVariantList(); }
int FogHubBookings::currentPage() const { return loaded() ? qMin(m_Page, qMax(1, pageCount())) : 0; }
int FogHubBookings::pageCount() const { return loaded() ? m_Request->snapshot.pageCount : 0; }
int FogHubBookings::totalCount() const { return loaded() ? int(m_Request->snapshot.all.size()) : 0; }
QVariantList FogHubBookings::rows() const {
    return loaded() ? m_Request->snapshot.pages.value(currentPage() - 1) : QVariantList();
}
void FogHubBookings::loadPage(int page) {
    m_Page = qBound(1, page, qMax(1, pageCount()));
    emit changed();
}
void FogHubBookings::refresh() { if (m_Request) m_Request->refresh(); }
void FogHubBookings::cancel() { detach(); emit changed(); }

bool FogHubBookings::beginEdit(qint64 id)
{
    if (!m_Request || !m_Request->editable() || id < 0) return false;
    const auto row = m_Request->snapshot.byId.value(id);
    if (id ? !row.value("editable").toBool() : !canCreate()) return false;
    m_Editing = id;
    m_Original = row;
    m_Approval = m_Request->snapshot.approval();
    return true;
}

void FogHubBookings::submit(qint64 id, const QString& date, int hour, int length, bool remove)
{
    if (!m_Request || !m_Request->editable() || (remove && id <= 0)) return;
    Change change;
    change.id = id;
    change.action = remove ? QStringLiteral("removed") : id ? QStringLiteral("updated") : QStringLiteral("created");
    change.date = date;
    change.hour = hour;
    change.length = length;
    change.original = m_Editing == id ? m_Original : m_Request->snapshot.byId.value(id);
    change.approval = m_Editing == id ? m_Approval : m_Request->snapshot.approval();
    m_Request->check(this, change);
}
void FogHubBookings::save(qint64 id, const QString& date, int hour, int length) { submit(id, date, hour, length, false); }
void FogHubBookings::remove(qint64 id) { submit(id, {}, 0, 0, true); }

#include "foghubbookings.moc"
