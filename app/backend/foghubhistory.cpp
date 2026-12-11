#include "foghubhistory.h"

#include <QDate>
#include <QJsonArray>
#include <QJsonDocument>
#include <QUrlQuery>
#include <limits>

namespace {
const QString listFields = QStringLiteral("id,pc_id,pc_name,game_id,game_name,status,status_text,"
                                          "date_start,date_end,income_gamer");
const QString choiceFields = QStringLiteral("id,pc_id,pc_name,game_id,game_name,status");

QVariant integer(const QJsonValue& value)
{
    if (!value.isDouble()) return {};
    bool ok;
    const auto number = value.toVariant().toLongLong(&ok);
    return ok && QJsonValue(number) == value ? QVariant(number) : QVariant();
}

QVariantMap sessionRow(const QJsonValue& value)
{
    const auto obj = value.toObject();
    QVariantMap row;
    for (const auto* key : {"id", "pc_id", "game_id", "status", "income_gamer"}) {
        const auto raw = obj.value(key);
        const QVariant number = integer(raw);
        if (!raw.isUndefined() && !raw.isNull() && !number.isValid()) return {};
        row.insert(key, number);
    }
    if (row.value("id").toLongLong() < 1 || row.value("pc_id").toLongLong() < 1) return {};
    if (obj.value("has_review").isBool()) row.insert("has_review", obj.value("has_review").toBool());
    for (const auto* key : {"pc_name", "game_name", "status_text", "date_start", "date_end"}) {
        const auto raw = obj.value(key);
        row.insert(key, raw.isString() ? QVariant(raw.toString()) : QVariant());
    }
    return row;
}

struct Page {
    QVariantList rows;
    int number = 0, pages = 0, total = -1;
};

int count(const QJsonValue& value)
{
    const auto parsed = integer(value);
    const qint64 number = parsed.toLongLong();
    return parsed.isValid() && number >= 0 && number <= (std::numeric_limits<int>::max)() ? int(number) : -1;
}

bool readPage(const QJsonObject& body, int requested, Page& page)
{
    const auto meta = body.value("_meta").toObject();
    page.number = count(meta.value("currentPage"));
    page.pages = count(meta.value("pageCount"));
    page.total = count(meta.value("totalCount"));
    if (page.number < 1 || page.pages < 0 || (meta.contains("totalCount") && page.total < 0) ||
            page.number != qMin(requested, qMax(1, page.pages)) || !body.value("items").isArray()) return false;
    for (const auto value : body.value("items").toArray()) {
        const auto row = sessionRow(value);
        if (row.isEmpty()) return false;
        page.rows.append(row);
    }
    return !page.rows.isEmpty() || page.number >= page.pages;
}

bool addFilters(QUrlQuery& query, const QVariantMap& filters)
{
    for (const auto* key : {"status", "pc_id", "game_id"}) {
        const auto value = filters.value(key);
        if (value.isNull()) continue;
        const auto number = integer(QJsonValue::fromVariant(value));
        const qint64 id = number.toLongLong();
        if (!number.isValid() || id < 0 || (QLatin1String(key) == QLatin1String("status") && id > 2)) return false;
        if (id) query.addQueryItem(key, QString::number(id));
    }
    const QString start = filters.value("date_start").toString();
    const QString end = filters.value("date_end").toString();
    for (const auto* key : {"date_start", "date_end"}) {
        const QString value = filters.value(key).toString();
        if (value.isEmpty()) continue;
        if (QDate::fromString(value, Qt::ISODate).toString(Qt::ISODate) != value) return false;
        query.addQueryItem(key, value);
    }
    return start.isEmpty() || end.isEmpty() || start <= end;
}

void rememberName(QMap<qint64, QString>& choices, qint64 id, const QString& name)
{
    if (id > 0 && choices.value(id).isEmpty()) choices.insert(id, name);
}

QVariantList choiceList(const QMap<qint64, QString>& names)
{
    QVariantList result;
    for (auto it = names.cbegin(); it != names.cend(); ++it)
        result.append(QVariantMap{{"id", it.key()}, {"name", it.value()}});
    return result;
}
}

FogHubHistory::~FogHubHistory()
{
    clear();
}

void FogHubHistory::Names::remember(const QVariantMap& row)
{
    rememberName(computers, row.value("pc_id").toLongLong(), row.value("pc_name").toString());
    rememberName(games, row.value("game_id").toLongLong(), row.value("game_name").toString());
}

QVariantList FogHubHistory::computers() const
{
    return choiceList(m_KnownNames.computers);
}

QVariantList FogHubHistory::games() const
{
    return choiceList(m_KnownNames.games);
}

void FogHubHistory::cancel(Request& request)
{
    if (auto* reply = request.reply.data()) {
        request.reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
    request.error.clear();
}

void FogHubHistory::clearList()
{
    m_Rows.clear();
    m_Page = m_Pages = 0;
    m_Total = -1;
}

void FogHubHistory::clear()
{
    cancel(m_List);
    cancel(m_Choices);
    cancel(m_DetailRequest);
    clearList();
    m_Filters.clear();
    m_Detail.clear();
    m_KnownNames = {};
    m_Scan = {};
}

void FogHubHistory::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    clear();
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::stateChanged, this, [this]() {
            if (m_Account && m_Account->state() == "signedIn") {
                for (auto* request : {&m_List, &m_Choices, &m_DetailRequest})
                    if (request->error == "session") request->error.clear();
            } else {
                clear();
                if (m_Account && m_Account->error() == "session")
                    m_List.error = m_Choices.error = m_DetailRequest.error = QStringLiteral("session");
            }
            emit changed();
        });
        connect(account, &QObject::destroyed, this, [this]() {
            m_Account.clear();
            clear();
            emit accountChanged();
            emit changed();
        });
    }
    emit accountChanged();
    emit changed();
}

void FogHubHistory::fetch(Request& request, const QUrlQuery& query,
                          const std::function<bool(const QJsonObject&)>& accept)
{
    cancel(request);
    const bool isDetail = &request == &m_DetailRequest;
    const auto endpoint = isDetail ? FogHubAccount::ReadEndpoint::Session : FogHubAccount::ReadEndpoint::Sessions;
    auto* reply = m_Account ? m_Account->getAuthenticated(endpoint, query) : nullptr;
    if (!reply) {
        request.error = QStringLiteral("session");
        emit changed();
        return;
    }
    request.reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, &request, reply, isDetail, accept]() {
        if (request.reply != reply) return;
        request.reply.clear();
        reply->deleteLater();
        const auto status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 401) {
            // This reply still belongs to the current account. Losing it also invalidates
            // pending profile reads and all other history pages owned by that account.
            m_Account->expireSession();
            return;
        }
        if (!status || (status >= 200 && status < 300 && reply->error() != QNetworkReply::NoError))
            request.error = QStringLiteral("network");
        else if (status == 403)
            request.error = QStringLiteral("forbidden");
        else if (status < 200 || status >= 300)
            request.error = isDetail && status == 404 ? QStringLiteral("missing") : QStringLiteral("service");
        else if (!accept(QJsonDocument::fromJson(reply->readAll()).object()))
            request.error = QStringLiteral("invalid");
        emit changed();
    });
    emit changed();
}

void FogHubHistory::loadPage(int page, const QVariantMap& filters)
{
    if (filters != m_Filters) {
        clearList();
        m_Filters = filters;
    }
    QUrlQuery query;
    if (page < 1 || !addFilters(query, filters)) {
        cancel(m_List);
        m_List.error = QStringLiteral("invalid");
        emit changed();
        return;
    }
    query.addQueryItem("page", QString::number(page));
    query.addQueryItem("per-page", "24");
    query.addQueryItem("fields", listFields);
    fetch(m_List, query, [this, page](const QJsonObject& body) {
        Page result;
        if (!readPage(body, page, result)) return false;
        m_Rows = result.rows;
        for (const auto& value : m_Rows) m_KnownNames.remember(value.toMap());
        m_Page = result.number;
        m_Pages = result.pages;
        m_Total = result.total;
        return true;
    });
}

void FogHubHistory::loadChoices()
{
    m_Scan = {};
    fetchChoices(1, true);
}

void FogHubHistory::fetchChoices(int page, bool canRestart)
{
    QUrlQuery query({{"page", QString::number(page)}, {"per-page", "100"}, {"fields", choiceFields}});
    fetch(m_Choices, query, [this, page, canRestart](const QJsonObject& body) {
        Page result;
        if (!readPage(body, page, result)) return false;
        bool changed = result.number != page || (page > 1 && (m_Scan.pages != result.pages ||
                       (m_Scan.total >= 0 && result.total >= 0 && m_Scan.total != result.total)));
        m_Scan.pages = result.pages;
        if (result.total >= 0) m_Scan.total = result.total;
        for (const auto& value : result.rows) {
            const auto row = value.toMap();
            const qint64 id = row.value("id").toLongLong();
            if (m_Scan.sessions.contains(id)) changed = true;
            m_Scan.sessions.insert(id);
            m_Scan.names.remember(row);
        }
        if (page >= result.pages && m_Scan.total >= 0 && m_Scan.sessions.size() != m_Scan.total) changed = true;
        if (changed) {
            m_Scan = {};
            if (!canRestart) return false;
            fetchChoices(1, false);
        } else if (page < result.pages) {
            fetchChoices(page + 1, canRestart);
        } else {
            m_KnownNames = m_Scan.names;
            m_Scan = {};
        }
        return true;
    });
}

void FogHubHistory::loadDetail(qint64 id, qint64 pcId)
{
    m_Detail.clear();
    if (id < 1 || pcId < 1) {
        cancel(m_DetailRequest);
        m_DetailRequest.error = QStringLiteral("invalid");
        emit changed();
        return;
    }
    QUrlQuery query;
    query.addQueryItem("id", QString::number(id));
    fetch(m_DetailRequest, query, [this, id, pcId](const QJsonObject& body) {
        if (body.value("result").toString() != "success") return false;
        const auto row = sessionRow(body.value("session"));
        if (row.value("id").toLongLong() != id || row.value("pc_id").toLongLong() != pcId) return false;
        m_Detail = row;
        m_KnownNames.remember(row);
        return true;
    });
}
