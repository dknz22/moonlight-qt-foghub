#include "foghubrentalend.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QUrlQuery>
#include <QtTest>

namespace {
QByteArray storedToken;
constexpr qint64 sessionId = 7000000007;
constexpr int pcId = 8;
QJsonObject profile(int owner, int balance) {
    return {{"id", owner}, {"login", "sample"}, {"balance", balance}};
}
QJsonObject report(int status, qint64 id = sessionId, int pc = pcId) {
    return {{"result", "success"}, {"session", QJsonObject{{"id", id}, {"pc_id", pc}, {"status", status}}}};
}
struct Fixture {
    FogHubTest::Network network;
    FogHubAccount account{nullptr, &network};
    FogHubRentalEnd end;
    Fixture() { end.setAccount(&account); signIn(1); }
    void signIn(int owner) {
        account.login("sample", "test");
        network.latest->finish(200, {{"result", "success"}, {"user", profile(owner, 1000)}, {"token", "test-token"}});
    }
    void approve(FogHubRentalEnd& page) {
        page.prepare(sessionId, pcId);
        page.confirm(sessionId, pcId);
        QCOMPARE(page.state(), QString("checking"));
        QCOMPARE(network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(network.latest->url().path(), QString("/gamer/session/view"));
        QCOMPARE(QUrlQuery(network.latest->url()).queryItemValue("id"), QString::number(sessionId));
        network.latest->finish(200, report(1));
        QCOMPARE(page.state(), QString("ending"));
        QCOMPARE(network.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(network.latest->url().path(), QString("/gamer/session/close"));
        QCOMPARE(network.sent, QJsonObject({{"id", sessionId}}));
    }
};
}

QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& token) { storedToken = token; }
void FogHubTokenStore::clear() { storedToken.clear(); }

class RentalEndTest : public QObject {
    Q_OBJECT
private slots:
    void init() { storedToken.clear(); }
    void confirmationValidatesExactTargetAndRefreshesPastAnOlderProfileRead() {
        Fixture f;
        QSignalSpy ended(&f.account, &FogHubAccount::rentalEnded);
        auto* before = f.network.latest;
        f.end.prepare(sessionId, pcId);
        f.end.confirm(sessionId + 1, pcId);
        f.end.confirm(sessionId, pcId + 1);
        QCOMPARE(f.network.latest, before);
        f.account.refresh();
        auto* previous = f.network.latest;
        f.approve(f.end);
        auto* post = f.network.latest;
        f.end.confirm(sessionId, pcId);
        f.end.checkStatus();
        QCOMPARE(f.network.latest, post);
        QVERIFY(post->request().attribute(QNetworkRequest::DoNotBufferUploadDataAttribute).toBool());
        QCOMPARE(post->request().rawHeader("Authorization"), QByteArray("Bearer test-token"));
        post->finish(200, report(2));
        QCOMPARE(f.end.state(), QString("closed"));
        QCOMPARE(ended.count(), 1);
        QCOMPARE(ended.at(0).at(0).toLongLong(), sessionId);
        QCOMPARE(ended.at(0).at(1).toInt(), pcId);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/user/me"));
        previous->finish(200, {{"result", "success"}, {"user", profile(1, 1200)}});
        QCOMPARE(f.account.balanceKopecks(), qint64(1000));
        f.network.latest->finish(200, {{"result", "success"}, {"user", profile(1, 750)}});
        QCOMPARE(f.account.balanceKopecks(), qint64(750));
    }

    void cancellationRetargetAndLogoutInvalidatePreflight() {
        Fixture f;
        auto* initial = f.network.latest;
        f.end.prepare(0, pcId);
        QCOMPARE(f.end.error(), QString("invalid"));
        f.end.prepare(sessionId, 0);
        QCOMPARE(f.end.error(), QString("invalid"));
        f.end.prepare(sessionId, pcId);
        f.end.cancel();
        f.end.confirm(sessionId, pcId);
        QCOMPARE(f.network.latest, initial);
        f.end.prepare(sessionId, pcId);
        f.end.confirm(sessionId, pcId);
        auto* abandoned = f.network.latest;
        f.end.prepare(sessionId + 1, pcId);
        abandoned->finish(200, report(1));
        QCOMPARE(f.end.state(), QString("ready"));
        QCOMPARE(f.end.sessionId(), sessionId + 1);
        QCOMPARE(f.network.latest, abandoned);
        f.end.confirm(sessionId + 1, pcId);
        auto* previous = f.network.latest;
        f.account.logout();
        f.signIn(2);
        auto* signedIn = f.network.latest;
        previous->finish(401);
        previous->finish(200, report(1, sessionId + 1));
        QCOMPARE(f.network.latest, signedIn);
        QCOMPARE(f.account.state(), QString("signedIn"));
        QCOMPARE(f.end.state(), QString("idle"));
        QCOMPARE(f.end.sessionId(), qint64(0));
    }

    void malformedOrClosedPreflightNeverSendsAWrite() {
        Fixture f;
        QSignalSpy ended(&f.account, &FogHubAccount::rentalEnded);
        for (const auto& wrong : {report(1, sessionId + 1), report(2, sessionId, pcId + 1), report(0),
                                  QJsonObject{{"result", "failure"}, {"session", report(1).value("session")}},
                                  QJsonObject{{"result", "success"}, {"session", QJsonObject{{"id", 1.5}}}}}) {
            f.end.prepare(sessionId, pcId);
            f.end.confirm(sessionId, pcId);
            auto* before = f.network.latest;
            before->finish(200, wrong);
            QCOMPARE(f.end.state(), QString("error"));
            QCOMPARE(f.network.latest, before);
            QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
            QCOMPARE(ended.count(), 0);
            f.end.cancel();
        }
        f.end.prepare(sessionId, pcId);
        f.end.confirm(sessionId, pcId);
        f.network.latest->finish(200, report(2));
        QCOMPARE(f.end.state(), QString("closed"));
        QCOMPARE(f.end.error(), QString("alreadyClosed"));
        QCOMPARE(ended.count(), 1);
        auto* profileRead = f.network.latest;
        QCOMPARE(profileRead->url().path(), QString("/gamer/user/me"));
        f.end.cancel();
        f.end.prepare(sessionId, pcId);
        f.end.confirm(sessionId, pcId);
        QCOMPARE(f.network.latest, profileRead);
        QCOMPARE(ended.count(), 1);
    }

    void twoScreensObserveOneSubmissionAfterLeavingTheOriginatingScreen() {
        Fixture f;
        QSignalSpy ended(&f.account, &FogHubAccount::rentalEnded);
        FogHubTest::Reply* post;
        {
            FogHubRentalEnd first;
            first.setAccount(&f.account);
            f.approve(first);
            post = f.network.latest;
            f.end.prepare(sessionId, pcId);
            QCOMPARE(f.end.state(), QString("ending"));
            f.end.confirm(sessionId, pcId);
            f.end.cancel();
            QCOMPARE(f.network.latest, post);
        }
        post->finish(200, report(2, sessionId + 1));
        auto* verify = f.network.latest;
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(verify->url().path(), QString("/gamer/session/view"));
        QCOMPARE(QUrlQuery(verify->url()).queryItemValue("id"), QString::number(sessionId));
        f.end.prepare(sessionId, pcId);
        QCOMPARE(f.end.state(), QString("verifying"));
        verify->finish(200, report(2));
        QCOMPARE(f.end.state(), QString("closed"));
        QCOMPARE(ended.count(), 1);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/user/me"));
    }

    void uncertainWriteCanOnlyBeCheckedUntilFreshConfirmation() {
        Fixture f;
        QSignalSpy ended(&f.account, &FogHubAccount::rentalEnded);
        f.approve(f.end);
        f.network.latest->finish(0);
        QCOMPARE(f.end.state(), QString("verifying"));
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        f.network.latest->finish(503);
        QCOMPARE(f.end.state(), QString("uncertain"));
        auto* unavailable = f.network.latest;
        f.end.confirm(sessionId, pcId);
        f.end.cancel();
        f.end.prepare(sessionId, pcId);
        f.end.confirm(sessionId, pcId);
        QCOMPARE(f.network.latest, unavailable);
        f.end.checkStatus();
        auto* check = f.network.latest;
        f.end.checkStatus();
        QCOMPARE(f.network.latest, check);
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        check->finish(200, report(1));
        QCOMPARE(f.end.state(), QString("ready"));
        QCOMPARE(f.end.error(), QString("active"));
        QCOMPARE(f.network.latest, check);
        QCOMPARE(ended.count(), 0);
        f.approve(f.end);
        f.network.latest->finish(500);
        f.network.latest->finish(200, report(2));
        QCOMPARE(ended.count(), 1);
    }

    void aDefiniteDenialAndAnExpiredLoginAreDistinct() {
        Fixture f;
        QSignalSpy ended(&f.account, &FogHubAccount::rentalEnded);
        f.approve(f.end);
        f.network.latest->finish(403);
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        f.network.latest->finish(403);
        QCOMPARE(f.end.state(), QString("error"));
        QCOMPARE(f.end.error(), QString("forbidden"));
        QCOMPARE(f.account.state(), QString("signedIn"));
        f.end.cancel();
        f.approve(f.end);
        f.network.latest->finish(401);
        QCOMPARE(f.account.state(), QString("signedOut"));
        QCOMPARE(f.end.sessionId(), qint64(0));
        QCOMPARE(ended.count(), 0);
    }

    void anAccountSwitchDiscardsTheOldReceipt() {
        Fixture f;
        QSignalSpy ended(&f.account, &FogHubAccount::rentalEnded);
        f.approve(f.end);
        auto* prior = f.network.latest;
        f.account.logout();
        f.signIn(2);
        auto* latest = f.network.latest;
        prior->finish(200, report(2));
        QCOMPARE(f.network.latest, latest);
        QCOMPARE(ended.count(), 0);
        QCOMPARE(f.end.state(), QString("idle"));
        QCOMPARE(f.account.balanceKopecks(), qint64(1000));
    }
};
QTEST_GUILESS_MAIN(RentalEndTest)
#include "tst_foghubrentalend.moc"
