#include "foghubfavorites.h"
#include "foghubpcfeatures.h"
#include "foghubaccount.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QUrlQuery>
#include <limits>
#include <utility>

namespace {
int nonnegative(const QJsonValue& value)
{
    return value.isDouble() ? value.toInt(-1) : -1;
}

QVariant number(const QJsonValue& value, double maximum, bool integer)
{
    const double n = value.toDouble(-1);
    if (n < 0 || n > maximum || (integer && double(qint64(n)) != n)) return QVariant::fromValue(nullptr);
    return n;
}

QVariantMap computer(const QJsonObject& pc, int gameId)
{
    const int id = nonnegative(pc.value("id"));
    if (id < 1) return {};
    const auto text = [&pc](const char* key) { return pc.value(key).toString().trimmed(); };
    const int ping = nonnegative(pc.value("ping"));
    const int region = nonnegative(pc.value("region"));
    QVariant price = number(pc.value("price"), 9007199254740991.0, true);
    if (!price.isNull()) price = price.toDouble() / 100;
    QVariantMap result{{"id", id}, {"name", text("name")}, {"merchant", text("merchant")}, {"status", text("status_text")},
            {"statusCode", number(pc.value("status"), (std::numeric_limits<int>::max)(), true)},
            {"regionId", region > 0 ? QVariant(region) : QVariant::fromValue(nullptr)},
            {"region", text("region_name")}, {"gpu", text("gpu")}, {"cpu", text("cpu")},
            {"ping", ping >= 0 ? QVariant(qMax(4, ping)) : QVariant::fromValue(nullptr)},
            {"rating", number(pc.value("rating_total"), 5, false)},
            {"hardwareRating", number(pc.value("rating_hardware"), 5, false)}, {"price", price}};
    result.insert(fogHubPcFeatures(pc));
    if (gameId > 0) {
        const auto games = pc.value("games").toArray();
        for (const auto& game : games) {
            const auto row = game.toObject();
            if (row.value("game_id").toInt() == gameId) {
                result.insert("launcher", row.value("launcher_type").toString().trimmed());
                break;
            }
        }
    }
    return result;
}

QString requestError(QNetworkReply* reply)
{
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status == 401) return QStringLiteral("session");
    if (status == 404) return QStringLiteral("missing");
    if (status == 400 || status == 422) return QStringLiteral("validation");
    if (!status || (status >= 200 && status < 300 && reply->error() != QNetworkReply::NoError))
        return QStringLiteral("network");
    if (status < 200 || status >= 300) return QStringLiteral("service");
    return {};
}

bool validNote(const QJsonObject& body, const char* field)
{
    const auto value = body.value(field);
    return body.value("result").toString() == "success" && body.value("is_favorite").isBool()
            && (value.isUndefined() || value.isNull() || value.isString());
}

std::optional<QString> serverNote(const QJsonObject& body, const char* field)
{
    if (!body.value("is_favorite").toBool()) return std::nullopt;
    return body.value(field).toString();
}
}

FogHubFavorites* FogHubFavorites::attach(FogHubAccount* account)
{
    if (!account->m_Favorites) account->m_Favorites = new FogHubFavorites(account);
    return static_cast<FogHubFavorites*>(account->m_Favorites);
}

FogHubFavorites::FogHubFavorites(FogHubAccount* account) : QObject(account), m_Account(account)
{
    connect(account, &FogHubAccount::stateChanged, this, [this] {
        if (m_Account->state() != "signedIn") reset();
    });
}

FogHubFavorites::~FogHubFavorites()
{
    cancel(m_Scan.reply);
    for (const Entry& entry : std::as_const(m_Editors)) cancel(entry->reply);
}

void FogHubFavorites::cancel(QPointer<QNetworkReply>& request)
{
    if (!request) return;
    auto* reply = request.data();
    request.clear();
    disconnect(reply, nullptr, this, nullptr);
    reply->abort();
    reply->deleteLater();
}

void FogHubFavorites::reset()
{
    cancel(m_Scan.reply);
    m_Scan = {};
    for (const Entry& entry : std::as_const(m_Editors)) cancel(entry->reply);
    m_Editors.clear();
    m_Current.clear();
    m_Game = 0;
    m_Query.clear();
    m_ListState = QStringLiteral("idle");
    m_ListError.clear();
    m_Items.clear();
    m_Regions.clear();
    m_Known.clear();
    m_Complete = false;
    ++m_Revision;
    emit listChanged();
    emit revisionChanged();
    emit editorChanged();
}

QString FogHubFavorites::membership(int id) const
{
    if (m_Known.contains(id)) return m_Known.value(id) ? QStringLiteral("yes") : QStringLiteral("no");
    return m_Complete && id > 0 ? QStringLiteral("no") : QStringLiteral("unknown");
}

void FogHubFavorites::observe(int id, bool member)
{
    if (membership(id) == (member ? "yes" : "no")) return;
    m_Known.insert(id, member);
    ++m_Revision;
    emit revisionChanged();
}

void FogHubFavorites::loadList(int gameId, const QString& query)
{
    cancel(m_Scan.reply);
    m_Scan = {};
    const QString name = query.trimmed();
    if (gameId != m_Game || name != m_Query) {
        m_Items.clear();
        m_Regions.clear();
    }
    m_Game = gameId;
    m_Query = name;
    if (m_Account->state() != "signedIn") { finishList(QStringLiteral("session")); return; }
    if (gameId < 0) { finishList(QStringLiteral("invalid")); return; }
    m_ListState = QStringLiteral("loading");
    m_ListError.clear();
    scanPage();
    emit listChanged();
}

void FogHubFavorites::scanPage()
{
    QUrlQuery query;
    query.addQueryItem("mode", "4");
    query.addQueryItem("page", QString::number(m_Scan.page));
    query.addQueryItem("per-page", "100");
    QString fields = QStringLiteral("id,name,merchant,status,status_text,price,region,region_name,gpu,cpu,ping,rating_total,rating_hardware,"
                                    "resolution_text,virtual_display,microphone,streaming_microphone,booking.enabled");
    if (m_Game) {
        query.addQueryItem("gameId", QString::number(m_Game));
        query.addQueryItem("expand", "games");
        fields += QStringLiteral(",games.game_id,games.launcher_type");
    }
    query.addQueryItem("fields", fields);
    if (!m_Query.isEmpty()) query.addQueryItem("name", QString::fromLatin1(QUrl::toPercentEncoding(m_Query)));
    if (m_Scan.stableOrder) query.addQueryItem("sort", "id");
    auto* reply = m_Account->getAuthenticated(FogHubAccount::ReadEndpoint::FavoritePcs, query);
    if (!reply) { finishList(QStringLiteral("session")); return; }
    m_Scan.reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply] { readPage(reply); });
}

void FogHubFavorites::finishList(const QString& error)
{
    m_Scan = {};
    m_ListError = error;
    m_ListState = error.isEmpty() ? QStringLiteral("ready") : QStringLiteral("error");
    emit listChanged();
}

void FogHubFavorites::verifyScan()
{
    if (m_Scan.stableOrder) { finishList(QStringLiteral("unstable")); return; }
    m_Scan.stableOrder = true;
    m_Scan.page = 1;
    m_Scan.pages = m_Scan.total = -1;
    m_Scan.seen.clear();
    scanPage();
}

void FogHubFavorites::readPage(QNetworkReply* reply)
{
    if (reply != m_Scan.reply) return;
    m_Scan.reply.clear();
    reply->deleteLater();
    const QString error = requestError(reply);
    if (error == "session") { m_Account->expireSession(); return; }
    if (!error.isEmpty()) { finishList(error == "validation" ? QStringLiteral("invalid") : error); return; }
    const QJsonObject body = QJsonDocument::fromJson(reply->readAll()).object();
    const auto meta = body.value("_meta").toObject();
    const int page = nonnegative(meta.value("currentPage"));
    const int pages = nonnegative(meta.value("pageCount"));
    const int total = nonnegative(meta.value("totalCount"));
    if (!body.value("items").isArray() || (body.contains("result") && body.value("result").toString() != "success")
            || page < 1 || pages < 0 || (meta.contains("totalCount") && total < 0)) {
        finishList(QStringLiteral("invalid"));
        return;
    }
    const auto rows = body.value("items").toArray();
    bool drifted = page != m_Scan.page || (page > qMax(1, pages)) || (rows.isEmpty() && page < pages)
            || (!pages && !rows.isEmpty()) || (m_Scan.pages >= 0 && pages != m_Scan.pages)
            || (m_Scan.total >= 0 && total >= 0 && total != m_Scan.total);
    m_Scan.pages = pages;
    if (total >= 0) m_Scan.total = total;
    for (const auto& value : rows) {
        auto item = computer(value.toObject(), m_Game);
        if (item.isEmpty()) { finishList(QStringLiteral("invalid")); return; }
        const int id = item.value("id").toInt();
        if (m_Scan.seen.contains(id)) drifted = true;
        if (!m_Scan.rows.contains(id)) m_Scan.order.append(id);
        m_Scan.rows.insert(id, item);
        m_Scan.seen.insert(id);
    }
    if (drifted) { verifyScan(); return; }
    if (page < pages) {
        ++m_Scan.page;
        scanPage();
    } else if (m_Scan.total >= 0 && m_Scan.seen.size() != m_Scan.total) {
        verifyScan();
    } else {
        publishList();
    }
}

void FogHubFavorites::publishList()
{
    QVariantList items, regions;
    QHash<int, int> regionIndex;
    if (!m_Game && m_Query.isEmpty()) {
        m_Complete = true;
        m_Known.clear();
    }
    for (int id : std::as_const(m_Scan.order)) {
        if (!m_Scan.seen.contains(id)) continue;
        m_Known.insert(id, true);
        const auto item = m_Scan.rows.value(id);
        items.append(item);
        const int region = item.value("regionId").toInt();
        if (!region) continue;
        const QString name = item.value("region").toString();
        const QVariantMap entry{{"id", region}, {"name", name}};
        if (!regionIndex.contains(region)) {
            regionIndex.insert(region, int(regions.size()));
            regions.append(entry);
        } else if (!name.isEmpty()) {
            regions[regionIndex.value(region)] = entry;
        }
    }
    m_Items = items;
    m_Regions = regions;
    ++m_Revision;
    finishList({});
    emit revisionChanged();
}

int FogHubFavorites::pcId() const { return m_Current ? m_Current->id : 0; }
QString FogHubFavorites::pcName() const { return m_Current ? m_Current->name : QString(); }
bool FogHubFavorites::isFavorite() const { return m_Current && m_Current->baseline.has_value(); }
QString FogHubFavorites::savedNote() const { return isFavorite() ? *m_Current->baseline : QString(); }
QString FogHubFavorites::note() const { return m_Current ? m_Current->draft.value_or(QString()) : QString(); }
bool FogHubFavorites::editorLoaded() const { return m_Current && m_Current->loaded; }
QString FogHubFavorites::editorState() const { return m_Current ? m_Current->state : QStringLiteral("idle"); }
QString FogHubFavorites::editorError() const { return m_Current ? m_Current->error : QString(); }
bool FogHubFavorites::dirty() const { return editorLoaded() && m_Current->draft != m_Current->baseline; }
bool FogHubFavorites::conflict() const { return m_Current && m_Current->conflict; }

void FogHubFavorites::notifyEditor(const Entry& entry)
{
    if (entry == m_Current) emit editorChanged();
}

void FogHubFavorites::cleanup(const Entry& entry)
{
    if (entry == m_Current || entry->dispatched) return;
    cancel(entry->reply);
    if (m_Editors.value(entry->id) == entry) m_Editors.remove(entry->id);
}

void FogHubFavorites::closeEditor()
{
    if (!m_Current) return;
    const Entry previous = m_Current;
    m_Current.clear();
    cleanup(previous);
    emit editorChanged();
}

void FogHubFavorites::openEditor(int id)
{
    closeEditor();
    auto entry = m_Editors.value(id);
    if (entry) {
        m_Current = entry;
        emit editorChanged();
        return;
    }
    m_Current = entry = Entry::create();
    entry->id = id;
    m_Editors.insert(id, entry);
    if (id <= 0 || m_Account->state() != "signedIn") {
        entry->state = QStringLiteral("error");
        entry->error = id <= 0 ? QStringLiteral("invalid") : QStringLiteral("session");
        emit editorChanged();
        return;
    }
    request(entry, QStringLiteral("loading"));
}

void FogHubFavorites::refreshEditor()
{
    const Entry entry = m_Current;
    if (!entry || entry->reply || entry->id <= 0 || entry->state == "saved") return;
    request(entry, entry->dispatched ? QStringLiteral("verifying") : QStringLiteral("loading"));
}

void FogHubFavorites::setNote(const QString& note)
{
    if (!editorLoaded() || m_Current->reply || m_Current->dispatched || m_Current->state == "saved") return;
    m_Current->draft = note.isEmpty() && !isFavorite() ? Note{} : Note{note};
    if (!dirty()) m_Current->conflict = false;
    m_Current->error.clear();
    m_Current->state = conflict() ? QStringLiteral("conflict") : QStringLiteral("ready");
    emit editorChanged();
}

void FogHubFavorites::acceptServerNote()
{
    setNote(savedNote());
}

void FogHubFavorites::save() { checkWrite(note()); }
void FogHubFavorites::remove() { checkWrite(std::nullopt); }

void FogHubFavorites::checkWrite(const Note& desired)
{
    const Entry entry = m_Current;
    if (!editorLoaded() || entry->reply || entry->dispatched || entry->state == "saved" || desired == entry->baseline) return;
    if (desired && desired->toUcs4().size() > 200) {
        entry->error = QStringLiteral("length");
        entry->state = QStringLiteral("error");
        emit editorChanged();
        return;
    }
    entry->desired = desired;
    entry->writeError.clear();
    request(entry, QStringLiteral("checking"));
}

void FogHubFavorites::request(const Entry& entry, const QString& state)
{
    if (m_Editors.value(entry->id) != entry) return;
    QNetworkReply* reply;
    if (state == "saving") {
        if (entry != m_Current || entry->dispatched) return;
        QJsonObject body{{"id", entry->id}};
        if (entry->desired) body.insert("comment", *entry->desired);
        else body.insert("remove", true);
        reply = m_Account->postOnce(FogHubAccount::WriteEndpoint::Favorite, body);
        entry->dispatched = reply != nullptr;
    } else {
        QUrlQuery query;
        query.addQueryItem("id", QString::number(entry->id));
        reply = m_Account->getAuthenticated(FogHubAccount::ReadEndpoint::FavoriteInfo, query);
    }
    entry->error.clear();
    if (!reply) {
        entry->state = QStringLiteral("error");
        entry->error = QStringLiteral("session");
    } else {
        entry->state = state;
        entry->reply = reply;
        connect(reply, &QNetworkReply::finished, this, [this, entry, reply] { receive(entry, reply); });
    }
    notifyEditor(entry);
}

void FogHubFavorites::receive(const Entry& entry, QNetworkReply* reply)
{
    if (m_Editors.value(entry->id) != entry || entry->reply != reply) return;
    entry->reply.clear();
    reply->deleteLater();
    const QString error = requestError(reply);
    if (error == "session") { m_Account->expireSession(); return; }
    const QJsonObject body = QJsonDocument::fromJson(reply->readAll()).object();
    if (entry->state == "saving") {
        if (error.isEmpty() && validNote(body, "comment") && (!entry->desired || body.contains("comment"))
                && serverNote(body, "comment") == entry->desired) {
            confirmed(entry);
        } else {
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (status >= 400 && status < 500) entry->writeError = error;
            request(entry, QStringLiteral("verifying"));
        }
        return;
    }
    const auto pc = body.value("pc").toObject();
    if (!error.isEmpty() || !validNote(body, "favorite_comment") || nonnegative(pc.value("id")) != entry->id) {
        entry->error = error.isEmpty() ? QStringLiteral("invalid") : error;
        entry->state = entry->dispatched ? QStringLiteral("uncertain") : QStringLiteral("error");
        notifyEditor(entry);
        cleanup(entry);
        return;
    }
    readDetail(entry, body);
}

void FogHubFavorites::readDetail(const Entry& entry, const QJsonObject& body)
{
    const auto current = serverNote(body, "favorite_comment");
    const bool checking = entry->state == "checking";
    entry->name = body.value("pc").toObject().value("name").toString().trimmed();
    if ((checking || entry->dispatched) && current == entry->desired) {
        confirmed(entry);
        return;
    }
    const bool changed = entry->loaded && current != entry->baseline;
    const bool staleAction = checking && changed;
    if (!entry->loaded || current != entry->baseline) {
        if (entry->draft == entry->baseline) entry->draft = current;
        entry->conflict = entry->draft != current || staleAction;
        entry->baseline = current;
    }
    entry->loaded = true;
    const QString known = membership(entry->id);
    const bool refreshList = known != (current ? "yes" : "no") && (known != "unknown" || m_ListState == "loading");
    observe(entry->id, current.has_value());
    if (m_Editors.value(entry->id) != entry) return;
    if (checking && !staleAction) {
        request(entry, QStringLiteral("saving"));
        return;
    }
    if (entry->dispatched)
        entry->error = entry->writeError.isEmpty() ? QStringLiteral("unconfirmed") : entry->writeError;
    entry->dispatched = false;
    entry->state = entry->conflict ? QStringLiteral("conflict") :
                   entry->error.isEmpty() ? QStringLiteral("ready") : QStringLiteral("error");
    if (changed || refreshList) {
        if (m_ListState != "idle") loadList(m_Game, m_Query);
        if (m_Editors.value(entry->id) != entry) return;
        emit favoriteChanged(entry->id);
    }
    notifyEditor(entry);
    cleanup(entry);
}

void FogHubFavorites::confirmed(const Entry& entry)
{
    entry->baseline = entry->desired;
    entry->draft = entry->desired;
    entry->dispatched = entry->conflict = false;
    entry->loaded = true;
    entry->state = QStringLiteral("saved");
    entry->error.clear();
    observe(entry->id, entry->desired.has_value());
    if (m_Account->state() != "signedIn" || m_Editors.value(entry->id) != entry) return;
    if (m_ListState != "idle") loadList(m_Game, m_Query);
    if (m_Editors.value(entry->id) != entry) return;
    emit favoriteChanged(entry->id);
    notifyEditor(entry);
    if (entry == m_Current) emit saved(entry->id);
    cleanup(entry);
}
