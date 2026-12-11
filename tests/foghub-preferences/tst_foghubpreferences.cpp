#include "foghubpreferences.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"

#include <QJsonArray>
#include <QtTest>

QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

namespace {
QJsonObject user(int id = 42)
{
    return {{"id", id}, {"login", "sample"}, {"balance", 123}, {"resume", true}, {"region", 4},
            {"with_2fa", false}, {"only_fh", false}, {"interval", 12}};
}
QJsonObject flags()
{
    return {{"notify_favorite_pc", true}, {"notify_favorite_game", false}, {"notify_save", true},
            {"notify_cloud_save", false}, {"notify_session", true}, {"notify_pc_offline", false}};
}
QJsonObject success(const QString& key, const QJsonObject& value) { return {{"result", "success"}, {key, value}}; }
struct Fixture {
    FogHubTest::Network net;
    FogHubAccount account{nullptr, &net};
    FogHubPreferences form;
    QSignalSpy saved{&form, &FogHubPreferences::saved};
    Fixture() { form.setAccount(&account); signIn(42); }
    void signIn(int id) {
        account.login("sample", "synthetic");
        auto result = success("user", user(id));
        result.insert("token", "synthetic-bearer");
        net.latest->finish(200, result);
    }
    void profile(QJsonObject u = user()) {
        form.load("profile");
        QCOMPARE(net.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(net.latest->url().path(), QString("/gamer/user/me"));
        QCOMPARE(net.latest->request().rawHeader("Authorization"), QByteArray("Bearer synthetic-bearer"));
        net.latest->finish(200, success("user", u));
        QCOMPARE(form.state(), "ready");
    }
};
}

class PreferencesTest : public QObject {
    Q_OBJECT
private slots:
    void profileOnlyPatchesChangedFieldsAndRefreshesOwner()
    {
        Fixture f;
        auto original = user();
        original.insert("password", "do-not-export");
        original.insert("email", "private@example.invalid");
        f.profile(original);
        const auto initial = f.form.values();
        QCOMPARE(initial.size(), 5);
        QCOMPARE(initial.value("region").toString(), "4");
        QCOMPARE(initial.value("interval").toString(), "12");
        auto edited = initial;
        edited["interval"] = " +0012 ";
        edited["region"] = "";
        edited["only_fh"] = true;
        edited["login"] = "ignored";
        f.form.save(edited);
        const auto* write = f.net.latest;
        QCOMPARE(f.form.state(), "saving");
        QCOMPARE(f.net.method, QNetworkAccessManager::CustomOperation);
        QCOMPARE(write->url().path(), "/gamer/user/update");
        QCOMPARE(write->request().attribute(QNetworkRequest::CustomVerbAttribute).toByteArray(), "PATCH");
        QCOMPARE(f.net.sent, (QJsonObject{{"region", QJsonValue::Null}, {"only_fh", true}}));
        f.form.save(edited);
        QCOMPARE(f.net.latest, write);
        original["region"] = QJsonValue::Null;
        original["only_fh"] = true;
        f.net.latest->finish(200, success("user", original));
        QCOMPARE(f.saved.count(), 1);
        QCOMPARE(f.form.values().value("region").toString(), "");
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.net.latest->url().path(), "/gamer/user/me");
    }

    void numbersAndPassword()
    {
        Fixture f;
        auto legacy = user();
        legacy["interval"] = "legacy";
        legacy["region"] = QJsonValue::Null;
        f.profile(legacy);
        auto* read = f.net.latest;
        f.form.save(f.form.values());
        QCOMPARE(f.net.latest, read);
        QCOMPARE(f.saved.count(), 1);
        f.form.save({{"interval", ""}});
        QCOMPARE(f.form.error(), "required");
        QCOMPARE(f.form.errorField(), "interval");
        for (const auto& text : {"2.4", "1e2", "+", "9 0", "9223372036854775808"}) {
            f.form.save({{"region", text}});
            QCOMPARE(f.form.error(), "integer");
            QCOMPARE(f.net.latest, read);
        }
        const QString astral = QString::fromUtf8("🌙");
        for (const auto& secret : {astral.repeated(7), astral.repeated(21)}) {
            f.form.save({{"password", secret}});
            QCOMPARE(f.form.error(), "passwordLength");
            QCOMPARE(f.form.errorField(), "password");
            QCOMPARE(f.net.latest, read);
        }
        const auto secret = astral.repeated(8);
        f.form.save({{"password", secret}, {"region", " -003 "}, {"interval", "0"}});
        QCOMPARE(f.net.sent, (QJsonObject{{"password", secret}, {"region", -3}, {"interval", 0}}));
        QVERIFY(!f.form.values().contains("password"));
    }

    void malformedAndChangedNotifications()
    {
        Fixture f;
        f.form.load("notifications");
        auto malformed = flags();
        malformed.remove("notify_pc_offline");
        f.net.latest->finish(200, success("notifications", malformed));
        QCOMPARE(f.form.error(), "invalid");
        QVERIFY(f.form.values().isEmpty());
        f.form.load("notifications");
        malformed["notify_pc_offline"] = 0;
        f.net.latest->finish(200, success("notifications", malformed));
        QCOMPARE(f.form.error(), "invalid");
        f.form.load("notifications");
        f.net.latest->finish(200, success("notifications", flags()));
        QCOMPARE(f.form.values().size(), 6);
        auto draft = f.form.values();
        draft["notify_save"] = false;
        draft["password"] = "ignored";
        f.form.save(draft);
        QCOMPARE(f.net.latest->url().path(), "/gamer/user/notifications");
        QCOMPARE(f.net.sent, QJsonObject({{"notify_save", false}}));
        auto latest = flags();
        latest["notify_save"] = false;
        f.net.latest->finish(200, success("notifications", latest));
        QCOMPARE(f.saved.count(), 1);
        QCOMPARE(f.form.values().value("notify_save").toBool(), false);
    }

    void reloadReplacesBaseline()
    {
        Fixture f;
        f.profile();
        f.form.load("profile");
        auto changed = user();
        changed["with_2fa"] = true;
        f.net.latest->finish(200, success("user", changed));
        auto merged = f.form.values();
        merged["interval"] = "20";
        f.form.save(merged);
        QCOMPARE(f.net.sent, QJsonObject({{"interval", 20}}));
    }

    void validationAndLostResponse()
    {
        Fixture f;
        f.profile();
        f.form.save({{"region", "999"}});
        const QJsonArray issues{QJsonObject{{"field", "not_a_setting"}}, QJsonObject{{"field", "region"}, {"message", "ignored"}}};
        f.net.latest->finishJson(422, QJsonDocument(issues));
        QCOMPARE(f.form.state(), "ready");
        QCOMPARE(f.form.error(), "validation");
        QCOMPARE(f.form.errorField(), "region");
        f.form.save({{"region", "9"}});
        auto* write = f.net.latest;
        write->finish(0);
        QCOMPARE(f.form.state(), "error");
        QCOMPARE(f.form.error(), "unconfirmed");
        f.form.save({{"region", "9"}});
        QCOMPARE(f.net.latest, write);
        f.profile();
        f.form.save({{"region", "9"}});
        f.net.latest->finish(200, success("user", user()));
        QCOMPARE(f.form.error(), "unconfirmed"); // success envelope did not confirm the changed value
        QCOMPARE(f.saved.count(), 0);
    }

    void ownershipAndExpiry()
    {
        Fixture f;
        f.form.load("profile");
        f.net.latest->finish(200, success("user", user(8)));
        QCOMPARE(f.form.error(), "session");
        QCOMPARE(f.account.state(), "signedOut");
        QVERIFY(f.form.values().isEmpty());
        f.signIn(42);
        f.profile();
        f.form.save({{"with_2fa", true}});
        auto* old = f.net.latest;
        f.account.logout();
        QVERIFY(f.form.values().isEmpty());
        QCOMPARE(f.form.error(), "session");
        f.signIn(8);
        old->finish(401);
        QCOMPARE(f.account.state(), "signedIn");
        QCOMPARE(f.saved.count(), 0);
        f.profile(user(8));
        f.form.load("notifications");
        auto* notifications = f.net.latest;
        f.form.load("profile");
        notifications->finish(200, success("notifications", flags()));
        QCOMPARE(f.form.state(), "loading");
        f.net.latest->finish(401);
        QCOMPARE(f.account.state(), "signedOut");
        QCOMPARE(f.form.error(), "session");
        QVERIFY(f.form.values().isEmpty());
    }

    void accountReplacementAndPermissions()
    {
        Fixture a, b;
        a.profile();
        a.form.save({{"resume", false}});
        auto* write = a.net.latest;
        a.form.setAccount(&b.account);
        QVERIFY(a.form.values().isEmpty());
        a.form.load("notifications");
        write->finish(401);
        QCOMPARE(b.account.state(), "signedIn");
        QCOMPARE(a.form.state(), "loading");
        b.net.latest->finish(503);
        QCOMPARE(a.form.error(), "service");
        a.form.load("notifications");
        b.net.latest->finish(200, success("notifications", flags()));
        for (const int status : {403, 429}) {
            a.form.save({{"notify_session", false}});
            b.net.latest->finish(status);
            QCOMPARE(a.form.state(), "ready");
            QCOMPARE(a.form.error(), status == 403 ? "forbidden" : "limited");
        }
        QCOMPARE(a.saved.count(), 0);
    }
};

QTEST_GUILESS_MAIN(PreferencesTest)
#include "tst_foghubpreferences.moc"
