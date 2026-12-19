#include "foghubaccount.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QtTest>

namespace {
QByteArray storedToken;

using FogHubTest::Network;
using FogHubTest::Reply;

QJsonObject profile() {
    return {{"id", 42}, {"login", "player"}, {"balance", -1234}};
}
QJsonObject success() {
    return {{"result", "success"}, {"token", "synthetic-bearer"}, {"user", profile()}};
}
QJsonObject challenge(int seconds = 300) {
    return {{"result", "2fa_required"}, {"requires_2fa", true},
            {"two_factor_token", "synthetic-challenge"}, {"expires_in", seconds}};
}
}

QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& token) { storedToken = token; }
void FogHubTokenStore::clear() { storedToken.clear(); }

class AccountTest : public QObject {
    Q_OBJECT
private slots:
    void init() { storedToken.clear(); }

    void catalogReadsFollowLoginAndLogout() {
        Network network;
        FogHubAccount account(nullptr, &network);
        const QStringList routes{"game?mode=1&page=2", "game/search?q=Grand%20Theft%20Auto%20VI", "game/view?id=61"};
        for (int step = 0; step < 3; ++step) {
            if (step == 1) {
                account.login("player", "synthetic");
                network.latest->finish(200, success());
            } else if (step == 2) {
                account.logout();
            }
            for (const auto& route : routes) {
                QVERIFY(account.getGameCatalog(route));
                const auto request = network.latest->request();
                QCOMPARE(network.method, QNetworkAccessManager::GetOperation);
                QCOMPARE(request.url().toEncoded(), "https://foghub.ru/gamer/" + route.toUtf8());
                QCOMPARE(request.hasRawHeader("Authorization"), step == 1);
                if (step == 1) QCOMPARE(request.rawHeader("Authorization"), QByteArray("Bearer synthetic-bearer"));
                network.latest->finish(200);
            }
            QVERIFY(!account.getGameCatalog("//example.com/game"));
            QVERIFY(!account.getGameCatalog("pc/view?id=61"));
        }
    }

    void gameBookmarks() {
        Network network;
        FogHubAccount account(nullptr, &network);
        QSignalSpy saved(&account, &FogHubAccount::gameFavoriteChanged);
        QSignalSpy failed(&account, &FogHubAccount::gameFavoriteFailed);
        account.setGameFavorite(31, true);
        QVERIFY(!network.latest);
        account.login("player", "synthetic");
        network.latest->finish(200, success());
        account.setGameFavorite(31, true);
        auto* first = network.latest;
        QCOMPARE(network.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(first->url().path(), QString("/gamer/game/favorite"));
        QCOMPARE(first->request().rawHeader("Authorization"), QByteArray("Bearer synthetic-bearer"));
        QCOMPARE(network.sent, QJsonObject({{"id", 31}}));
        account.setGameFavorite(31, false);
        QCOMPARE(network.latest, first);
        QVERIFY(account.pendingGameFavorites().contains(31));
        first->finish(200, {{"result","success"}, {"is_favorite",true}});
        QCOMPARE(saved.count(), 1);
        QVERIFY(account.pendingGameFavorites().isEmpty());
        account.setGameFavorite(31, false);
        QCOMPARE(network.sent, QJsonObject({{"id",31}, {"remove",true}}));
        network.latest->finish(200, {{"result","success"}, {"is_favorite",true}});
        QCOMPARE(failed.count(), 1);
        account.setGameFavorite(31, false);
        network.latest->finish(200, {{"result","success"}, {"is_favorite",false}});
        QCOMPARE(saved.count(), 2);
        account.setGameFavorite(32, true);
        auto* late = network.latest;
        account.setGameFavorite(33, true);
        network.latest->finish(401);
        QCOMPARE(account.state(), QString("signedOut"));
        QVERIFY(account.pendingGameFavorites().isEmpty());
        late->finish(200, {{"result","success"}, {"is_favorite",true}});
        QCOMPARE(saved.count(), 2);
    }

    void signInRefreshAndLogout() {
        Network network;
        FogHubAccount account(nullptr, &network);
        account.login(" player ", " sample password ");
        QVERIFY(account.busy());
        QCOMPARE(network.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(network.latest->url().toString(), QString("https://foghub.ru/gamer/user/login"));
        QCOMPARE(network.sent.value("login").toString(), QString("player"));
        QCOMPARE(network.sent.value("password").toString(), QString(" sample password "));
        QVERIFY(!network.latest->request().hasRawHeader("Authorization"));
        QCOMPARE(network.latest->request().attribute(QNetworkRequest::RedirectPolicyAttribute).toInt(),
                 int(QNetworkRequest::ManualRedirectPolicy));
        network.latest->finish(200, success());
        QCOMPARE(account.state(), QString("signedIn"));
        QCOMPARE(account.userName(), QString("player"));
        QCOMPARE(account.balanceKopecks(), qint64(-1234));
        QCOMPARE(storedToken, QByteArray("synthetic-bearer"));
        account.refresh();
        QCOMPARE(network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(network.latest->url().path(), QString("/gamer/user/me"));
        QCOMPARE(network.latest->request().rawHeader("Authorization"), QByteArray("Bearer synthetic-bearer"));
        network.latest->finish(503);
        QCOMPARE(account.state(), QString("signedIn"));
        QCOMPARE(account.error(), QString("service"));
        account.refresh();
        Reply* pending = network.latest;
        account.logout();
        pending->finish(200, {{"result", "success"}, {"user", profile()}});
        QCOMPARE(account.state(), QString("signedOut"));
        QVERIFY(account.userName().isEmpty());
        QVERIFY(storedToken.isEmpty());
    }

    void twoFactorRetriesAndCancellation() {
        Network network;
        FogHubAccount account(nullptr, &network);
        account.login("player", "synthetic");
        network.latest->finish(200, challenge());
        QCOMPARE(account.state(), QString("codeRequired"));
        QVERIFY(storedToken.isEmpty());
        account.confirmCode(" 012345 ");
        QCOMPARE(network.latest->url().path(), QString("/gamer/user/login-2fa"));
        QCOMPARE(network.sent, QJsonObject({{"code", "012345"}, {"two_factor_token", "synthetic-challenge"}}));
        network.latest->finish(401);
        QCOMPARE(account.error(), QString("code"));
        QCOMPARE(account.state(), QString("codeRequired"));
        account.confirmCode("012345");
        network.latest->finish(429);
        QCOMPARE(account.state(), QString("signedOut"));
        QCOMPARE(account.error(), QString("limited"));
        account.login("player", "synthetic");
        network.latest->finish(200, challenge());
        account.confirmCode("012345");
        Reply* pending = network.latest;
        account.cancelCode();
        pending->finish(200, success());
        QCOMPARE(account.state(), QString("signedOut"));
        QVERIFY(storedToken.isEmpty());
        account.login("player", "synthetic");
        network.latest->finish(200, challenge());
        account.confirmCode("012345");
        network.latest->finish(200, success());
        QCOMPARE(account.state(), QString("signedIn"));
    }

    void challengeExpires() {
        Network network;
        FogHubAccount account(nullptr, &network);
        account.login("player", "synthetic");
        network.latest->finish(200, challenge(1));
        QTRY_COMPARE_WITH_TIMEOUT(account.state(), QString("signedOut"), 2000);
        QCOMPARE(account.error(), QString("expired"));
    }

    void challengeHonorsServerLifetimeWithOptionalFlag() {
        Network network;
        FogHubAccount account(nullptr, &network);
        auto next = challenge(600);
        next.remove("requires_2fa");
        account.login("player", "synthetic");
        network.latest->finish(200, next);
        QCOMPARE(account.state(), QString("codeRequired"));
        // Inspect the scheduled expiry so the suite does not wait ten minutes.
        auto* expiry = account.findChild<QTimer*>(QString(), Qt::FindDirectChildrenOnly);
        QVERIFY(expiry);
        QCOMPARE(expiry->interval(), 600000);
        account.cancelCode();
        next["requires_2fa"] = false;
        account.login("player", "synthetic");
        network.latest->finish(200, next);
        QCOMPARE(account.state(), QString("signedOut"));
        QCOMPARE(account.error(), QString("invalid"));
    }

    void restoreSurvivesNetworkFailureButRejectsRevokedSession() {
        storedToken = "synthetic-bearer";
        Network network;
        FogHubAccount account(nullptr, &network);
        QTRY_VERIFY(network.latest);
        QCOMPARE(account.state(), QString("restoring"));
        network.latest->finish(0);
        QCOMPARE(account.error(), QString("network"));
        QVERIFY(!storedToken.isEmpty());
        account.refresh();
        network.latest->finish(200, {{"result", "success"}, {"user", profile()}});
        QCOMPARE(account.state(), QString("signedIn"));
        account.refresh();
        network.latest->finish(403);
        QCOMPARE(account.state(), QString("signedIn"));
        QCOMPARE(account.error(), QString("forbidden"));
        QCOMPARE(storedToken, QByteArray("synthetic-bearer"));
        account.refresh();
        network.latest->finish(401);
        QCOMPARE(account.state(), QString("signedOut"));
        QCOMPARE(account.error(), QString("session"));
        QVERIFY(storedToken.isEmpty());
    }

    void invalidResponsesCannotCreateSession() {
        Network network;
        FogHubAccount account(nullptr, &network);
        account.login("player", "synthetic");
        network.latest->finish(401);
        QCOMPARE(account.error(), QString("credentials"));
        for (const auto& entry : {QString("token"), QString("user"), QString("token_type")}) {
            QJsonObject broken = success();
            if (entry == "token") broken[entry] = QStringLiteral("bad\nheader");
            else if (entry == "user") broken[entry] = QJsonObject{{"id", 42}, {"login", "player"}, {"balance", 1.5}};
            else broken[entry] = QStringLiteral("Basic");
            account.login("player", "synthetic");
            network.latest->finish(200, broken);
            QCOMPARE(account.error(), QString("invalid"));
            QCOMPARE(account.state(), QString("signedOut"));
            QVERIFY(storedToken.isEmpty());
        }
        account.login("player", "synthetic");
        network.latest->finish(302, success());
        QVERIFY(storedToken.isEmpty());
        QCOMPARE(account.state(), QString("signedOut"));
    }
};
QTEST_GUILESS_MAIN(AccountTest)
#include "tst_foghubaccount.moc"
