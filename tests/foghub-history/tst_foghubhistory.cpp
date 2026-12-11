#include "foghubhistory.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QJsonArray>
#include <QUrlQuery>
#include <QtTest>

namespace {
QByteArray storedToken;
QJsonObject row(int id, int pc, int game = 0) {
    return {{"id", id}, {"pc_id", pc}, {"game_id", game ? QJsonValue(game) : QJsonValue()},
            {"status", 2}, {"date_start", "15.03.2026 10:00:00"}, {"income_gamer", 1050}};
}
QJsonObject page(QJsonArray items, int current, int pages, int total) {
    return {{"items", items}, {"_meta", QJsonObject{{"currentPage",current},{"pageCount",pages},{"totalCount",total}}}};
}
struct Fixture {
    FogHubTest::Network network;
    FogHubAccount user{nullptr, &network};
    FogHubHistory history;
    Fixture() { history.setAccount(&user); }
    void signIn() {
        user.login("player","sample");
        network.latest->finish(200, {{"result","success"},{"token","sample-token"},
                       {"user",QJsonObject{{"id",1},{"balance",0},{"login","player"}}}});
    }
};
}
QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& token) { storedToken = token; }
void FogHubTokenStore::clear() { storedToken.clear(); }

class HistoryTest : public QObject {
    Q_OBJECT
private slots:
    void init() { storedToken.clear(); }
    void accountScopedPagesAndFilterErrors() {
        Fixture f;
        auto& h = f.history;
        h.loadPage(1, {});
        QVERIFY(!f.network.latest);
        QCOMPARE(h.listError(), QString("session"));
        f.signIn();
        QVariantMap filters{{"status",2},{"pc_id",7},{"game_id",15},
                            {"date_start","2026-03-01"},{"date_end","2026-03-31"}};
        h.loadPage(1, filters);
        QVERIFY(h.listBusy());
        const auto req = f.network.latest->request();
        QCOMPARE(req.url().host(), QString("foghub.ru"));
        QCOMPARE(req.url().path(), QString("/gamer/session"));
        QCOMPARE(req.rawHeader("Authorization"), QByteArray("Bearer sample-token"));
        QCOMPARE(req.attribute(QNetworkRequest::RedirectPolicyAttribute).toInt(), int(QNetworkRequest::ManualRedirectPolicy));
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QUrlQuery query(req.url());
        QVERIFY(!query.queryItemValue("fields").split(',').contains("has_review"));
        for (auto it = filters.begin(); it != filters.end(); ++it) QCOMPARE(query.queryItemValue(it.key()),it.value().toString());
        auto session = row(10,7,15);
        session.insert("unrequested_server_field", "sample");
        f.network.latest->finish(200, page({session},1,2,25));
        QCOMPARE(h.currentPage(),1);
        QCOMPARE(h.pageCount(),2);
        QCOMPARE(h.totalCount(),25);
        const auto item = h.rows().first().toMap();
        QCOMPARE(item.value("income_gamer").toLongLong(), qint64(1050));
        QVERIFY(!item.contains("unrequested_server_field"));
        h.loadPage(2,filters);
        f.network.latest->finish(503);
        QCOMPARE(h.currentPage(),1);
        QCOMPARE(h.listError(),QString("service"));
        h.loadPage(1,{{"date_start","2026-02-31"}});
        QCOMPARE(h.listError(),QString("invalid"));
        QVERIFY(h.rows().isEmpty());
    }
    void choicesScanAllUnfilteredPagesWithoutChangingList() {
        Fixture f;
        f.signIn();
        auto& h = f.history;
        h.loadPage(1,{{"pc_id",1}});
        auto* list = f.network.latest;
        h.loadChoices();
        auto first = row(10,1,3);
        f.network.latest->finish(200, page({first},1,2,2));
        QVERIFY(h.choicesBusy());
        QVERIFY(h.computers().isEmpty());
        const QUrlQuery query(f.network.latest->url());
        QCOMPARE(query.queryItemValue("page"),QString("2"));
        QCOMPARE(query.queryItemValue("per-page"),QString("100"));
        QVERIFY(!query.hasQueryItem("pc_id"));
        auto second = row(9,2,3);
        second["game_name"] = "Example";
        f.network.latest->finish(200, page({second},2,2,2));
        QCOMPARE(h.computers().size(),2);
        QCOMPARE(h.games().size(),1);
        QCOMPARE(h.games().first().toMap().value("name").toString(),QString("Example"));
        QVERIFY(h.listBusy());
        list->finish(200,page({first},1,1,1));
        QCOMPARE(h.rows().size(),1);
        h.loadChoices();
        f.network.latest->finish(200,page({first},1,2,2));
        f.network.latest->finish(200,page({first},2,2,2)); // Moving page boundary.
        // A retry may rescan; never publish the incomplete population.
        QVERIFY(h.choicesBusy() || !h.choicesError().isEmpty());
        QVERIFY(h.computers().size() != 1);
    }
    void detailValidatesIdentityAndReplacesStaleRequests() {
        Fixture f;
        f.signIn();
        auto& h = f.history;
        h.loadPage(1,{});
        auto* oldPage = f.network.latest;
        h.loadPage(1,{{"pc_id",3}});
        oldPage->finish(200,page({row(9,2)},1,1,1));
        QVERIFY(h.listBusy());
        QVERIFY(h.rows().isEmpty());
        f.network.latest->finish(200,page({row(8,3)},1,1,1));
        h.loadDetail(8,3);
        QCOMPARE(f.network.latest->url().path(),QString("/gamer/session/view"));
        f.network.latest->finish(200,{{"result","success"},{"session",row(8,2)}});
        QCOMPARE(h.detailError(),QString("invalid"));
        QVERIFY(h.detail().isEmpty());
        h.loadDetail(8,3);
        auto detail = row(8,3);
        detail["income_gamer"] = QJsonValue();
        detail["duration"] = 60;
        detail["use_bonus"] = true;
        detail["insecure"] = false;
        detail["has_review"] = false;
        f.network.latest->finish(200,{{"result","success"},{"session",detail}});
        QVERIFY(h.detailError().isEmpty());
        for (const auto* key : {"duration", "use_bonus", "insecure"})
            QVERIFY(!h.detail().contains(key));
        QCOMPARE(h.detail().value("has_review"), QVariant(false));
        QVERIFY(h.detail().value("income_gamer").isNull());
        h.loadDetail(9,3);
        f.network.latest->finish(404);
        QCOMPARE(h.detailError(),QString("missing"));
        QVERIFY(h.detail().isEmpty());
        QCOMPARE(h.rows().first().toMap().value("id").toInt(),8);
    }
    void visibleRowAndDetailProvideNamesBeforeFullDirectoryIsRequested() {
        Fixture f;
        f.signIn();
        auto& h = f.history;
        auto visible = row(10, 7, 4);
        visible["game_name"] = "Dota 2";
        h.loadPage(1, {{"game_id", 4}});
        f.network.latest->finish(200, page({visible}, 1, 1, 1));
        QCOMPARE(h.games(), QVariantList({QVariantMap{{"id", 4}, {"name", "Dota 2"}}}));
        QCOMPARE(h.computers().size(), 1);
        visible["pc_name"] = "Example PC";
        h.loadDetail(10, 7);
        f.network.latest->finish(200, {{"result", "success"}, {"session", visible}});
        QCOMPARE(h.computers(), QVariantList({QVariantMap{{"id", 7}, {"name", "Example PC"}}}));
        h.loadPage(1, {{"pc_id", 9}});
        f.network.latest->finish(200, page({}, 1, 0, 0));
        QCOMPARE(h.games().size(), 1);
        h.loadChoices();
        auto fresh = row(20, 2, 4);
        fresh["game_name"] = "Updated name";
        f.network.latest->finish(200, page({fresh}, 1, 2, 2));
        QVERIFY(h.choicesBusy());
        QCOMPARE(h.computers().first().toMap().value("id").toInt(), 7);
        QCOMPARE(h.games().first().toMap().value("name").toString(), QString("Dota 2"));
        f.network.latest->finish(503);
        QCOMPARE(h.games().first().toMap().value("name").toString(), QString("Dota 2"));
        h.loadChoices();
        f.network.latest->finish(200, page({fresh}, 1, 2, 2));
        f.network.latest->finish(200, page({row(19, 3)}, 2, 2, 2));
        QCOMPARE(h.games(), QVariantList({QVariantMap{{"id", 4}, {"name", "Updated name"}}}));
        QCOMPARE(h.computers().size(), 2);
        QCOMPARE(h.computers().last().toMap().value("id").toInt(), 3);
    }
    void unauthorizedDuringRefreshClearsAllLanesAndAbortsAccountRefresh() {
        Fixture f;
        f.signIn();
        auto& h = f.history;
        h.loadPage(1,{});
        f.network.latest->finish(200,page({row(8,3)},1,1,1));
        f.user.refresh();
        auto* profile = f.network.latest;
        h.loadChoices();
        auto* choices = f.network.latest;
        h.loadDetail(8,3);
        f.network.latest->finish(403);
        QCOMPARE(h.detailError(), QString("forbidden"));
        QCOMPARE(f.user.state(), QString("signedIn"));
        QCOMPARE(h.rows().size(), 1);
        QVERIFY(h.choicesBusy() && f.user.busy());
        h.loadDetail(8,3);
        f.network.latest->finish(401);
        choices->finish(200,page({row(9,4)},1,1,1));
        profile->finish(200,{{"result","success"},{"user",QJsonObject{{"id",1},{"login","player"},{"balance",1}}}});
        QCOMPARE(f.user.state(),QString("signedOut"));
        QVERIFY(!h.detailBusy() && !h.choicesBusy() && !f.user.busy());
        QVERIFY(h.rows().isEmpty() && h.computers().isEmpty() && h.detail().isEmpty());
        QVERIFY(storedToken.isEmpty());
        h.loadPage(1,{});
        QCOMPARE(h.listError(),QString("session"));
    }
    void restoredAccountCanStartHistoryFromStateChanged() {
        storedToken = "sample-token";
        FogHubTest::Network network;
        FogHubAccount user(nullptr, &network);
        FogHubHistory history;
        connect(&user, &FogHubAccount::stateChanged, &history, [&]() {
            if (user.state() == "signedIn") history.loadPage(1, {});
        });
        history.setAccount(&user);
        QCOMPARE(user.state(),QString("restoring"));
        network.latest->finish(200,{{"result","success"},{"user",QJsonObject{{"id",1},{"balance",0},{"login","player"}}}});
        QVERIFY(history.listBusy());
        QCOMPARE(network.latest->url().path(),QString("/gamer/session"));
        network.latest->finish(200,page({},1,0,0));
        QCOMPARE(history.currentPage(),1);
        QCOMPARE(history.totalCount(),0);
    }
    void rebindAndDestroyOwnerDiscardStaleUnauthorizedReply() {
        Fixture f;
        f.signIn();
        f.history.loadChoices();
        auto* stale = f.network.latest;
        FogHubTest::Network otherNetwork;
        {
            FogHubAccount other(nullptr, &otherNetwork);
            f.history.setAccount(&other);
            stale->finish(401);
            QCOMPARE(other.state(),QString("restoring"));
            otherNetwork.latest->finish(200,{{"result","success"},{"user",QJsonObject{{"id",2},{"balance",0},{"login","other"}}}});
            f.history.loadPage(1,{});
            otherNetwork.latest->finish(200,page({row(30,4)},1,1,1));
            f.history.loadDetail(30,4);
            QCOMPARE(f.history.rows().size(),1);
        }
        QVERIFY(!f.history.account() && !f.history.detailBusy() && f.history.rows().isEmpty());
        otherNetwork.latest->finish(200,{{"result","success"},{"session",row(30,4)}});
        QVERIFY(f.history.detail().isEmpty());
    }
    void badPaginationCannotWrapAroundToAnEmptyResult() {
        Fixture f;
        f.signIn();
        f.history.loadPage(1,{});
        f.network.latest->finish(200,{{"items",QJsonArray{}},{"_meta",QJsonObject{
                {"currentPage",1},{"pageCount",0},{"totalCount",4294967296.0}}}});
        QCOMPARE(f.history.listError(),QString("invalid"));
        QCOMPARE(f.history.currentPage(),0);
    }
};
QTEST_GUILESS_MAIN(HistoryTest)
#include "tst_foghubhistory.moc"
