#include "foghubrentalterms.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QUrlQuery>
#include <QJsonArray>
#include <QSettings>
#include <QTemporaryDir>
#include <QtTest>
#include <limits>

namespace {
QByteArray storedToken;
QJsonObject profile() { return {{"id", 1}, {"login", "sample"}, {"balance", 1777}}; }
QJsonObject quote(int pc = 8, int game = 3) {
    return {{"result", "success"}, {"pc", QJsonObject{{"id", pc}, {"name", "Sample PC"}, {"status", 1}}},
            {"game_id", game}, {"price", 2500}, {"balance", 1777}, {"bonus_minutes", 15}};
}
QJsonObject playable() {
    auto result = quote();
    result["url_moonlight"] = "example.invalid:47989";
    result["resume"] = false;
    result["requires_pin"] = true;
    result["use_bonus"] = true;
    result["insecure"] = false;
    return result;
}
QJsonObject repeatQuote() {
    auto result = playable();
    result["resume"] = true;
    result["requires_pin"] = false;
    return result;
}
QJsonObject page(const QJsonArray& rows = {}, int total = -1) {
    if (total < 0) total = int(rows.size());
    return {{"items", rows}, {"_meta", QJsonObject{{"currentPage", 1}, {"pageCount", total}, {"totalCount", total}}}};
}
QJsonObject session(int id = 42, int status = 1, int pc = 8, int game = 3) {
    return {{"id", id}, {"status", status}, {"pc_id", pc}, {"game_id", game}};
}
QJsonObject started() {
    return {{"result", "success"}, {"with_resume", false}, {"pc", QJsonObject{{"id", 8}}}, {"session", session()}};
}
struct Fixture {
    FogHubTest::Network network;
    FogHubAccount account{nullptr, &network};
    FogHubRentalTerms terms;
    Fixture() { terms.setAccount(&account); }
    void signIn() {
        account.login("sample", "test");
        network.latest->finish(200, {{"result", "success"}, {"token", "test-token"}, {"user", profile()}});
    }
    void start() {
        signIn();
        prepare();
        terms.confirmStart("0123");
        network.latest->finish(200, page());
        network.latest->finish(200, page());
        network.latest->finish(200, playable());
    }
    void prepare(const QJsonObject& termsData = playable()) {
        loadQuote(8, 3);
        network.latest->finish(200, termsData);
    }
    void prepareRepeat(const QJsonObject& data = repeatQuote()) {
        terms.load(8, 3, true);
        noActive();
        network.latest->finish(200, data);
    }
    void loadQuote(int pc, int game) {
        terms.load(pc, game);
        noActive();
    }
    void noActive() {
        QCOMPARE(network.latest->url().path(), QString("/gamer/session"));
        QCOMPARE(QUrlQuery(network.latest->url()).queryItemValue("status"), QString("1"));
        network.latest->finish(200, page());
    }
    void preflight() {
        terms.confirmStart("0007");
        network.latest->finish(200, page());
        network.latest->finish(200, page());
    }
};
}
QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& token) { storedToken = token; }
void FogHubTokenStore::clear() { storedToken.clear(); }

class RentalTest : public QObject {
    Q_OBJECT
    QTemporaryDir settings;
private slots:
    void initTestCase() {
        QVERIFY(settings.isValid());
        QCoreApplication::setOrganizationName("FogHubTests");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, settings.path());
    }
    void init() { storedToken.clear(); QSettings().clear(); }

    void microphoneBelongsToOneVerifiedRental() {
        Fixture f;
        f.signIn();
        f.terms.load(8, 3);
        f.network.latest->finish(200, page({session()}));
        auto report = started();
        report["url_microphone"] = "fogmic://user:p%40ss%3Aword@192.0.2.1:4415/";
        f.network.latest->finish(200, report);
        QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
        f.network.latest->finish(200, playable());
        const auto endpoint = f.terms.takeVoiceEndpoint();
        QCOMPARE(endpoint.value("host").toString(), QString("192.0.2.1"));
        QCOMPARE(endpoint.value("user").toString(), QString("user"));
        QCOMPARE(endpoint.value("port").toInt(), 4415);
        QCOMPARE(endpoint.value("password").toString(), QString("p@ss:word"));
        QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
        QVERIFY(!f.terms.pcInfo().contains("url_microphone"));
        f.terms.refreshVoiceEndpoint();
        report["session"] = session(123);
        f.network.latest->finish(200, report);
        QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
        report["session"] = session();
        for (auto bad : {"user:pw@127.0.0.1:1234", "user:@192.0.2.1:1234",
                         "user:pw@192.0.2.1:0", "user:pw@192.0.2.1:12/log", "https://user:pw@192.0.2.1:4415"}) {
            f.terms.refreshVoiceEndpoint();
            report["url_microphone"] = bad;
            f.network.latest->finish(200, report);
            QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
        }
        f.terms.refreshVoiceEndpoint();
        report["url_microphone"] = "user:abc@192.0.2.1:4415";
        f.network.latest->finish(200, report);
        f.account.logout();
        QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
    }

    void reconnectTakesPriorityOverMicrophoneRefresh() {
        Fixture f;
        f.signIn();
        f.terms.load(8, 3);
        f.network.latest->finish(200, page({session()}));
        f.network.latest->finish(200, started());
        f.network.latest->finish(200, playable());
        f.terms.refreshVoiceEndpoint();
        auto* background = f.network.latest;
        f.terms.requestActiveAccess();
        QVERIFY(f.network.latest != background);
        QCOMPARE(f.terms.activeAccessState(), QString("checking"));
        auto report = started();
        report["url_microphone"] = "fogmic://user:fresh@192.0.2.1:4415";
        f.network.latest->finish(200, report);
        f.network.latest->finish(200, playable());
        f.network.latest->finish(200, started());
        QVERIFY(f.terms.activeAccessVerified());
        QCOMPARE(f.terms.takeVoiceEndpoint().value("password").toString(), QString("fresh"));
        f.terms.refreshVoiceEndpoint();
        f.network.latest->finish(401);
        QVERIFY(f.account.state() != "signedIn");
        QVERIFY(!f.terms.activePcId());
    }

    void microphoneFromPlayOrPlaySuccess() {
        for (bool fromReceipt : {false, true}) {
            Fixture f;
            f.start();
            auto receipt = started();
            auto report = started();
            report["url_microphone"] = QJsonValue::Null;
            auto& response = fromReceipt ? receipt : report;
            response["url_microphone"] = "fogmic://user:secret@192.0.2.9:5050";
            f.network.latest->finish(200, receipt);
            f.network.latest->finish(200, report);
            QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
            f.network.latest->finish(200, playable());
            QCOMPARE(f.terms.takeVoiceEndpoint().value("host").toString(), QString("192.0.2.9"));
            QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
            QSettings().clear();
        }
    }

    void onlyUseDocumentedMicrophoneDestination() {
        Fixture f;
        f.start();
        auto receipt = started();
        auto report = started();
        const auto decoy = "fogmic://user:pw@192.0.2.1:4415";
        receipt["url_microphone"] = QJsonValue::Null;
        receipt["voice_chat"] = decoy;
        report["pc"] = QJsonObject{{"id", 8}, {"microphone", true}, {"streaming_microphone", true},
                                    {"url_microphone", decoy}};
        f.network.latest->finish(200, receipt);
        f.network.latest->finish(200, report);
        f.network.latest->finish(200, playable());
        QCOMPARE(f.terms.activePcId(), 8);
        QVERIFY(f.terms.takeVoiceEndpoint().isEmpty());
    }

    void repeatRentalUsesTwoBindingChecksAndNoPinThenReadsCurrentSession() {
        Fixture f;
        f.signIn();
        f.terms.load(8, 3, true);
        f.noActive();
        QCOMPARE(QUrlQuery(f.network.latest->url()).queryItemValue("resume"), QString("1"));
        f.network.latest->finish(200, repeatQuote());
        QVERIFY(f.terms.canStart() && f.terms.resume() && !f.terms.requiresPin());
        f.terms.setUseBonus(false);
        auto* before = f.network.latest;
        f.terms.confirmStart("0123");
        QCOMPARE(f.network.latest, before);
        int checks = 0;
        f.terms.confirmResume([&] { ++checks; return true; });
        f.noActive();
        f.network.latest->finish(200, page());
        QCOMPARE(QUrlQuery(f.network.latest->url()).queryItemValue("resume"), QString("1"));
        f.network.latest->finish(200, repeatQuote());
        QCOMPARE(checks, 2);
        QCOMPARE(f.network.method, QNetworkAccessManager::PostOperation);
        const QJsonObject approved{{"id", 8}, {"gameId", 3}, {"resume", true}, {"use_bonus", false}, {"insecure", false}};
        QCOMPARE(f.network.sent, approved);
        auto* post = f.network.latest;
        f.terms.confirmResume([] { return true; });
        QCOMPARE(f.network.latest, post);
        auto receipt = started();
        receipt["with_resume"] = true;
        post->finish(200, receipt);
        QCOMPARE(QSettings().value("foghub/rentalAttempts/1/8").toMap().value("bonusMinutes").toInt(), 0);
        QCOMPARE(f.terms.sessionId(), qint64(42));
        QCOMPARE(f.terms.startState(), QString("active"));
        QVERIFY(!f.terms.activeAccessVerified());
        f.terms.requestActiveAccess();
        QCOMPARE(f.network.latest, post);
        QTRY_COMPARE_WITH_TIMEOUT(f.network.method, QNetworkAccessManager::GetOperation, 30000);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play-success"));
        QCOMPARE(QUrlQuery(f.network.latest->url()).queryItemValue("withResume"), QString("1"));
        FogHubRentalTerms reopened;
        reopened.setAccount(&f.account);
        reopened.loadSession(8, 42);
        f.network.latest->finish(200, {{"result", "success"}, {"session", session()}});
        QCOMPARE(QUrlQuery(f.network.latest->url()).queryItemValue("withResume"), QString("1"));
    }

    void missingChangedOrForeignPairCannotCreateANewRental() {
        Fixture f;
        f.signIn();
        f.prepare(repeatQuote());
        QVERIFY(!f.terms.canStart());
        f.prepareRepeat();
        auto* before = f.network.latest;
        f.terms.confirmResume({});
        QCOMPARE(f.terms.startError(), QString("binding"));
        QCOMPARE(before, f.network.latest);
        f.prepareRepeat();
        bool owned = true;
        f.terms.confirmResume([&] { return owned; });
        f.noActive();
        f.network.latest->finish(200, page());
        auto* verify = f.network.latest;
        owned = false;
        verify->finish(200, repeatQuote());
        QCOMPARE(f.network.latest, verify);
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.terms.startError(), QString("binding"));
        QVERIFY(!f.terms.canStart());
        QVERIFY(!QSettings().contains("foghub/rentalAttempts/1/8"));
        f.prepareRepeat(playable());
        QVERIFY(f.terms.requiresPin() && !f.terms.resume());
        before = f.network.latest;
        f.terms.confirmResume([] { return true; });
        QCOMPARE(before, f.network.latest);
        QVERIFY(f.terms.canStart());
    }

    void activeDuringRepeatPreflightAlwaysTakesTheReadOnlyRoute() {
        Fixture f;
        f.signIn();
        f.prepareRepeat();
        int checks = 0;
        f.terms.confirmResume([&] { ++checks; return true; });
        f.network.latest->finish(200, page({session(65, 1, 8, 9)}));
        QCOMPARE(checks, 1);
        QCOMPARE(f.terms.sessionId(), qint64(65));
        QCOMPARE(f.terms.startState(), QString("active"));
        QVERIFY(!f.terms.startedHere());
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play-success"));
        QVERIFY(!QUrlQuery(f.network.latest->url()).hasQueryItem("withResume"));
        QVERIFY(!QSettings().contains("foghub/rentalAttempts/1/8"));
    }

    void quoteModeOrPriceChangeAndWrongReceiptCannotContinueTheOldApproval() {
        Fixture f;
        f.signIn();
        for (auto next : {playable(), repeatQuote()}) {
            next["price"] = 2666;
            f.prepareRepeat();
            f.terms.confirmResume([] { return true; });
            f.noActive();
            f.network.latest->finish(200, page());
            auto* before = f.network.latest;
            before->finish(200, next);
            QCOMPARE(f.terms.startState(), QString("changed"));
            QCOMPARE(f.terms.priceKopecks(), qint64(2666));
            QCOMPARE(f.terms.resume(), next.value("resume").toBool());
            QCOMPARE(f.network.latest, before);
        }
        f.prepareRepeat();
        f.terms.confirmResume([] { return true; });
        f.noActive();
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, repeatQuote());
        f.network.latest->finish(200, started());
        QCOMPARE(f.terms.startState(), QString("uncertain"));
        QVERIFY(!f.terms.startedHere());
        QCOMPARE(f.terms.sessionId(), qint64(0));
    }

    void explicitBonusFollowsTheSelectionAndZeroForcesAccrual() {
        Fixture f;
        f.signIn();
        f.prepare();
        QVERIFY(f.terms.useBonus());
        f.terms.setUseBonus(false);
        QVERIFY(!f.terms.useBonus());
        f.prepare();
        QVERIFY(!f.terms.useBonus());
        f.terms.setUseBonus(true);
        f.preflight();
        auto empty = playable(); empty["bonus_minutes"] = 0;
        f.network.latest->finish(200, empty);
        QCOMPARE(f.terms.startState(), QString("changed"));
        QVERIFY(!f.terms.useBonus());
        f.terms.setUseBonus(true);
        QVERIFY(!f.terms.useBonus());
        f.loadQuote(8, 4);
        auto other = playable(); other["game_id"] = 4;
        f.network.latest->finish(200, other);
        QVERIFY(f.terms.useBonus());
        f.terms.setUseBonus(false);
        f.account.logout();
        f.signIn();
        f.loadQuote(8, 4);
        f.network.latest->finish(200, other);
        QVERIFY(f.terms.useBonus());
        auto defaults = playable(); defaults.remove("use_bonus"); defaults.remove("insecure");
        f.prepare(defaults);
        f.preflight();
        f.network.latest->finish(200, defaults);
        QVERIFY(!f.network.sent.contains("use_bonus"));
        QVERIFY(!f.network.sent.contains("insecure"));
        QCOMPARE(f.network.sent.value("pin").toString(), QString("0007"));
    }

    void normalizeOnlyQuotedHardwareAndSelectedGameAndDisplayFreshTelemetry() {
        Fixture f;
        f.signIn();
        auto rich = playable();
        auto machine = rich.value("pc").toObject();
        machine["merchant"] = " Karahun ";
        machine["gpu"] = " Test GPU "; machine["cpu"] = " Test CPU "; machine["region_name"] = " Test region ";
        machine["status_text"] = " Online "; machine["ping"] = 0;
        machine["rating_total"] = 0; machine["rating_hardware"] = 4.5;
        machine["resolution_text"] = "4K"; machine["virtual_display"] = true;
        machine["free_install"] = false; machine["ram"] = 32;
        machine["microphone"] = true; machine["streaming_microphone"] = true;
        rich["pc"] = machine;
        rich["game"] = QJsonObject{{"game_id",3}, {"name"," Test Game "}, {"launcher_type"," Sample "}};
        f.prepare(rich);
        QCOMPARE(f.terms.pcInfo().value("ping").toInt(), 4);
        QCOMPARE(f.terms.pcInfo().value("rating").toDouble(), 0.0);
        QCOMPARE(f.terms.pcInfo().value("hardwareRating").toDouble(), 4.5);
        QCOMPARE(f.terms.pcInfo().value("resolution").toString(), "4K");
        QVERIFY(f.terms.pcInfo().value("virtualDisplay").toBool());
        QVERIFY(f.terms.pcInfo().value("microphone").toBool());
        QCOMPARE(f.terms.pcInfo().value("ram").toInt(), 32);
        QCOMPARE(f.terms.pcInfo().value("freeInstall"), QVariant(false));
        QCOMPARE(f.terms.pcInfo().value("merchant").toString(), QString("Karahun"));
        QCOMPARE(f.terms.pcInfo().value("gpu").toString(), QString("Test GPU"));
        QCOMPARE(f.terms.pcInfo().value("cpu").toString(), QString("Test CPU"));
        QCOMPARE(f.terms.pcInfo().value("region").toString(), QString("Test region"));
        QCOMPARE(f.terms.pcInfo().value("statusCode").toInt(), 1);
        QCOMPARE(f.terms.gameInfo(), QVariantMap({{"id",3}, {"name","Test Game"}, {"launcher","Sample"}}));
        f.preflight();
        machine["ping"] = 17; machine["rating_total"] = "5"; machine["rating_hardware"] = 5.1;
        rich["pc"] = machine;
        f.network.latest->finish(200, rich);
        QCOMPARE(f.terms.pcInfo().value("ping").toInt(), 17);
        QVERIFY(!f.terms.pcInfo().contains("rating") && !f.terms.pcInfo().contains("hardwareRating"));
        QCOMPARE(f.network.method, QNetworkAccessManager::PostOperation);
        f.network.latest->finish(400);
        f.prepare(rich);
        f.preflight();
        auto game = rich.value("game").toObject(); game["launcher_type"] = "Second launcher";
        rich["game"] = game;
        f.network.latest->finish(200, rich);
        QCOMPARE(f.terms.startState(), QString("changed"));
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        game["game_id"] = 4; rich["game"] = game;
        f.prepare(rich);
        QCOMPARE(f.terms.state(), QString("invalid"));
        QVERIFY(f.terms.gameInfo().isEmpty());
    }

    void discoverRentalsAcrossGamesAndAuthorizeOnlyOnExplicitFreshReads() {
        Fixture f;
        f.signIn();
        f.terms.load(8, 999);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/session"));
        QVERIFY(!QUrlQuery(f.network.latest->url()).hasQueryItem("game_id"));
        f.network.latest->finish(200, page({session()}));
        QCOMPARE(f.terms.startState(), QString("active"));
        QCOMPARE(f.terms.sessionId(), qint64(42));
        QSignalSpy opened(&f.terms, &FogHubRentalTerms::activeAccessReady);
        auto readAccess = [&]() {
            QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play-success"));
            QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
            f.network.latest->finish(200, started());
            QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play"));
            const QUrlQuery query(f.network.latest->url());
            QCOMPARE(query.queryItemValue("resume"), QString("1"));
            QCOMPARE(query.queryItemValue("gameId"), QString("3"));
            auto info = playable();
            info["resume"] = true;
            info["requires_pin"] = false;
            f.network.latest->finish(200, info);
        };
        readAccess();
        QCOMPARE(f.terms.activeAddress(), QString("example.invalid:47989"));
        QCOMPARE(f.terms.activeOwnerId(), qint64(1));
        QCOMPARE(f.terms.activePcId(), 8);
        QVERIFY(!f.terms.activeAccessVerified());
        QCOMPARE(opened.count(), 0);
        f.terms.requestActiveAccess();
        QVERIFY(f.terms.activeAddress().isEmpty());
        readAccess();
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/session/view"));
        f.network.latest->finish(200, {{"result", "success"}, {"session", session()}});
        QCOMPARE(opened.count(), 1);
        QVERIFY(f.terms.activeAccessVerified());
        QVERIFY(!f.terms.canStart());
        f.account.logout();
        QVERIFY(!f.terms.activeAccessVerified());
        QVERIFY(f.terms.activeAddress().isEmpty());
    }

    void historyRequiresExactLiveSessionAndNeverOffersNewRental() {
        Fixture f;
        f.signIn();
        for (auto item : {session(42, 2), session(43), session(42, 1, 41)}) {
            f.terms.loadSession(8, 42);
            QCOMPARE(f.network.latest->url().path(), QString("/gamer/session/view"));
            auto* before = f.network.latest;
            before->finish(200, {{"result", "success"}, {"session", item}});
            QCOMPARE(f.terms.startState(), QString("error"));
            QVERIFY(!f.terms.canStart());
            f.terms.requestActiveAccess();
            f.terms.confirmStart("0123");
            QCOMPARE(f.network.latest, before);
        }
    }

    void desktopSessionWithoutGameOrOptionalTotalCanBeContinued() {
        Fixture f;
        f.signIn();
        auto desktop = session();
        desktop["game_id"] = QJsonValue::Null;
        auto result = page({desktop});
        auto meta = result.value("_meta").toObject();
        meta.remove("totalCount");
        result["_meta"] = meta;
        f.terms.load(8, 999);
        f.network.latest->finish(200, result);
        QCOMPARE(f.terms.startState(), QString("active"));
        auto report = started();
        report["session"] = desktop;
        f.network.latest->finish(200, report);
        QVERIFY(!QUrlQuery(f.network.latest->url()).hasQueryItem("gameId"));
        f.network.latest->finish(200, playable());
        QCOMPARE(f.terms.activePcId(), 8);
        QVERIFY(!f.terms.canStart());
    }

    void missingAddressAllowsOnlySavedBindingAfterExactCurrentSession() {
        Fixture f;
        f.signIn();
        f.terms.loadSession(8, 42);
        const QJsonObject live{{"result", "success"}, {"session", session()}};
        f.network.latest->finish(200, live);
        f.network.latest->finish(200, started());
        f.network.latest->finish(409);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/session/view"));
        QVERIFY(!f.terms.activeBindingOnly());
        f.network.latest->finish(200, live);
        QVERIFY(f.terms.activeBindingOnly());
        QVERIFY(!f.terms.activeAccessVerified());
        QCOMPARE(f.terms.activePcId(), 8);
        QCOMPARE(f.terms.activeOwnerId(), qint64(1));
        QVERIFY(f.terms.activeAddress().isEmpty());
        QSignalSpy opened(&f.terms, &FogHubRentalTerms::activeAccessReady);
        f.terms.requestActiveAccess();
        f.network.latest->finish(200, started());
        auto noAddress = playable();
        noAddress.remove("url_moonlight");
        f.network.latest->finish(200, noAddress);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/session/view"));
        f.network.latest->finish(200, live);
        QCOMPARE(opened.count(), 1);
        QVERIFY(f.terms.activeBindingOnly());
        QVERIFY(f.terms.activeAccessVerified());
        QVERIFY(!f.terms.startedHere());

        for (const int code : {403, 404, 302}) {
            f.terms.requestActiveAccess();
            f.network.latest->finish(200, started());
            auto* before = f.network.latest;
            before->finish(code);
            QCOMPARE(f.network.latest, before);
            QVERIFY(!f.terms.activeBindingOnly());
            QVERIFY(!f.terms.activeAccessVerified());
            QCOMPARE(f.terms.activeOwnerId(), qint64(0));
        }
        f.terms.requestActiveAccess();
        f.network.latest->finish(200, started());
        noAddress["url_moonlight"] = "user@untrusted.invalid:47989";
        f.network.latest->finish(200, noAddress);
        QCOMPARE(f.terms.activeAccessError(), QString("invalid"));
        QVERIFY(!f.terms.activeBindingOnly());
    }

    void staleOrClosedVerificationCannotOpenOrSubmit() {
        Fixture f;
        f.signIn();
        QSignalSpy opened(&f.terms, &FogHubRentalTerms::activeAccessReady);
        auto reachFinal = [&]() {
            f.terms.loadSession(8, 42);
            f.network.latest->finish(200, {{"result", "success"}, {"session", session()}});
            f.network.latest->finish(200, started());
            f.network.latest->finish(200, playable());
            f.terms.requestActiveAccess();
            f.network.latest->finish(200, started());
            f.network.latest->finish(200, playable());
            QCOMPARE(f.network.latest->url().path(), QString("/gamer/session/view"));
        };
        for (const auto& wrong : {session(42, 2), session(420), session(42, 1, 21), session(42, 1, 8, 999)}) {
            reachFinal();
            auto* before = f.network.latest;
            before->finish(200, {{"result", "success"}, {"session", wrong}});
            QVERIFY(!f.terms.activeAccessVerified());
            QCOMPARE(f.network.latest, before);
            QCOMPARE(opened.count(), 0);
            QVERIFY(!f.terms.canStart());
        }
        reachFinal();
        auto* stale = f.network.latest;
        f.terms.cancelStartCheck();
        stale->finish(200, {{"result", "success"}, {"session", session()}});
        QCOMPARE(opened.count(), 0);
        QVERIFY(!f.terms.activeAccessVerified());
        reachFinal();
        auto* old = f.network.latest;
        f.account.logout();
        old->finish(200, {{"result", "success"}, {"session", session()}});
        QCOMPARE(opened.count(), 0);
        QCOMPARE(f.terms.activePcId(), 0);
    }

    void submitsOnceWithTheFreshQuoteAndLeadingZeroPin() {
        Fixture f;
        f.start();
        QCOMPARE(f.terms.startState(), QString("starting"));
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play"));
        QCOMPARE(f.network.method, QNetworkAccessManager::PostOperation);
        const QJsonObject expected{{"id", 8}, {"gameId", 3}, {"resume", false}, {"pin", "0123"},
                                   {"use_bonus", true}, {"insecure", false}};
        QCOMPARE(f.network.sent, expected);
        auto* post = f.network.latest;
        f.terms.confirmStart("9999");
        f.terms.checkStartStatus();
        f.terms.cancelStartCheck();
        QCOMPARE(post, f.network.latest);
        QVERIFY(post->request().attribute(QNetworkRequest::DoNotBufferUploadDataAttribute).toBool());
        post->finish(200, started());
        const auto record = QSettings().value("foghub/rentalAttempts/1/8").toMap();
        QCOMPARE(record.value("bonusMinutes").toInt(), 15);
        QCOMPARE(record.value("initialBalance").toInt(), 1777);
        QCOMPARE(record.value("rate").toInt(), 2500);
        QCOMPARE(record.value("session").toInt(), 42);
        QCOMPARE(f.terms.startState(), QString("active"));
        QCOMPARE(f.terms.sessionId(), qint64(42));
        QVERIFY(!f.terms.canStart());
    }

    void invalidPinOrUnsupportedQuoteCannotSubmit() {
        Fixture f;
        f.signIn();
        f.prepare();
        QCOMPARE(f.terms.pairingOwnerId(), qint64(1));
        QCOMPARE(f.terms.pairingPcId(), 8);
        for (const auto& pin : {QString(), QString("123"), QString(" 1234"), QString("123x"), QString::fromUtf8("１２３４")}) {
            auto* before = f.network.latest;
            f.terms.confirmStart(pin);
            QCOMPARE(f.terms.startError(), QString("pin"));
            QCOMPARE(f.network.latest, before);
        }
        for (const auto& address : {"https://example.invalid:4", "user@example.invalid:4", "host:22/", "host",
                                    "host:0", "[::1]:65536", "127.0.0.1:99?query", "%65xample.invalid:1"}) {
            auto q = playable(); q["url_moonlight"] = address;
            f.prepare(q);
            QVERIFY(!f.terms.canStart());
            QVERIFY(f.terms.pairingAddress().isEmpty());
        }
        auto q = playable();
        q["insecure"] = true;
        f.prepare(q);
        QCOMPARE(f.terms.startError(), QString("insecure"));
        QVERIFY(!f.terms.canStart());
        q["allow_insecure"] = true;
        q["url_moonlight"] = "[::1]:47989";
        f.prepare(q);
        QVERIFY(f.terms.insecure());
        QVERIFY(f.terms.requiresPin());
        QVERIFY(f.terms.useBonus());
        QCOMPARE(f.terms.pairingAddress(), QString("[::1]:47989"));
        f.preflight();
        f.network.latest->finish(200, q);
        QCOMPARE(f.network.sent.value("insecure"), QJsonValue(true));
        f.network.latest->finish(400);
        q["resume"] = true;
        f.prepare(q);
        QVERIFY(!f.terms.canStart());
    }

    void changedPriceNameBalanceAddressOrSecurityRequiresNewConsent() {
        Fixture f;
        f.signIn();
        for (const auto* key : {"price", "balance", "bonus_minutes", "use_bonus", "allow_insecure", "url_moonlight", "name"}) {
            auto changed = playable();
            if (QString(key) == "url_moonlight") changed[key] = "second.invalid:443";
            else if (QString(key) == "name") {
                auto pc = changed.value("pc").toObject();
                pc["name"] = "Second PC name";
                changed["pc"] = pc;
            } else if (QString(key) == "use_bonus") changed[key] = false;
            else if (QString(key) == "allow_insecure") changed[key] = true;
            else changed[key] = 100;
            f.prepare();
            f.preflight();
            QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play"));
            QCOMPARE(QUrlQuery(f.network.latest->url()).queryItemValue("resume"), QString("0"));
            auto* verify = f.network.latest;
            verify->finish(200, changed);
            QCOMPARE(f.terms.startState(), QString("changed"));
            QCOMPARE(f.network.latest, verify);
            QVERIFY(f.terms.canStart());
        }
    }

    void malformedFreshQuoteOrChangedPcNeverDispatched() {
        Fixture f;
        f.signIn();
        for (const auto* key : {"pc", "game_id", "price", "balance", "status", "requires_pin", "url_moonlight"}) {
            auto invalid = playable();
            if (QString(key) == "pc") invalid["pc"] = QJsonObject{{"id", 7}, {"status", 1}};
            else if (QString(key) == "status") invalid["pc"] = QJsonObject{{"id", 8}, {"status", 99}};
            else if (QString(key) == "balance") invalid[key] = 3.25;
            else invalid[key] = -1;
            f.prepare();
            f.preflight();
            auto* verify = f.network.latest;
            verify->finish(200, invalid);
            QCOMPARE(f.terms.startState(), QString("error"));
            QCOMPARE(f.network.latest, verify);
            QVERIFY(!f.terms.canStart());
            QVERIFY(f.terms.pairingAddress().isEmpty());
        }
    }

    void activePreflightAndUnexpectedRowsNeverSubmitAgain() {
        Fixture f;
        f.signIn();
        f.prepare();
        f.terms.confirmStart("1234");
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/session"));
        QCOMPARE(QUrlQuery(f.network.latest->url()).queryItemValue("pc_id"), QString("8"));
        f.network.latest->finish(200, page({session()}));
        QCOMPARE(f.terms.startState(), QString("active"));
        QCOMPARE(f.terms.sessionId(), qint64(42));
        QVERIFY(!f.terms.canStart());
        for (auto rows : {page({session(42, 1, 7)}), page({session(), session(43)}), QJsonObject()}) {
            f.prepare();
            f.terms.confirmStart("1234");
            auto* active = f.network.latest;
            active->finish(200, rows);
            QCOMPARE(f.network.latest, active);
            QCOMPARE(f.terms.startState(), QString("error"));
        }
    }

    void leavingDuringPreflightCannotStartAfterItsFinalRead() {
        Fixture f;
        f.signIn();
        f.prepare();
        f.preflight();
        auto* verify = f.network.latest;
        f.terms.cancelStartCheck();
        verify->finish(200, playable());
        QCOMPARE(f.terms.startState(), QString("idle"));
        QCOMPARE(f.network.latest, verify);
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QVERIFY(!QSettings().contains("foghub/rentalAttempts/1/8"));
        QVERIFY(f.terms.canStart());
    }

    void ambiguousPostSurvivesNavigationAndIsRecoveredByReadOnlyHistory() {
        Fixture f;
        f.start();
        const auto key = QStringLiteral("foghub/rentalAttempts/1/8");
        auto record = QSettings().value(key).toMap();
        const QStringList expected{"attempt", "bonusMinutes", "closed", "created", "game", "initialBalance", "rate"};
        QCOMPARE(record.keys(), expected);
        auto* post = f.network.latest;
        f.terms.load(9, 3);
        post->finish(200, started());
        QCOMPARE(f.terms.sessionId(), qint64(0));
        FogHubRentalTerms reopened;
        reopened.setAccount(&f.account);
        reopened.load(8, 3);
        QCOMPARE(reopened.startState(), QString("checking"));
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, page());
        QCOMPARE(reopened.startState(), QString("uncertain"));
        auto* before = f.network.latest;
        reopened.confirmStart("1111");
        QCOMPARE(f.network.latest, before);
        reopened.checkStartStatus();
        f.network.latest->finish(200, page({session()}));
        QCOMPARE(reopened.startState(), QString("active"));
        QCOMPARE(reopened.sessionId(), qint64(42));
        QCOMPARE(QSettings().value(key).toMap().value("bonusMinutes").toInt(), 15);
        f.network.latest->finish(200, started());
        f.network.latest->finish(200, playable());
        reopened.checkStartStatus();
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/session/view"));
        f.network.latest->finish(200, {{"result", "success"}, {"session", session(43, 2)}});
        QCOMPARE(reopened.startState(), QString("uncertain"));
        QVERIFY(QSettings().contains(key));
        reopened.checkStartStatus();
        f.network.latest->finish(200, {{"result", "success"}, {"session", session(42, 2)}});
        QVERIFY(!QSettings().contains(key));
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        f.noActive();
        f.network.latest->finish(200, playable());
        QVERIFY(reopened.canStart());
    }

    void manualEmptyRecheckAfterGracePeriodRestoresOnlyFreshQuote() {
        Fixture f;
        f.start();
        f.network.latest->finish(503);
        QCOMPARE(f.terms.startState(), QString("uncertain"));
        const QString key = QStringLiteral("foghub/rentalAttempts/1/8");
        auto record = QSettings().value(key).toMap();
        record["created"] = QDateTime::currentMSecsSinceEpoch() - 61000;
        QSettings().setValue(key, record);
        f.terms.load(8, 3);
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, page());
        QCOMPARE(f.terms.startState(), QString("uncertain"));
        f.terms.checkStartStatus();
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, page());
        f.noActive();
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.network.latest->url().path(), QString("/gamer/pc/play"));
        f.network.latest->finish(200, playable());
        QVERIFY(f.terms.canStart());
        QVERIFY(!QSettings().contains(key));
    }

    void invalidReceiptNeverProducesAnActiveOrRepeatableRental() {
        Fixture f;
        f.start();
        auto wrong = started();
        wrong["session"] = session(42, 1, 8, 13);
        f.network.latest->finish(200, wrong);
        QCOMPARE(f.terms.sessionId(), qint64(0));
        QCOMPARE(f.terms.startState(), QString("uncertain"));
        QVERIFY(!f.terms.canStart());
        f.terms.checkStartStatus();
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, page({session(89, 2)}));
        f.noActive();
        f.network.latest->finish(200, playable());
        QVERIFY(f.terms.canStart());
    }

    void explicitRejectionsAndLogoutInvalidateTheCorrectAttempt() {
        Fixture f;
        for (int code : {400, 403, 404, 429, 401}) {
            if (f.account.state() == "signedIn") f.account.logout();
            f.start();
            f.network.latest->finish(code);
            QVERIFY(!QSettings().contains("foghub/rentalAttempts/1/8"));
            if (code == 401) QCOMPARE(f.account.state(), QString("signedOut"));
            else QCOMPARE(f.terms.startState(), QString("error"));
        }
        f.start();
        auto* late = f.network.latest;
        f.account.logout();
        late->finish(200, started());
        QCOMPARE(f.terms.sessionId(), qint64(0));
        QVERIFY(f.terms.pairingAddress().isEmpty());
        QCOMPARE(f.terms.pairingOwnerId(), qint64(0));
        f.account.login("other", "test");
        auto other = profile(); other["id"] = 2;
        f.network.latest->finish(200, {{"result", "success"}, {"token", "other-test-token"}, {"user", other}});
        f.prepare();
        QVERIFY(f.terms.canStart());
        QCOMPARE(f.terms.pairingOwnerId(), qint64(2));
    }

    void readsOnlyChosenPcAndGameAndRoundsDown() {
        Fixture f;
        auto& t = f.terms;
        t.load(8, 3);
        QCOMPARE(t.state(), QString("session"));
        QVERIFY(!f.network.latest);
        f.signIn();
        f.loadQuote(8, 3);
        QCOMPARE(t.state(), QString("loading"));
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        const auto request = f.network.latest->request();
        QCOMPARE(request.url().host(), QString("foghub.ru"));
        QCOMPARE(request.url().path(), QString("/gamer/pc/play"));
        QCOMPARE(request.rawHeader("Authorization"), QByteArray("Bearer test-token"));
        const QUrlQuery query(request.url());
        QCOMPARE(query.queryItemValue("id"), QString("8"));
        QCOMPARE(query.queryItemValue("gameId"), QString("3"));
        QCOMPARE(query.queryItemValue("resume"), QString("0"));
        f.network.latest->finish(200, quote());
        QCOMPARE(t.state(), QString("ready"));
        QCOMPARE(t.pcName(), QString("Sample PC"));
        QCOMPARE(t.balanceKopecks(), qint64(1777));
        QCOMPARE(t.priceKopecks(), qint64(2500));
        QCOMPARE(t.availableMinutes(), qint64(42));
        QCOMPARE(t.bonusMinutes(), 15);
        f.loadQuote(8, 0);
        QVERIFY(!QUrlQuery(f.network.latest->url()).hasQueryItem("gameId"));
        auto free = quote();
        free["price"] = 0;
        free["balance"] = -42;
        free.remove("bonus_minutes");
        f.network.latest->finish(200, free);
        QCOMPARE(t.state(), QString("ready"));
        QCOMPARE(t.balanceKopecks(), qint64(-42));
        QCOMPARE(t.priceKopecks(), qint64(0));
        QCOMPARE(t.availableMinutes(), qint64(-1));
        QCOMPARE(t.bonusMinutes(), -1);
        f.loadQuote(8, 0);
        free["price"] = 1;
        f.network.latest->finish(200, free);
        QCOMPARE(t.availableMinutes(), qint64(0));
    }

    void accountKeepsSessionOnForbiddenAndCanReportBusyWithAndWithoutQuote() {
        Fixture f;
        f.signIn();
        auto& t = f.terms;
        f.loadQuote(8, 3);
        auto busy = quote();
        busy["pc"] = QJsonObject{{"id", 8}, {"name", "Sample PC"}, {"status", 5}};
        f.network.latest->finish(200, busy);
        QCOMPARE(t.state(), QString("busy"));
        QCOMPARE(t.balanceKopecks(), qint64(1777));
        QCOMPARE(t.availableMinutes(), qint64(42));
        for (const auto& pair : {qMakePair(403, QString("forbidden")), qMakePair(404, QString("missing")),
                                 qMakePair(409, QString("busy")), qMakePair(500, QString("service")),
                                 qMakePair(302, QString("service")), qMakePair(0, QString("network"))}) {
            f.loadQuote(8, 0);
            f.network.latest->finish(pair.first);
            QCOMPARE(t.state(), pair.second);
            QCOMPARE(t.priceKopecks(), qint64(-1));
            QCOMPARE(t.availableMinutes(), qint64(-1));
            QCOMPARE(f.account.state(), QString("signedIn"));
        }
    }

    void rejectsWrongPcGameAndInvalidAmountsWithoutPublishingPartialQuote() {
        Fixture f;
        f.signIn();
        auto& t = f.terms;
        auto* before = f.network.latest;
        t.load(0, 3);
        QCOMPARE(t.state(), QString("invalid"));
        t.load(8, -1);
        QCOMPARE(t.state(), QString("invalid"));
        QCOMPARE(f.network.latest, before);
        for (auto bad : {quote(7, 3), quote(8, 4)}) {
            f.loadQuote(8, 3);
            f.network.latest->finish(200, bad);
            QCOMPARE(t.state(), QString("invalid"));
            QVERIFY(t.pcName().isEmpty());
        }
        for (const auto* key : {"game_id", "price", "balance", "bonus_minutes"}) {
            auto bad = quote();
            bad[key] = 1.5;
            f.loadQuote(8, 3);
            f.network.latest->finish(200, bad);
            QCOMPARE(t.state(), QString("invalid"));
            QCOMPARE(t.priceKopecks(), qint64(-1));
        }
        auto badStatus = quote();
        badStatus["pc"] = QJsonObject{{"id", 8}, {"status", "5"}};
        f.loadQuote(8, 3);
        f.network.latest->finish(200, badStatus);
        QCOMPARE(t.state(), QString("invalid"));
        QCOMPARE(t.bonusMinutes(), -1);
    }

    void largeBalancesDoNotOverflowOrRoundUp() {
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
        const auto maximum = (std::numeric_limits<qint64>::max)();
        Fixture f;
        f.signIn();
        auto result = quote();
        result["price"] = maximum;
        result["balance"] = maximum - 1;
        f.loadQuote(8, 3);
        f.network.latest->finish(200, result);
        QCOMPARE(f.terms.availableMinutes(), qint64(59));
        result["price"] = 1;
        f.loadQuote(8, 3);
        f.network.latest->finish(200, result);
        QCOMPARE(f.terms.availableMinutes(), maximum);
#endif
    }

    void replacedRequestAndRevokedSessionDiscardStaleTerms() {
        Fixture f;
        f.signIn();
        auto& t = f.terms;
        t.load(7, 0);
        auto* old = f.network.latest;
        t.load(8, 3);
        old->finish(401);
        QCOMPARE(t.state(), QString("loading"));
        QCOMPARE(f.account.state(), QString("signedIn"));
        f.noActive();
        f.network.latest->finish(200, quote());
        QCOMPARE(t.pcName(), QString("Sample PC"));
        f.account.refresh();
        auto* profileRead = f.network.latest;
        t.load(8, 3);
        f.network.latest->finish(401);
        profileRead->finish(200, {{"result", "success"}, {"user", profile()}});
        QCOMPARE(t.state(), QString("session"));
        QCOMPARE(f.account.state(), QString("signedOut"));
        QCOMPARE(t.priceKopecks(), qint64(-1));
        QVERIFY(t.pcName().isEmpty() && storedToken.isEmpty());
    }

    void rebindDropsAReadFromPreviousAccountAndDestructionClearsQuote() {
        Fixture f;
        f.signIn();
        f.terms.load(8, 3);
        auto* stale = f.network.latest;
        FogHubTest::Network otherNetwork;
        {
            FogHubAccount other(nullptr, &otherNetwork);
            connect(&other, &FogHubAccount::stateChanged, &f.terms, [&]() {
                if (other.state() == "signedIn") f.terms.load(8, 0);
            });
            f.terms.setAccount(&other);
            stale->finish(401);
            QCOMPARE(other.state(), QString("restoring"));
            otherNetwork.latest->finish(200, {{"result", "success"}, {"user", profile()}});
            QCOMPARE(f.terms.state(), QString("loading"));
            otherNetwork.latest->finish(200, page());
            otherNetwork.latest->finish(200, quote());
            QCOMPARE(f.terms.balanceKopecks(), qint64(1777));
        }
        QVERIFY(!f.terms.account());
        QCOMPARE(f.terms.state(), QString("idle"));
        QCOMPARE(f.terms.priceKopecks(), qint64(-1));
        QCOMPARE(f.terms.balanceKopecks(), qint64(0));
    }
};
QTEST_GUILESS_MAIN(RentalTest)
#include "tst_foghubrentalterms.moc"
