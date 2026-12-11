#include "foghubreview.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QJsonArray>
#include <QUrlQuery>
#include <QtTest>

namespace {
QByteArray storedToken;
constexpr qint64 sid = 7000000007;
constexpr int pc = 8;
QJsonObject session(int status = 2, qint64 id = sid, int machine = pc) {
    return {{"result", "success"}, {"session", QJsonObject{{"id", id}, {"pc_id", machine}, {"status", status}}}};
}
QJsonObject record(int rating = 0, QString comment = {}, QString answer = {}) {
    return {{"result", "success"}, {"review", QJsonObject{{"id", rating ? 123 : 0}, {"session_id", sid},
            {"pc_id", pc}, {"rating", rating}, {"message", comment}, {"answer", answer}}}};
}
struct Fixture {
    FogHubTest::Network net;
    FogHubAccount account{nullptr, &net};
    FogHubReview review;
    Fixture() { review.setAccount(&account); signIn(1); }
    void signIn(int owner) {
        account.login("sample", "test");
        net.latest->finish(200, {{"result", "success"}, {"token", "test-token"},
                                {"user", QJsonObject{{"id", owner}, {"login", "sample"}, {"balance", 100}}}});
    }
    void read(const QJsonObject& response) {
        QCOMPARE(net.latest->url().path(), QString("/gamer/session/view"));
        net.latest->finish(200, session());
        QCOMPARE(net.latest->url().path(), QString("/gamer/session/review"));
        QCOMPARE(QUrlQuery(net.latest->url()).queryItemValue("id"), QString::number(sid));
        QCOMPARE(net.method, QNetworkAccessManager::GetOperation);
        net.latest->finish(200, response);
    }
    void open(const QJsonObject& response = record()) {
        review.load(sid, pc);
        read(response);
        QCOMPARE(review.state(), QString("ready"));
    }
};
}

QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& token) { storedToken = token; }
void FogHubTokenStore::clear() { storedToken.clear(); }

class ReviewTest : public QObject {
    Q_OBJECT
private slots:
    void init() { storedToken.clear(); }

    void createAfterClosedCheckAndFreshReadPostsExactlyTheDraft() {
        Fixture f;
        QSignalSpy local(&f.review, &FogHubReview::saved);
        QSignalSpy global(&f.account, &FogHubAccount::reviewSaved);
        f.open();
        QVERIFY(!f.review.hasReview());
        f.review.setRating(4);
        f.review.setComment("  custom comment\n");
        f.review.save();
        f.read(record());
        QCOMPARE(f.net.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(f.net.latest->url().path(), QString("/gamer/session/review"));
        QCOMPARE(f.net.sent, QJsonObject({{"id", sid}, {"rating", 4}, {"message", "  custom comment\n"}}));
        auto* post = f.net.latest;
        f.review.save();
        f.review.refresh();
        QCOMPARE(f.net.latest, post);
        post->finish(200, record(4, "  custom comment\n"));
        QCOMPARE(f.review.state(), QString("saved"));
        QCOMPARE(local.count(), 1);
        QCOMPARE(global.count(), 1);
        QCOMPARE(global.at(0).at(0).toLongLong(), sid);
    }

    void newReviewCanHaveNullIdentityAndRatingButMustBelongToAnExactClosedSession() {
        Fixture f;
        for (const auto& wrong : {session(1), session(2, sid + 1), session(2, sid, pc + 9)}) {
            f.review.load(sid, pc);
            auto* before = f.net.latest;
            before->finish(200, wrong);
            QCOMPARE(f.review.state(), QString("error"));
            QVERIFY(!f.review.loaded());
            f.review.save();
            QCOMPARE(f.net.latest, before);
            f.review.cancel();
        }
        QJsonObject empty{{"id", QJsonValue::Null}, {"session_id", QJsonValue::Null}, {"pc_id", QJsonValue::Null},
                          {"rating", QJsonValue::Null}, {"message", QJsonValue::Null}, {"answer", QJsonValue::Null}};
        f.open({{"result", "success"}, {"review", empty}});
        QCOMPARE(f.review.rating(), 0);
        QVERIFY(!f.review.hasReview());
        QCOMPARE(f.review.comment(), QString());
        for (const auto* key : {"session_id", "pc_id", "rating", "message"}) {
            auto bad = empty;
            bad[key] = 100;
            f.review.refresh();
            f.read({{"result", "success"}, {"review", bad}});
            QVERIFY(f.review.error() == "invalid" || f.review.error() == "changed");
        }
    }

    void disjointEditsMergeBeforeSavingAndOwnerAnswerStaysReadOnly() {
        Fixture f;
        f.open(record(2, "original", "reply"));
        QVERIFY(f.review.hasReview());
        QCOMPARE(f.review.answer(), QString("reply"));
        f.review.setRating(4);
        f.review.load(sid, pc);
        QCOMPARE(f.review.rating(), 4);
        f.review.save();
        f.read(record(2, "edited elsewhere", "updated reply"));
        QCOMPARE(f.net.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(f.net.sent, QJsonObject({{"id", sid}, {"rating", 4}, {"message", "edited elsewhere"}}));
        QCOMPARE(f.review.answer(), QString("updated reply"));
    }

    void useSavedReplacesOnlyConflictedFieldsAndSecondSaveChecksAgain() {
        Fixture f;
        f.open(record(2, "old"));
        f.review.setRating(5);
        f.review.setComment("my comment");
        f.review.save();
        f.read(record(3, "old"));
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.review.state(), QString("ready"));
        QVERIFY(f.review.ratingConflict() && !f.review.commentConflict());
        QCOMPARE(f.review.savedRating(), 3);
        QCOMPARE(f.review.rating(), 5);
        f.review.useSaved();
        QCOMPARE(f.review.rating(), 3);
        QCOMPARE(f.review.comment(), QString("my comment"));
        QVERIFY(!f.review.ratingConflict());
        f.review.save();
        f.read(record(3, "new server text"));
        QVERIFY(f.review.commentConflict());
        f.review.save();
        f.read(record(3, "even newer"));
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.review.savedComment(), QString("even newer"));
        QVERIFY(f.review.commentConflict());
        f.review.save();
        f.read(record(3, "even newer"));
        QCOMPARE(f.net.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(f.net.sent.value("message").toString(), QString("my comment"));
    }

    void unicodeCodePointLimitAndServerFieldErrorsKeepTheDraft() {
        Fixture f;
        f.open();
        auto* before = f.net.latest;
        f.review.save();
        QCOMPARE(f.review.error(), QString("rating"));
        QVERIFY(f.review.ratingError());
        f.review.setRating(3);
        const auto limit = QString::fromUtf8("🎮").repeated(2000);
        f.review.setComment(limit + "!");
        QCOMPARE(f.review.commentLength(), 2001);
        f.review.save();
        QVERIFY(f.review.commentError());
        QCOMPARE(f.net.latest, before);
        f.review.setComment(limit);
        QCOMPARE(f.review.commentLength(), 2000);
        f.review.save(); f.read(record());
        QCOMPARE(f.net.method, QNetworkAccessManager::PostOperation);
        QJsonArray fields{QJsonObject{{"field", "message"}, {"message", "sample"}},
                          QJsonObject{{"field", "rating"}, {"message", "sample"}}};
        f.net.latest->finishJson(422, QJsonDocument(fields));
        QVERIFY(f.review.ratingError() && f.review.commentError());
        QCOMPARE(f.review.state(), QString("ready"));
        QCOMPARE(f.review.comment(), limit);
        f.review.setComment("");
        QVERIFY(f.review.ratingError() && !f.review.commentError());
        f.review.setRating(5);
        f.review.save(); f.read(record());
        QCOMPARE(f.net.sent, QJsonObject({{"id", sid}, {"rating", 5}, {"message", ""}}));
    }

    void navigationAbortsAnUnsubmittedSaveAndExpiredOwnerCannotMutate() {
        Fixture f;
        QSignalSpy global(&f.account, &FogHubAccount::reviewSaved);
        f.open();
        f.review.setRating(2);
        f.review.save();
        f.net.latest->finish(200, session());
        auto* late = f.net.latest;
        f.review.cancel();
        late->finish(200, record());
        QCOMPARE(f.net.latest, late);
        QCOMPARE(f.review.state(), QString("idle"));
        f.open();
        f.review.setRating(5);
        f.review.save(); f.read(record());
        auto* post = f.net.latest;
        f.account.logout();
        f.signIn(2);
        auto* signedIn = f.net.latest;
        post->finish(200, record(5));
        QCOMPARE(f.net.latest, signedIn);
        QCOMPARE(global.count(), 0);
        QCOMPARE(f.review.sessionId(), qint64(0));
        QCOMPARE(f.review.comment(), QString());
    }

    void ambiguousWriteIsCheckedAndDoesNotPopAReopenedEditor() {
        Fixture f;
        QSignalSpy local(&f.review, &FogHubReview::saved);
        QSignalSpy global(&f.account, &FogHubAccount::reviewSaved);
        f.open();
        f.review.setRating(5);
        f.review.save(); f.read(record());
        f.net.latest->finish(503);
        QCOMPARE(f.review.state(), QString("verifying"));
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.net.latest->finish(0);
        QCOMPARE(f.review.state(), QString("uncertain"));
        f.review.cancel();
        f.review.load(sid, pc);
        QCOMPARE(f.review.state(), QString("uncertain"));
        auto* previous = f.net.latest;
        f.review.save();
        QCOMPARE(f.net.latest, previous);
        f.review.refresh();
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.net.latest->finish(200, record(5));
        QCOMPARE(global.count(), 1);
        QCOMPARE(local.count(), 0);
        QCOMPARE(f.review.state(), QString("ready"));
        QVERIFY(f.review.hasReview());
    }

    void recheckNeverRepostsAndCanConfirmAnExistingIdenticalReview() {
        Fixture f;
        QSignalSpy saved(&f.review, &FogHubReview::saved);
        f.open(record(1, "old"));
        f.review.setRating(3);
        f.review.save(); f.read(record(1, "old"));
        f.net.latest->finish(200, record(4, "wrong receipt"));
        QCOMPARE(f.review.state(), QString("verifying"));
        auto* check = f.net.latest;
        check->finish(200, record(1, "old"));
        QCOMPARE(f.net.latest, check);
        QCOMPARE(f.review.error(), QString("unconfirmed"));
        QCOMPARE(f.review.rating(), 3);
        QCOMPARE(saved.count(), 0);
        f.review.save(); f.read(record(3, "old"));
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(saved.count(), 1);
    }

    void refreshFailureAndStaleReadsCannotOverwriteEditsOrAuthorizeAnActiveSession() {
        Fixture f;
        f.open(record(4, "old", "owner answer"));
        f.review.setComment("local");
        f.review.refresh();
        f.net.latest->finish(503);
        QVERIFY(f.review.loaded());
        QCOMPARE(f.review.state(), QString("ready"));
        QCOMPARE(f.review.comment(), QString("local"));
        QCOMPARE(f.review.error(), QString("service"));
        f.review.save();
        auto* check = f.net.latest;
        check->finish(200, session(1));
        QCOMPARE(f.net.latest, check);
        QVERIFY(!f.review.loaded());
        QCOMPARE(f.review.error(), QString("active"));
        f.review.refresh();
        auto* old = f.net.latest;
        f.review.load(sid + 1, pc);
        old->finish(401);
        QCOMPARE(f.account.state(), QString("signedIn"));
        QCOMPARE(f.review.sessionId(), sid + 1);
        QCOMPARE(f.review.comment(), QString());
        QCOMPARE(f.review.state(), QString("loading"));
    }

    void missingSessionIsADefinitiveRejectionAndUnauthorizedReadRevokesTheEditor() {
        Fixture f;
        f.open(record(2));
        f.review.setRating(5);
        f.review.save(); f.read(record(2));
        auto* post = f.net.latest;
        post->finish(404);
        QCOMPARE(f.net.latest, post);
        QCOMPARE(f.review.state(), QString("error"));
        QCOMPARE(f.review.error(), QString("missing"));
        QVERIFY(!f.review.loaded());
        f.review.refresh();
        f.net.latest->finish(401);
        QCOMPARE(f.account.state(), QString("signedOut"));
        QCOMPARE(f.review.state(), QString("idle"));
        QCOMPARE(f.review.sessionId(), qint64(0));
    }
};
QTEST_GUILESS_MAIN(ReviewTest)
#include "tst_foghubreview.moc"
