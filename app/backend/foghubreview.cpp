#include "foghubreview.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QUrlQuery>

namespace {
qint64 integer(const QJsonValue& value)
{
    if (!value.isDouble()) return -1;
    bool ok;
    const auto number = value.toVariant().toLongLong(&ok);
    return ok && QJsonValue(number) == value ? number : -1;
}

bool absent(const QJsonValue& value) { return value.isNull() || value.isUndefined(); }

QString requestError(int status)
{
    switch (status) {
    case 0: return QStringLiteral("network");
    case 403: return QStringLiteral("forbidden");
    case 404: return QStringLiteral("missing");
    case 429: return QStringLiteral("limited");
    default: return QStringLiteral("service");
    }
}

template<typename T> struct Field {
    T value{}, saved{};
    bool conflict = false;

    void edit(const T& next) {
        value = next;
        if (value == saved) conflict = false;
    }

    void merge(const T& remote) {
        if (saved == remote) return;
        if (value == saved) value = remote;
        conflict = value != remote;
        saved = remote;
    }
};

struct Review {
    qint64 id = 0;
    int rating = 0;
    QString comment, answer;
};

QString parseReview(const QJsonDocument& document, qint64 session, int pc, Review& review)
{
    const auto body = document.object();
    if (body.value("result").toString() != "success" || !body.value("review").isObject()) return QStringLiteral("invalid");
    const auto row = body.value("review").toObject();
    if ((!absent(row.value("session_id")) && integer(row.value("session_id")) != session) ||
            (!absent(row.value("pc_id")) && integer(row.value("pc_id")) != pc)) return QStringLiteral("changed");
    if (!absent(row.value("id"))) review.id = integer(row.value("id"));
    const qint64 rating = absent(row.value("rating")) ? 0 : integer(row.value("rating"));
    if (review.id < 0 || rating < 0 || rating > 5 ||
            (!absent(row.value("message")) && !row.value("message").isString()) ||
            (!absent(row.value("answer")) && !row.value("answer").isString())) return QStringLiteral("invalid");
    review.rating = int(rating);
    review.comment = row.value("message").toString();
    review.answer = row.value("answer").toString();
    return {};
}
}

// The account owns an in-flight save so navigation cannot replay it. Unsent
// edits live only as long as a page is observing this particular review.
class FogHubReviewEditor : public QObject
{
    Q_OBJECT
public:
    FogHubReviewEditor(FogHubAccount* account, qint64 id, int computer)
        : QObject(account), session(id), pc(computer), m_Account(account), m_Owner(account->m_UserId)
    {
        connect(account, &FogHubAccount::stateChanged, this, [this] {
            if (!current()) {
                retired = true;
                abort();
                deleteLater();
            }
        });
    }

    ~FogHubReviewEditor() override { abort(); }

    void attach() { ++m_Observers; }
    void detach(QObject* page)
    {
        --m_Observers;
        if (m_Initiator == page) {
            m_Initiator.clear();
            if (state == "checking" && !m_PendingWrite) {
                abort();
                setState(QStringLiteral("ready"));
            }
        }
        discardIfUnused();
    }

    void refresh()
    {
        if (m_Reply || !current()) return;
        if (m_PendingWrite) read(Stage::Review, QStringLiteral("verifying"));
        else read(Stage::Session, QStringLiteral("loading"));
    }

    void save(QObject* page)
    {
        if (!editable()) return;
        ratingError = rating.value < 1 || rating.value > 5;
        commentError = commentLength() > 2000;
        if (ratingError || commentError) {
            setState(QStringLiteral("ready"), ratingError ? QStringLiteral("rating") : QStringLiteral("comment"));
            return;
        }
        // Explicit saving endorses only the last remote values shown in the form.
        // Another change during the read can still introduce a new conflict.
        rating.conflict = comment.conflict = false;
        m_Initiator = page;
        read(Stage::Session, QStringLiteral("checking"));
    }

    bool editable() const { return current() && loaded && state == "ready" && !m_Reply && !m_PendingWrite; }
    int commentLength() const { return int(comment.value.toUcs4().size()); }

    void edited()
    {
        if (error == "rating" || error == "comment" || error == "validation" || error == "unconfirmed") {
            error = ratingError ? QStringLiteral("rating") : commentError ? QStringLiteral("comment") : QString();
        }
        emit changed();
    }

    const qint64 session;
    const int pc;
    Field<int> rating;
    Field<QString> comment;
    QString state = QStringLiteral("idle"), error, answer;
    bool retired = false, loaded = false, hasReview = false, ratingError = false, commentError = false;

signals:
    void changed();
    void completed(QObject* initiator);

private:
    enum class Stage { Session, Review, Submit };

    bool current() const {
        return !retired && m_Account && m_Account->state() == "signedIn" && m_Account->m_UserId == m_Owner;
    }

    void abort()
    {
        auto* reply = m_Reply.data();
        if (!reply) return;
        m_Reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }

    void discardIfUnused()
    {
        if (m_Observers || m_PendingWrite) return;
        retired = true;
        abort();
        deleteLater();
    }

    void setState(const QString& next, const QString& reason = {})
    {
        state = next;
        error = reason;
        emit changed();
    }

    void read(Stage stage, const QString& nextState)
    {
        QUrlQuery query;
        query.addQueryItem("id", QString::number(session));
        if (stage == Stage::Session) query.addQueryItem("fields", "id,pc_id,status");
        const auto endpoint = stage == Stage::Session ? FogHubAccount::ReadEndpoint::Session : FogHubAccount::ReadEndpoint::Review;
        watch(m_Account->getAuthenticated(endpoint, query), stage, nextState);
    }

    void watch(QNetworkReply* reply, Stage stage, const QString& nextState)
    {
        m_Reply = reply;
        connect(reply, &QNetworkReply::finished, this, [this, reply, stage] { complete(reply, stage); });
        setState(nextState);
    }

    void fail(const QString& reason)
    {
        if (m_PendingWrite) { setState(QStringLiteral("uncertain"), reason); return; }
        m_Initiator.clear();
        if (reason == "active" || reason == "changed" || reason == "forbidden" || reason == "missing") loaded = false;
        setState(loaded ? QStringLiteral("ready") : QStringLiteral("error"), reason);
    }

    void complete(QNetworkReply* reply, Stage stage)
    {
        if (reply != m_Reply || !current()) return;
        m_Reply.clear();
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 401) { m_Account->expireSession(); return; }
        const bool ok = status >= 200 && status < 300 && reply->error() == QNetworkReply::NoError;
        const auto doc = QJsonDocument::fromJson(reply->readAll());
        if (stage == Stage::Submit) posted(status, ok, doc);
        else if (!ok) fail(status >= 200 && status < 300 ? QStringLiteral("network") : requestError(status));
        else if (stage == Stage::Session) {
            const auto body = doc.object();
            const auto row = body.value("session").toObject();
            const qint64 id = integer(row.value("id")), machine = integer(row.value("pc_id")), rental = integer(row.value("status"));
            if (body.value("result").toString() != "success" || id <= 0 || machine <= 0) fail(QStringLiteral("invalid"));
            else if (id != session || machine != pc) fail(QStringLiteral("changed"));
            else if (rental != 2) fail(rental == 1 ? QStringLiteral("active") : QStringLiteral("invalid"));
            else read(Stage::Review, state);
        } else {
            Review remote;
            const auto problem = parseReview(doc, session, pc, remote);
            if (!problem.isEmpty()) fail(problem);
            else received(remote);
        }
        discardIfUnused();
    }

    bool matches(const Review& remote) const
    {
        return remote.id > 0 && remote.rating == rating.value && remote.comment == comment.value;
    }

    void merge(const Review& remote)
    {
        rating.merge(remote.rating);
        comment.merge(remote.comment);
        hasReview = remote.id > 0;
        answer = remote.answer;
        loaded = true;
    }

    void received(const Review& remote)
    {
        const bool saving = state == "checking" && m_Initiator;
        if ((saving || m_PendingWrite) && matches(remote)) { finish(remote); return; }
        merge(remote);
        if (m_PendingWrite) {
            m_PendingWrite = false;
            m_Initiator.clear();
            setState(QStringLiteral("ready"), QStringLiteral("unconfirmed"));
        } else if (saving && !rating.conflict && !comment.conflict) {
            if (matches(remote)) { finish(remote); return; }
            ratingError = rating.value < 1 || rating.value > 5;
            commentError = commentLength() > 2000;
            if (ratingError || commentError) {
                m_Initiator.clear();
                setState(QStringLiteral("ready"), ratingError ? QStringLiteral("rating") : QStringLiteral("comment"));
                return;
            }
            const QJsonObject body{{"id", session}, {"rating", rating.value}, {"message", comment.value}};
            m_PendingWrite = true;
            watch(m_Account->postOnce(FogHubAccount::WriteEndpoint::Review, body), Stage::Submit, QStringLiteral("saving"));
        } else {
            m_Initiator.clear();
            setState(QStringLiteral("ready"));
        }
    }

    void posted(int status, bool ok, const QJsonDocument& document)
    {
        Review remote;
        if (ok && parseReview(document, session, pc, remote).isEmpty() && matches(remote)) { finish(remote); return; }
        if (status == 404) {
            m_PendingWrite = false;
            fail(QStringLiteral("missing"));
            return;
        }
        if (status == 422 || status == 403 || status == 429) {
            m_PendingWrite = false;
            m_Initiator.clear();
            for (const auto& value : document.array()) {
                const auto field = value.toObject().value("field").toString();
                if (field == "rating") ratingError = true;
                if (field == "message") commentError = true;
            }
            const QString reason = ratingError ? QStringLiteral("rating") : commentError ? QStringLiteral("comment") :
                    status == 422 ? QStringLiteral("validation") : requestError(status);
            setState(QStringLiteral("ready"), reason);
        } else {
            read(Stage::Review, QStringLiteral("verifying"));
        }
    }

    void finish(const Review& remote)
    {
        auto page = m_Initiator;
        m_Initiator.clear();
        m_PendingWrite = false;
        merge(remote);
        state = QStringLiteral("ready");
        error.clear();
        emit completed(page);
        if (m_Account && m_Account->state() == "signedIn" && m_Account->m_UserId == m_Owner)
            emit m_Account->reviewSaved(session, pc);
    }

    QPointer<FogHubAccount> m_Account;
    const qint64 m_Owner;
    QPointer<QNetworkReply> m_Reply;
    QPointer<QObject> m_Initiator;
    bool m_PendingWrite = false;
    int m_Observers = 0;
};

FogHubReview::~FogHubReview() { detach(); }

void FogHubReview::detach()
{
    if (auto* editor = m_Editor.data()) {
        m_Editor.clear();
        disconnect(editor, nullptr, this, nullptr);
        editor->detach(this);
    }
    m_InputError.clear();
    m_Saved = false;
}

void FogHubReview::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    detach();
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::stateChanged, this, [this] { if (m_Account->state() != "signedIn") cancel(); });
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

qint64 FogHubReview::sessionId() const { return m_Editor ? m_Editor->session : 0; }
int FogHubReview::pcId() const { return m_Editor ? m_Editor->pc : 0; }
QString FogHubReview::state() const
{
    if (m_Saved) return QStringLiteral("saved");
    if (m_Editor) return m_Editor->state;
    return m_InputError.isEmpty() ? QStringLiteral("idle") : QStringLiteral("error");
}
QString FogHubReview::error() const { return m_Editor ? m_Editor->error : m_InputError; }
bool FogHubReview::loaded() const { return m_Editor && m_Editor->loaded; }
bool FogHubReview::hasReview() const { return m_Editor && m_Editor->hasReview; }
int FogHubReview::rating() const { return m_Editor ? m_Editor->rating.value : 0; }
QString FogHubReview::comment() const { return m_Editor ? m_Editor->comment.value : QString(); }
int FogHubReview::savedRating() const { return m_Editor ? m_Editor->rating.saved : 0; }
QString FogHubReview::savedComment() const { return m_Editor ? m_Editor->comment.saved : QString(); }
QString FogHubReview::answer() const { return m_Editor ? m_Editor->answer : QString(); }
int FogHubReview::commentLength() const { return m_Editor ? m_Editor->commentLength() : 0; }
bool FogHubReview::ratingConflict() const { return m_Editor && m_Editor->rating.conflict; }
bool FogHubReview::commentConflict() const { return m_Editor && m_Editor->comment.conflict; }
bool FogHubReview::ratingError() const { return m_Editor && m_Editor->ratingError; }
bool FogHubReview::commentError() const { return m_Editor && m_Editor->commentError; }

void FogHubReview::setRating(int value)
{
    if (!m_Editor || !m_Editor->editable() || value == rating()) return;
    m_Saved = false;
    m_Editor->rating.edit(value);
    m_Editor->ratingError = false;
    m_Editor->edited();
}

void FogHubReview::setComment(const QString& value)
{
    if (!m_Editor || !m_Editor->editable() || value == comment()) return;
    m_Saved = false;
    m_Editor->comment.edit(value);
    m_Editor->commentError = false;
    m_Editor->edited();
}

void FogHubReview::load(qint64 sessionId, int pcId)
{
    if (m_Editor && m_Editor->session == sessionId && m_Editor->pc == pcId) return;
    detach();
    if (!m_Account || m_Account->state() != "signedIn") m_InputError = QStringLiteral("session");
    else if (sessionId <= 0 || pcId <= 0) m_InputError = QStringLiteral("invalid");
    else {
        const auto editors = m_Account->findChildren<FogHubReviewEditor*>(QString(), Qt::FindDirectChildrenOnly);
        for (auto* editor : editors) {
            if (!editor->retired && editor->session == sessionId && editor->pc == pcId) { m_Editor = editor; break; }
        }
        if (!m_Editor) m_Editor = new FogHubReviewEditor(m_Account, sessionId, pcId);
        m_Editor->attach();
        connect(m_Editor, &FogHubReviewEditor::changed, this, &FogHubReview::changed);
        connect(m_Editor, &FogHubReviewEditor::completed, this, [this](QObject* initiator) {
            m_Saved = initiator == this;
            emit changed();
            if (m_Saved) emit saved();
        });
        if (m_Editor->state == "idle") { m_Editor->refresh(); return; }
    }
    emit changed();
}

void FogHubReview::refresh()
{
    if (!m_Editor) return;
    m_Saved = false;
    m_Editor->refresh();
}
void FogHubReview::save() { if (m_Editor && !m_Saved) m_Editor->save(this); }
void FogHubReview::useSaved()
{
    if (!m_Editor || !m_Editor->editable()) return;
    if (ratingConflict()) m_Editor->rating.edit(savedRating());
    if (commentConflict()) m_Editor->comment.edit(savedComment());
    m_Editor->edited();
}
void FogHubReview::cancel() { detach(); emit changed(); }

#include "foghubreview.moc"
