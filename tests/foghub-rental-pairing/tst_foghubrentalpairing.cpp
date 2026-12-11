#include "computermanager.h"
#include "foghubrentalpairing.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include "settings/compatfetcher.h"
#include <QCryptographicHash>
#include <QJsonArray>
#include <QTemporaryDir>
#include <QtTest>

// Host traffic and streaming are forbidden in this suite, including for a suspended host.
IdentityManager* IdentityManager::get() { qFatal("Unexpected Moonlight network request"); return nullptr; }
QString IdentityManager::getUniqueId() { qFatal("Unexpected Moonlight network request"); return {}; }
QSslConfiguration IdentityManager::getSslConfig() { qFatal("Unexpected Moonlight network request"); return {}; }
extern "C" const char* LiGetLaunchUrlQueryParameters() { qFatal("Unexpected streaming request"); return nullptr; }
bool CompatFetcher::isGfeVersionSupported(QString) { return true; }
QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

namespace {
const QString bindingKey = QStringLiteral("foghub/pairedHosts/1/8");
const QString ownerKey = QStringLiteral("foghub/pairedHostOwners/8");
const QString endpoint = QStringLiteral("127.0.0.1:47989");

QSslCertificate fixtureCert(bool alternate = false)
{
    auto der = QByteArray::fromBase64(
        "MIIBazCCARCgAwIBAgIUT5wpblfXUpnKWKsVe0FthZlzPE4wCgYIKoZIzj0EAwIw"
        "GzEZMBcGA1UEAwwQRm9nSHViIFVuaXQgVGVzdDAeFw0yNjEyMDgyMjEwNTZaFw0y"
        "NjEyMTUyMjEwNTZaMBsxGTAXBgNVBAMMEEZvZ0h1YiBVbml0IFRlc3QwWTATBgcq"
        "hkjOPQIBBggqhkjOPQMBBwNCAAR4ghElOaG8czyMXQ7FKtawyWkg0fGcnt8wRtuV"
        "KJpuVbBvxj2Kn5uV/wON05tYogbnErzoDOQEi6a4Sy/7GPKLozIwMDAdBgNVHQ4E"
        "FgQUoymAfxpqhD6PPSdI97EbfhS5ZNQwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjO"
        "PQQDAgNJADBGAiEA4vhJj1I0xoh5LrF1q0R8+ptHZnIOiQkbTNAgUsSF1twCIQCC"
        "bVO+xiN1klgyeRJQuEIoIQud+XO31sclHG87ZwlatA==");
    if (alternate) der[der.size() - 1] = char(der.back() ^ 1);
    return QSslCertificate(der, QSsl::Der);
}

QJsonObject page(const QJsonArray& rows = {})
{
    const int count = int(rows.size());
    return {{"items", rows}, {"_meta", QJsonObject{{"currentPage", 1}, {"pageCount", count}, {"totalCount", count}}}};
}

QJsonObject repeatQuote()
{
    return {{"result", "success"}, {"pc", QJsonObject{{"id", 8}, {"name", "Sample PC"}, {"status", 1}}},
            {"game_id", 3}, {"price", 2500}, {"balance", 5000}, {"bonus_minutes", 10},
            {"url_moonlight", endpoint}, {"resume", true}, {"requires_pin", false}, {"use_bonus", true}};
}

struct Fixture {
    FogHubTest::Network network;
    FogHubAccount account{nullptr, &network};
    FogHubRentalTerms terms;
    FogHubRentalPairing pairing;
    ComputerManager manager;
    QSettings settings;
    NvComputer host{settings};
    Fixture()
    {
        terms.setAccount(&account);
        account.login("sample", "test");
        network.latest->finish(200, {{"result", "success"}, {"token", "test-token"},
            {"user", QJsonObject{{"id", 1}, {"login", "sample"}, {"balance", 5000}}}});
        host.manualAddress = NvAddress(QStringLiteral("127.0.0.1"), 47989);
        host.uuid = QStringLiteral("test-host");
        host.serverCert = fixtureCert();
        manager.computers.append(&host);
    }

    void bind()
    {
        const QVariantMap row{{"uuid", host.uuid}, {"sha256", host.serverCert.digest(QCryptographicHash::Sha256)},
                              {"address", endpoint}, {"httpsPort", 47984}, {"session", 18}};
        settings.setValue(bindingKey, row);
    }

    bool hint() { return pairing.hasRepeatBinding(&manager, &terms, 8); }

    void open()
    {
        bind();
        QVERIFY(hint());
        terms.load(8, 3, true);
        network.latest->finish(200, page());
        network.latest->finish(200, repeatQuote());
        QVERIFY(terms.canStart() && terms.resume());
    }
    void confirm() { pairing.startForTerms(&manager, &terms); }
    void verifyQuote()
    {
        network.latest->finish(200, page());
        network.latest->finish(200, page());
        network.latest->finish(200, repeatQuote());
    }
    int savedSession() { return settings.value(bindingKey).toMap().value("session").toInt(); }
};
}

class RepeatPairingTest : public QObject {
    Q_OBJECT
    QTemporaryDir profile;
private slots:
    void initTestCase()
    {
        QVERIFY(profile.isValid());
        QCoreApplication::setOrganizationName("FogHubPairingTests");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, profile.path());
        QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, profile.path());
        QVERIFY(!fixtureCert().isNull() && !fixtureCert(true).isNull() && fixtureCert() != fixtureCert(true));
    }
    void init() { QSettings().clear(); }

    void localIdentityAndOwnership()
    {
        Fixture f;
        QVERIFY(!f.hint());
        QVERIFY(!FogHubRentalPairing::isSavedCloudHost(f.host.uuid, f.host.serverCert));
        QCOMPARE(FogHubRentalPairing::savedCloudPcId(f.host.uuid, f.host.serverCert), 0);
        f.bind();
        QCOMPARE(FogHubRentalPairing::savedCloudPcId(f.host.uuid, f.host.serverCert), 8);
        QCOMPARE(FogHubRentalPairing::savedCloudPcId(f.host.uuid, fixtureCert(true)), 0);
        QVERIFY(f.hint());
        QVERIFY(FogHubRentalPairing::isSavedCloudHost(f.host.uuid, f.host.serverCert));
        QVERIFY(!FogHubRentalPairing::isSavedCloudHost("other", f.host.serverCert));
        QVERIFY(!FogHubRentalPairing::isSavedCloudHost(f.host.uuid, fixtureCert(true)));
        QVERIFY(!FogHubRentalPairing::isSavedCloudHost(f.host.uuid, QSslCertificate()));
        QVERIFY(!f.pairing.hasRepeatBinding(&f.manager, &f.terms, 9));
        f.settings.setValue("foghub/pairedHosts/2/8", f.settings.value(bindingKey));
        QVERIFY(!f.hint());
        f.settings.setValue(ownerKey, 1);
        QVERIFY(f.hint());
        f.settings.setValue(ownerKey, 2);
        QVERIFY(!f.hint());
        f.settings.setValue(ownerKey, 1);
        f.account.logout();
        QVERIFY(!f.hint());
        QCOMPARE(f.manager.discoveries + f.manager.pairings, 0);
    }

    void oneHostCannotAuthorizeTwoProviderPcs()
    {
        Fixture f;
        f.bind();
        f.settings.setValue("foghub/pairedHosts/2/9", f.settings.value(bindingKey));
        QCOMPARE(FogHubRentalPairing::savedCloudPcId(f.host.uuid, f.host.serverCert), 0);
        QVERIFY(!f.hint());
        QVERIFY(FogHubRentalPairing::isSavedCloudHost(f.host.uuid, f.host.serverCert));
        QCOMPARE(f.manager.discoveries + f.manager.pairings, 0);
    }

    void receiptOnAnotherPage()
    {
        Fixture f;
        f.open();
        f.confirm();
        QCOMPARE(f.terms.startState(), QString("checking"));
        f.verifyQuote();
        QCOMPARE(f.network.method, QNetworkAccessManager::PostOperation);
        QVERIFY(f.network.sent.value("resume").toBool() && !f.network.sent.contains("pin"));
        QCOMPARE(f.savedSession(), 18);
        f.pairing.reset();
        f.network.latest->finish(200, {{"result", "success"}, {"with_resume", true}, {"pc", QJsonObject{{"id", 8}}},
            {"session", QJsonObject{{"id", 77}, {"pc_id", 8}, {"game_id", 3}, {"status", 1}}}});
        QCOMPARE(f.terms.sessionId(), qint64(77));
        QCOMPARE(f.savedSession(), 77);
        QCOMPARE(f.settings.value(ownerKey).toInt(), 1);
        QCOMPARE(f.manager.discoveries + f.manager.pairings, 0);
    }

    void firstPairUsesNativePin()
    {
        Fixture f;
        f.host.serverCert = QSslCertificate();
        f.host.state = NvComputer::CS_ONLINE;
        f.host.activeAddress = f.host.manualAddress;
        auto firstQuote = repeatQuote();
        firstQuote["resume"] = false;
        firstQuote["requires_pin"] = true;
        QVERIFY(!f.hint());
        f.terms.load(8, 3, false);
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, firstQuote);
        f.confirm();
        QCOMPARE(f.manager.pairings, 1);
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, page());
        f.network.latest->finish(200, firstQuote);
        QCOMPARE(f.network.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(f.network.sent.value("pin").toString(), QString("0123"));
        QCOMPARE(f.network.sent.value("resume"), QJsonValue(false));
    }

    void differentActiveRentalDoesNotClaimReceipt()
    {
        Fixture f;
        f.open();
        f.confirm();
        f.network.latest->finish(200, page({QJsonObject{{"id", 99}, {"pc_id", 8}, {"game_id", 3}, {"status", 1}}}));
        QCOMPARE(f.terms.startState(), QString("active"));
        QCOMPARE(f.savedSession(), 18);
        QVERIFY(!f.terms.startedHere());
    }

    void localChangesBeforeApproval_data()
    {
        QTest::addColumn<QString>("change");
        for (const char* name : {"hostId", "certificate", "bothCopiesRotated", "address", "owner", "removed", "duplicate"})
            QTest::newRow(name) << QString::fromLatin1(name);
    }
    void localChangesBeforeApproval()
    {
        QFETCH(QString, change);
        Fixture f;
        f.open();
        if (change == "hostId") f.host.uuid = "replacement";
        else if (change == "certificate") f.host.serverCert = fixtureCert(true);
        else if (change == "bothCopiesRotated") { f.host.serverCert = fixtureCert(true); f.bind(); }
        else if (change == "address") f.host.manualAddress.setPort(47988);
        else if (change == "owner") f.settings.setValue(ownerKey, 2);
        else if (change == "removed") f.manager.computers.clear();
        else f.manager.computers.append(&f.host);
        auto* before = f.network.latest;
        f.confirm();
        QCOMPARE(f.pairing.state(), QString("pairChanged"));
        QCOMPARE(f.network.latest, before);
        QCOMPARE(f.manager.discoveries + f.manager.pairings, 0);
    }

    void changesBeforePost_data()
    {
        QTest::addColumn<bool>("navigateAway");
        QTest::newRow("cert rotated") << false;
        QTest::newRow("page left") << true;
    }
    void changesBeforePost()
    {
        QFETCH(bool, navigateAway);
        Fixture f;
        f.open();
        f.confirm();
        if (navigateAway) f.pairing.reset();
        else f.host.serverCert = fixtureCert(true);
        f.verifyQuote();
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.terms.startError(), QString("binding"));
        QCOMPARE(f.savedSession(), 18);
        QCOMPARE(f.manager.discoveries + f.manager.pairings, 0);
    }
};

QTEST_GUILESS_MAIN(RepeatPairingTest)
#include "tst_foghubrentalpairing.moc"
