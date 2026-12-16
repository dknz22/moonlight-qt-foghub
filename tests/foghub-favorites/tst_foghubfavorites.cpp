#include "foghubfavorites.h"
#include "foghubaccount.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QJsonArray>
#include <QUrlQuery>
#include <QtTest>

QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

namespace {
QJsonObject row(int id) { return {{"id", id}, {"name", QString::number(id)}}; }
QJsonObject page(QJsonArray rows, int page = 1, int pages = 1, int total = 1) {
    return {{"items", rows}, {"_meta", QJsonObject{{"currentPage", page}, {"pageCount", pages}, {"totalCount", total}}}};
}
QJsonObject detail(int id, bool favorite = false, QJsonValue note = QJsonValue::Null) {
    return {{"result", "success"}, {"pc", row(id)}, {"is_favorite", favorite}, {"favorite_comment", note}};
}
struct Fixture {
    FogHubTest::Network net;
    FogHubAccount account{nullptr, &net};
    FogHubFavorites& fav = *FogHubFavorites::attach(&account);
    Fixture() { login(1); }
    void login(int id) {
        account.login("sample", "test");
        net.latest->finish(200, {{"result", "success"}, {"token", "test-token"},
            {"user", QJsonObject{{"id", id}, {"login", "sample"}, {"balance", 0}}}});
    }
    void open(int id, bool favorite = false, const QString& note = {}) {
        fav.openEditor(id);
        QCOMPARE(net.latest->url().path(), "/gamer/pc/view");
        QCOMPARE(QUrlQuery(net.latest->url()).queryItemValue("id"), QString::number(id));
        QCOMPARE(net.method, QNetworkAccessManager::GetOperation);
        net.latest->finish(200, detail(id, favorite, note));
        QCOMPARE(fav.editorState(), "ready");
    }
    void post(int id, bool previous, const QString& previousNote, const QJsonObject& expected) {
        net.latest->finish(200, detail(id, previous, previousNote));
        QCOMPARE(net.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(net.latest->url().path(), "/gamer/pc/favorite");
        QCOMPARE(net.sent, expected);
    }
};
}

class FavoritesTest : public QObject {
    Q_OBJECT
private slots:
    void completePrivateListNormalizesAndPublishesAtomically() {
        Fixture f;
        QCOMPARE(f.account.favorites(), &f.fav);
        QCOMPARE(FogHubFavorites::attach(&f.account), &f.fav);
        f.fav.loadList(12, " hello ");
        QCOMPARE(f.fav.listState(), "loading");
        auto* first = f.net.latest;
        const QUrlQuery query(first->url());
        QCOMPARE(first->url().path(), "/gamer/pc");
        QCOMPARE(first->request().rawHeader("Authorization"), "Bearer test-token");
        QCOMPARE(query.queryItemValue("mode"), "4");
        QCOMPARE(query.queryItemValue("gameId"), "12");
        QCOMPARE(query.queryItemValue("expand"), "games");
        QVERIFY(query.queryItemValue("fields").contains("games.launcher_type"));
        QCOMPARE(query.queryItemValue("name"), "hello");
        QCOMPARE(query.queryItemValue("per-page"), "100");
        auto pc = row(9);
        pc["region"] = 2;
        QVERIFY(query.queryItemValue("fields").split(',').contains("merchant"));
        pc["merchant"] = " Karahun ";
        pc["region_name"] = " Area ";
        pc["price"] = 1255;
        pc["ping"] = 0;
        pc["rating_total"] = 4.5;
        pc["rating_hardware"] = 3.25;
        pc["games"] = QJsonArray{QJsonObject{{"game_id", 9}, {"launcher_type", "Epic"}},
                                 QJsonObject{{"game_id", 12}, {"launcher_type", "Steam"}}};
        pc["resolution_text"] = "FHD|2K";
        pc["virtual_display"] = true;
        pc["microphone"] = true;
        pc["streaming_microphone"] = false;
        pc["booking"] = QJsonObject{{"enabled", true}, {"can_book", false}};
        first->finish(200, page({pc}, 1, 2, 2));
        QVERIFY(f.fav.items().isEmpty());
        QCOMPARE(f.fav.membership(9), "unknown");
        QCOMPARE(QUrlQuery(f.net.latest->url()).queryItemValue("page"), "2");
        f.net.latest->finish(200, page({row(8)}, 2, 2, 2));
        QCOMPARE(f.fav.listState(), "ready");
        const auto item = f.fav.items().first().toMap();
        QCOMPARE(item["merchant"].toString(), "Karahun");
        QCOMPARE(item["price"].toDouble(), 12.55);
        QCOMPARE(item["ping"].toInt(), 4);
        QCOMPARE(item["hardwareRating"].toDouble(), 3.25);
        QCOMPARE(item["launcher"].toString(), "Steam");
        QCOMPARE(item["resolution"].toString(), "FHD|2K");
        QVERIFY(item["virtualDisplay"].toBool() && item["bookingEnabled"].toBool());
        QCOMPARE(item["microphone"], QVariant(false));
        QCOMPARE(f.fav.regions().first().toMap()["name"].toString(), "Area");
        QCOMPARE(f.fav.membership(9), "yes");
        QCOMPARE(f.fav.membership(7), "unknown");
        f.fav.loadList(0, "");
        QVERIFY(!QUrlQuery(f.net.latest->url()).hasQueryItem("expand"));
        QVERIFY(f.fav.items().isEmpty());
        f.net.latest->finish(200, page({}, 1, 0, 0));
        QCOMPARE(f.fav.membership(9), "no");
    }
    void driftIsVerifiedAndUnstableScanNeverPublishes() {
        Fixture f;
        f.fav.loadList(0, "");
        f.net.latest->finish(200, page({row(6)}, 1, 2, 2));
        f.net.latest->finish(200, page({row(6)}, 2, 2, 2));
        QCOMPARE(QUrlQuery(f.net.latest->url()).queryItemValue("sort"), "id");
        f.net.latest->finish(200, page({row(5), row(6)}, 1, 1, 2));
        QCOMPARE(f.fav.items().at(0).toMap()["id"].toInt(), 6);
        QCOMPARE(f.fav.items().at(1).toMap()["id"].toInt(), 5);
        f.fav.loadList(0, "");
        f.net.latest->finish(200, page({row(7)}, 1, 1, 2));
        f.net.latest->finish(200, page({row(7)}, 1, 1, 2));
        QCOMPARE(f.fav.listError(), "unstable");
        QCOMPARE(f.fav.items().size(), 2);
    }
    void addEmptyAndConfirmDelete() {
        Fixture f;
        QSignalSpy saved(&f.fav, &FogHubFavorites::saved);
        f.open(3);
        f.fav.save();
        f.post(3, false, {}, {{"id", 3}, {"comment", ""}});
        auto* post = f.net.latest;
        f.fav.save();
        f.fav.remove();
        QCOMPARE(f.net.latest, post);
        post->finish(200, {{"result", "success"}, {"is_favorite", true}});
        QCOMPARE(f.fav.editorState(), "verifying");
        f.net.latest->finish(200, detail(3, true));
        QCOMPARE(saved.count(), 1);
        QCOMPARE(f.fav.membership(3), "yes");
        f.open(3, true);
        f.fav.remove();
        f.post(3, true, {}, {{"id", 3}, {"remove", true}});
        f.net.latest->finish(200, {{"result", "success"}, {"is_favorite", false}});
        QCOMPARE(f.fav.membership(3), "no");
        QCOMPARE(saved.count(), 2);
    }
    void externalEditRequiresFreshConsentEvenForRemoval() {
        Fixture f;
        f.open(2, true, "old");
        f.fav.setNote("ours");
        f.fav.save();
        f.net.latest->finish(200, detail(2, true, "elsewhere"));
        QCOMPARE(f.fav.editorState(), "conflict");
        QCOMPARE(f.fav.savedNote(), "elsewhere");
        QCOMPARE(f.fav.note(), "ours");
        f.fav.acceptServerNote();
        QVERIFY(!f.fav.dirty());
        f.fav.remove();
        f.net.latest->finish(200, detail(2, true, "new"));
        QCOMPARE(f.fav.editorState(), "conflict");
        f.fav.remove();
        f.post(2, true, "new", {{"id", 2}, {"remove", true}});
    }
    void uncertainWriteSurvivesNavigationButCannotSaveNextEditor() {
        Fixture f;
        QSignalSpy saved(&f.fav, &FogHubFavorites::saved);
        f.open(1);
        f.fav.setNote("one");
        f.fav.save();
        f.post(1, false, {}, {{"id", 1}, {"comment", "one"}});
        auto* post = f.net.latest;
        f.fav.closeEditor();
        f.open(2);
        post->finish(503);
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.net.latest->finish(0);
        QCOMPARE(f.fav.pcId(), 2);
        QCOMPARE(f.fav.editorState(), "ready");
        f.fav.openEditor(1);
        QCOMPARE(f.fav.editorState(), "uncertain");
        f.fav.save();
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.fav.refreshEditor();
        f.net.latest->finish(200, detail(1, true, "one"));
        QCOMPARE(saved.count(), 1);
        QCOMPARE(f.fav.editorState(), "saved");
    }
    void codePointLimitAndExactData() {
        Fixture f;
        f.open(1, true, "before");
        const QString text = QString::fromUtf8("\xf0\x9f\x8e\xae").repeated(200);
        auto* old = f.net.latest;
        f.fav.setNote(text + "!");
        f.fav.save();
        QCOMPARE(f.fav.editorError(), "length");
        QCOMPARE(old, f.net.latest);
        f.fav.setNote(text);
        f.fav.save();
        f.post(1, true, "before", {{"id", 1}, {"comment", text}});
    }
    void wrongIdsOrLogoutCannotReusePrivateResponses() {
        Fixture f;
        f.open(1);
        f.fav.setNote("private");
        f.fav.save();
        f.net.latest->finish(200, detail(2, true, "other"));
        QCOMPARE(f.fav.editorError(), "invalid");
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.fav.loadList(0, "");
        auto* old = f.net.latest;
        f.fav.refreshEditor();
        f.net.latest->finish(401);
        QCOMPARE(f.account.state(), "signedOut");
        QCOMPARE(f.fav.pcId(), 0);
        QVERIFY(f.fav.note().isEmpty());
        f.login(2);
        old->finish(200, page({row(6)}));
        QCOMPARE(f.fav.membership(6), "unknown");
        QVERIFY(f.fav.items().isEmpty());
    }
    void externalMembershipChangeInvalidatesOldListRead() {
        Fixture f;
        f.fav.loadList();
        f.net.latest->finish(200, page({row(8)}));
        f.fav.loadList();
        auto* stale = f.net.latest;
        f.open(8, false);
        QCOMPARE(f.fav.membership(8), "no");
        auto* fresh = f.net.latest;
        QVERIFY(fresh != stale);
        QCOMPARE(fresh->url().path(), "/gamer/pc");
        stale->finish(200, page({row(8)}));
        QCOMPARE(f.fav.membership(8), "no");
        fresh->finish(200, page({}, 1, 0, 0));
        QVERIFY(f.fav.items().isEmpty());
    }
    void externalRemovalConflictsWithClearingAnExistingNote() {
        Fixture f;
        f.open(8, true, "old");
        f.fav.setNote("");
        f.fav.refreshEditor();
        f.net.latest->finish(200, detail(8, false));
        QCOMPARE(f.fav.editorState(), "conflict");
        QVERIFY(f.fav.dirty());
        f.fav.acceptServerNote();
        QVERIFY(!f.fav.dirty());
        QVERIFY(!f.fav.isFavorite());
    }
    void nameFilterPreservesLiteralPlusAndPercent() {
        Fixture f;
        f.fav.loadList(0, "C++ & %2B");
        const auto url = f.net.latest->url().toEncoded();
        QVERIFY2(url.contains("name=C%2B%2B%20%26%20%252B"), url.constData());
    }
    void leavingPreflightAndLateWriteAfterReauthentication() {
        Fixture f;
        QSignalSpy saved(&f.fav, &FogHubFavorites::saved);
        f.open(3);
        f.fav.setNote("private");
        f.fav.save();
        auto* check = f.net.latest;
        f.fav.closeEditor();
        check->finish(200, detail(3));
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.open(3);
        f.fav.save();
        f.post(3, false, {}, {{"id", 3}, {"comment", ""}});
        auto* post = f.net.latest;
        f.account.logout();
        f.login(1);
        post->finish(200, {{"result", "success"}, {"is_favorite", true}, {"comment", ""}});
        QCOMPARE(saved.count(), 0);
        QCOMPARE(f.fav.membership(3), "unknown");
    }
    void fieldRejectionReadsBackBeforeExposingAnEditableError() {
        Fixture f;
        f.open(4, true, "old");
        f.fav.setNote("new");
        f.fav.save();
        f.post(4, true, "old", {{"id", 4}, {"comment", "new"}});
        f.net.latest->finishJson(422, QJsonDocument(QJsonArray{QJsonObject{{"field", "comment"}, {"message", "ignored"}}}));
        QCOMPARE(f.fav.editorState(), "verifying");
        f.net.latest->finish(200, detail(4, true, "old"));
        QCOMPARE(f.fav.editorState(), "error");
        QCOMPARE(f.fav.editorError(), "validation");
        QCOMPARE(f.fav.savedNote(), "old");
        QCOMPARE(f.fav.note(), "new");
    }
};

QTEST_GUILESS_MAIN(FavoritesTest)
#include "tst_foghubfavorites.moc"
