#include "foghubwallet.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QBuffer>
#include <QDesktopServices>
#include <QJsonArray>
#include <QImage>
#include <QProcess>
#include <QTemporaryDir>
#include <QUrlQuery>
#include <QtTest>

namespace {
QByteArray storedToken;
QJsonObject profile() {
    return {{"id", 1}, {"login", "sample"}, {"balance", 0}};
}
QJsonObject debit() {
    return {{"id", 3}, {"type", 2}, {"date_in", "12.03.2026 10:30:45"}, {"value", -1500},
            {"type_text", "Sample debit"}, {"description", "Sample session"},
            {"session_id", 9}, {"session_price", 1500}, {"unrequested", "hidden"}};
}
QJsonObject operationPage(const QJsonArray& rows, int page, int pages, int total) {
    return {{"items", rows}, {"_meta", QJsonObject{{"currentPage", page}, {"pageCount", pages}, {"totalCount", total}}}};
}
QJsonObject plan(int id, int price, int bonus) {
    return {{"id", id}, {"price", price}, {"bonus", bonus}, {"title", "Test plan"},
            {"name", "Test"}, {"description", "Test description"}, {"unrequested", "hidden"}};
}
class CheckoutReply : public FogHubTest::Reply {
public:
    using Reply::Reply;
    void emailError(int status) {
        validation.setData(R"([{"field":"email","message":"Example validation message"}])");
        validation.open(ReadOnly);
        finish(status);
    }
    qint64 bytesAvailable() const override {
        return validation.isOpen() ? validation.bytesAvailable() : Reply::bytesAvailable();
    }
protected:
    qint64 readData(char* data, qint64 max) override {
        return validation.isOpen() ? validation.read(data, max) : Reply::readData(data, max);
    }
private:
    QBuffer validation;
};
class Network : public FogHubTest::Network {
public:
    int posts = 0;
    CheckoutReply* checkout = nullptr;
    QPointer<QIODevice> upload;
protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& req, QIODevice* body) override {
        if (req.url().path() != "/gamer/user/pay") return FogHubTest::Network::createRequest(op, req, body);
        ++posts;
        method = op;
        upload = body;
        sent = body ? QJsonDocument::fromJson(body->readAll()).object() : QJsonObject();
        latest = checkout = new CheckoutReply(req, this);
        return checkout;
    }
};
QJsonObject invoice(const QString& provider = "yookassa", int amount = 500) {
    return {{"result", "success"}, {"payment_id", 45}, {"amount", amount}, {"provider", provider},
            {"confirmation_url", "https://checkout.example.test/confirmation"},
            {"payment_url", "https://checkout.example.test/merchant?ref=a%2Bb"}};
}
class TestWallet : public FogHubWallet {
public:
    bool browserAvailable = true;
    mutable QString copied;
protected:
    bool launchPaymentUrl(const QUrl& url) const override {
        return browserAvailable && FogHubWallet::launchPaymentUrl(url);
    }
    bool writePaymentClipboard(const QString& text) const override {
        copied = text;
        return true;
    }
};
struct Fixture {
    Network network;
    FogHubAccount account{nullptr, &network};
    TestWallet wallet;
    Fixture() { wallet.setAccount(&account); }
    void signIn() {
        account.login("sample", "test");
        network.latest->finish(200, {{"result", "success"}, {"token", "test-bearer"}, {"user", profile()}});
    }
    void prepareCheckout() {
        signIn();
        wallet.loadPlans();
        network.latest->finish(200, {{"items", QJsonArray{plan(3, 500, 50)}}});
    }
};
}
QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& token) { storedToken = token; }
void FogHubTokenStore::clear() { storedToken.clear(); }

class WalletTest : public QObject {
    Q_OBJECT
    QList<QUrl> opened;
public slots:
    void captureUrl(const QUrl& url) { opened.append(url); }
private slots:
    void init() {
        storedToken.clear();
        opened.clear();
        QDesktopServices::setUrlHandler("https", this, "captureUrl");
    }
    void cleanup() { QDesktopServices::unsetUrlHandler("https"); }
    void fallbackSharesOnlyTheApprovedInvoiceAndNeverReposts() {
        Fixture f;
        f.prepareCheckout();
        const QString link = QStringLiteral("https://checkout.example.test/касса?sig=a%2Bb%2f&n=2#pay");
        auto data = invoice("robokassa", 525);
        data["payment_url"] = link;
        f.wallet.createCheckout(3, "");
        f.network.checkout->finish(200, data);
        QVERIFY(!f.wallet.revealCheckoutFallback());
        QVERIFY(!f.wallet.copyCheckoutLink());
        QVERIFY(f.wallet.checkoutFallbackLink().isEmpty());
        f.wallet.browserAvailable = false;
        QVERIFY(!f.wallet.openCheckout());
        QCOMPARE(f.wallet.checkoutFallbackLink(), link);
        QVERIFY(f.wallet.checkoutQrImage().startsWith("data:image/png;base64,"));
        QVERIFY(f.wallet.copyCheckoutLink());
        QCOMPARE(f.wallet.copied, link);
        f.wallet.browserAvailable = true;
        QVERIFY(f.wallet.openCheckout());
        QCOMPARE(opened.last(), QUrl(link, QUrl::StrictMode));
        QCOMPARE(f.network.posts, 1);
        f.account.logout();
        QVERIFY(f.wallet.checkoutFallbackLink().isEmpty());
        QVERIFY(f.wallet.checkoutQrImage().isEmpty());
        QVERIFY(!f.wallet.revealCheckoutFallback());
        QVERIFY(!f.wallet.copyCheckoutLink());
    }
    void acceptedBrowserSupportsManualRevealAndOversizedLinksCanStillBeCopied() {
        Fixture f;
        f.prepareCheckout();
        auto data = invoice();
        const QString link = QStringLiteral("https://checkout.example.test/") + QString(4000, 'a');
        data["confirmation_url"] = link;
        f.wallet.createCheckout(3, "");
        f.network.checkout->finish(200, data);
        QVERIFY(f.wallet.openCheckout());
        QVERIFY(f.wallet.checkoutFallbackLink().isEmpty());
        QVERIFY(f.wallet.revealCheckoutFallback());
        QCOMPARE(f.wallet.checkoutFallbackLink(), link);
        QVERIFY(f.wallet.checkoutQrImage().isEmpty());
        QVERIFY(f.wallet.copyCheckoutLink());
        QCOMPARE(f.wallet.copied, link);
        f.wallet.clearCheckout();
        QVERIFY(f.wallet.checkoutFallbackLink().isEmpty());
        f.wallet.createCheckout(3, "");
        f.network.checkout->finish(200, invoice("yookassa", 700));
        QVERIFY(!f.wallet.copyCheckoutLink());
        QVERIFY(!f.wallet.revealCheckoutFallback());
        QCOMPARE(f.network.posts, 2);
    }
    void decodeLocalQrIndependently() {
        const QString zxing = qEnvironmentVariable("FOGHUB_TEST_ZXING_JAR");
        const QString java = qEnvironmentVariable("FOGHUB_TEST_JAVA");
        if (zxing.isEmpty() || java.isEmpty()) QSKIP("Set FOGHUB_TEST_JAVA and FOGHUB_TEST_ZXING_JAR for independent QR decoding");
        Fixture f;
        f.prepareCheckout();
        const QString link = QStringLiteral("https://pay.example.test/касса?signature=%2Fa%2Bb%3D&target=%26#pay");
        auto data = invoice();
        data["confirmation_url"] = link;
        f.wallet.createCheckout(3, "");
        f.network.checkout->finish(200, data);
        f.wallet.browserAvailable = false;
        QVERIFY(!f.wallet.openCheckout());
        const QString image = f.wallet.checkoutQrImage();
        const auto bytes = QByteArray::fromBase64(image.section(',', 1).toLatin1());
        const auto qr = QImage::fromData(bytes, "PNG");
        QVERIFY(!qr.isNull());
        QCOMPARE(qr.width(), qr.height());
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const auto path = directory.filePath("fixture.png");
        QVERIFY(qr.scaled(qr.size() * 5, Qt::IgnoreAspectRatio, Qt::FastTransformation).save(path));
        QProcess decoder;
        decoder.start(java, {"--class-path", zxing, QFINDTESTDATA("DecodeFixture.java"), path});
        // The Java source launcher compiles the fixture on startup.
        QVERIFY2(decoder.waitForFinished(60000), qPrintable(decoder.errorString()));
        QCOMPARE(decoder.exitStatus(), QProcess::NormalExit);
        QVERIFY2(decoder.exitCode() == 0, decoder.readAllStandardError().constData());
        QCOMPARE(QString::fromUtf8(decoder.readAllStandardOutput()), link);
    }
    void checkoutCreatesOnceAndOpensOnlyOnExplicitRequest() {
        Fixture f;
        f.prepareCheckout();
        auto& w = f.wallet;
        w.createCheckout(3, " sample@example.test ");
        QCOMPARE(w.checkoutState(), QString("creating"));
        QCOMPARE(f.network.posts, 1);
        QCOMPARE(f.network.method, QNetworkAccessManager::PostOperation);
        auto* reply = f.network.checkout;
        const auto req = reply->request();
        QCOMPARE(req.url().toString(), QString("https://foghub.ru/gamer/user/pay"));
        QCOMPARE(req.rawHeader("Authorization"), QByteArray("Bearer test-bearer"));
        QCOMPARE(req.attribute(QNetworkRequest::RedirectPolicyAttribute).toInt(), int(QNetworkRequest::ManualRedirectPolicy));
        QCOMPARE(f.network.sent, QJsonObject({{"plan_id", 3}, {"email", "sample@example.test"}}));
        QVERIFY(req.attribute(QNetworkRequest::DoNotBufferUploadDataAttribute).toBool());
        QVERIFY(req.header(QNetworkRequest::ContentLengthHeader).toInt() > 0);
        QVERIFY(f.network.upload && f.network.upload->isSequential() && !f.network.upload->reset());
        w.createCheckout(3, {});
        QCOMPARE(f.network.posts, 1);
        reply->finish(200, invoice("robokassa", 525)); // A price change requires the displayed amount.
        QCOMPARE(w.checkoutState(), QString("ready"));
        QCOMPARE(w.checkoutAmount(), 525);
        QCOMPARE(w.checkoutProvider(), QString("robokassa"));
        QVERIFY(opened.isEmpty());
        w.createCheckout(3, {});
        QCOMPARE(f.network.posts, 1);
        QVERIFY(w.openCheckout());
        QCOMPARE(opened, QList<QUrl>({QUrl("https://checkout.example.test/merchant?ref=a%2Bb")}));
        w.clearCheckout();
        QCOMPARE(w.checkoutState(), QString("idle"));
        QVERIFY(!w.openCheckout());
        w.createCheckout(3, "   ");
        QCOMPARE(f.network.sent, QJsonObject({{"plan_id", 3}}));
        f.network.checkout->finish(200, invoice());
        QVERIFY(w.openCheckout());
        QCOMPARE(opened.last(), QUrl("https://checkout.example.test/confirmation"));
    }
    void failedOrAmbiguousCheckoutDoesNotOpenOrRetry() {
        Fixture f;
        f.prepareCheckout();
        auto& w = f.wallet;
        for (const int status : {0, 302, 500}) {
            w.createCheckout(3, {});
            const int posts = f.network.posts;
            f.network.checkout->finish(status, invoice());
            QCOMPARE(w.checkoutState(), QString("uncertain"));
            w.createCheckout(3, {});
            QCOMPARE(f.network.posts, posts);
            QVERIFY(!w.openCheckout());
            w.clearCheckout();
        }
        for (const auto* url : {"http://checkout.example.test/pay", "/local", "https://a@checkout.example.test",
                                "https://@checkout.example.test/pay", "file:///test", "https:///empty"}) {
            w.createCheckout(3, {});
            auto response = invoice();
            response["confirmation_url"] = url;
            f.network.checkout->finish(200, response);
            QCOMPARE(w.checkoutState(), QString("uncertain"));
            QVERIFY(!w.openCheckout());
            w.clearCheckout();
        }
        for (const char* key : {"payment_id","amount","provider","result","confirmation_url"}) {
            w.createCheckout(3, {});
            auto response = invoice();
            response.remove(key);
            f.network.checkout->finish(200, response);
            QCOMPARE(w.checkoutState(), QString("uncertain"));
            w.clearCheckout();
        }
        QVERIFY(opened.isEmpty());
    }
    void checkoutDistinguishesValidationMissingPlanAndExpiredAccount() {
        Fixture f;
        auto& w = f.wallet;
        w.createCheckout(3, {});
        QCOMPARE(w.checkoutState(), QString("session"));
        f.prepareCheckout();
        w.createCheckout(4, {});
        QCOMPARE(w.checkoutState(), QString("planGone"));
        QCOMPARE(f.network.posts, 0);
        for (const int status : {400,422}) {
            w.createCheckout(3, "player@example.test");
            f.network.checkout->emailError(status);
            QCOMPARE(w.checkoutState(), QString("invalidEmail"));
            QVERIFY(!w.openCheckout());
        }
        w.createCheckout(3, {});
        f.network.checkout->finish(400);
        QCOMPARE(w.checkoutState(), QString("rejected"));
        w.createCheckout(3, {});
        f.network.checkout->finish(404);
        QCOMPARE(w.checkoutState(), QString("planGone"));
        w.createCheckout(3, {});
        f.network.checkout->finish(401);
        QCOMPARE(f.account.state(), QString("signedOut"));
        QCOMPARE(w.checkoutState(), QString("session"));
        QVERIFY(storedToken.isEmpty() && !w.openCheckout());
    }
    void abandoningCheckoutDiscardsLateConfirmationAndUnauthorizedResponses() {
        Fixture f;
        f.prepareCheckout();
        auto& w = f.wallet;
        w.createCheckout(3, {});
        auto* old = f.network.checkout;
        w.clearCheckout();
        w.createCheckout(3, {});
        old->finish(401);
        QCOMPARE(f.account.state(), QString("signedIn"));
        QCOMPARE(w.checkoutState(), QString("creating"));
        f.network.checkout->finish(200, invoice());
        f.account.logout();
        QVERIFY(!w.openCheckout());
        QVERIFY(w.checkoutProvider().isEmpty());
        QCOMPARE(w.checkoutAmount(), 0);
        old->finish(200, invoice());
        QVERIFY(!w.openCheckout());
        QVERIFY(opened.isEmpty());
    }
    void operationFiltersCostsAndClampedPage() {
        Fixture f;
        auto& w = f.wallet;
        w.loadOperations(1, 0, {});
        QVERIFY(!f.network.latest);
        QCOMPARE(w.operationsError(), QString("session"));
        f.signIn();
        w.loadOperations(3, 2, "2026-03-12");
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        const auto req = f.network.latest->request();
        QCOMPARE(req.url().host(), QString("foghub.ru"));
        QCOMPARE(req.url().path(), QString("/gamer/user/operations"));
        QCOMPARE(req.rawHeader("Authorization"), QByteArray("Bearer test-bearer"));
        QCOMPARE(req.attribute(QNetworkRequest::RedirectPolicyAttribute).toInt(), int(QNetworkRequest::ManualRedirectPolicy));
        QUrlQuery query(req.url());
        QCOMPARE(query.queryItemValue("type"), QString("2"));
        QCOMPARE(query.queryItemValue("date_in"), QString("2026-03-12"));
        QCOMPARE(query.queryItemValue("page"), QString("3"));
        QVERIFY(!query.queryItemValue("fields").contains("session_"));
        f.network.latest->finish(200, operationPage({debit()}, 2, 2, 25));
        QCOMPARE(w.currentPage(), 2);
        QCOMPARE(w.pageCount(), 2);
        QCOMPARE(w.totalCount(), 25);
        const auto row = w.operations().first().toMap();
        QCOMPARE(row.value("value").toLongLong(), qint64(-1500));
        QVERIFY(!row.contains("session_price") && !row.contains("session_id"));
        QVERIFY(!row.contains("unrequested"));
        w.loadOperations(1, 2, "2026-03-12");
        f.network.latest->finish(503);
        QCOMPARE(w.currentPage(), 2);
        QCOMPARE(w.operationsError(), QString("service"));
        w.loadOperations(1, 0, {});
        query = QUrlQuery(f.network.latest->url());
        QVERIFY(!query.hasQueryItem("type") && !query.hasQueryItem("date_in"));
        QVERIFY(w.operations().isEmpty());
        auto credit = debit();
        credit["type"] = 1;
        credit["value"] = 0;
        f.network.latest->finish(200, operationPage({credit}, 1, 1, 1));
        QCOMPARE(w.operations().first().toMap().value("value").toLongLong(), qint64(0));
    }
    void plansUseRublesAndLoadIndependentlyOfOperations() {
        Fixture f;
        f.signIn();
        auto& w = f.wallet;
        w.loadOperations(1, 0, {});
        auto* pending = f.network.latest;
        w.loadPlans();
        QCOMPARE(f.network.method, QNetworkAccessManager::GetOperation);
        QCOMPARE(f.network.latest->url().toString(), QString("https://foghub.ru/gamer/user/plans"));
        QVERIFY(w.operationsBusy() && w.plansBusy());
        f.network.latest->finish(200, {{"items", QJsonArray{plan(3, 500, 50), plan(1, 0, 0)}}});
        QCOMPARE(w.plans().size(), 2);
        auto first = w.plans().first().toMap();
        QCOMPARE(first.value("price").toInt(), 500);
        QCOMPARE(first.value("bonus").toInt(), 50);
        QCOMPARE(first.value("description").toString(), QString("Test description"));
        QVERIFY(!first.contains("unrequested"));
        QCOMPARE(w.plans().last().toMap().value("bonus").toInt(), 0);
        QVERIFY(w.operationsBusy() && !w.plansBusy());
        pending->finish(200, operationPage({}, 1, 0, 0));
        QCOMPARE(w.currentPage(), 1);
        QCOMPARE(w.totalCount(), 0);
        w.loadPlans();
        f.network.latest->finish(200, {{"items", QJsonArray{plan(2, 50, 0), plan(4, 300, -200)}}});
        QCOMPARE(w.plansError(), QString("invalid"));
        QCOMPARE(w.plans().size(), 2);
        QCOMPARE(w.plans().first().toMap().value("id").toInt(), 3);
    }
    void rejectsMalformedInputsAndPartialPages() {
        Fixture f;
        f.signIn();
        auto& w = f.wallet;
        auto* original = f.network.latest;
        w.loadOperations(1, 1, "2026-02-31");
        QCOMPARE(w.operationsError(), QString("invalid"));
        w.loadOperations(1, 3, {});
        QCOMPARE(w.operationsError(), QString("invalid"));
        QCOMPARE(f.network.latest, original);
        for (const char* key : {"id", "value", "type", "date_in"}) {
            auto broken = debit();
            broken.remove(key);
            w.loadOperations(1, 0, {});
            f.network.latest->finish(200, operationPage({debit(), broken}, 1, 1, 2));
            QCOMPARE(w.operationsError(), QString("invalid"));
            QVERIFY(w.operations().isEmpty());
        }
        w.loadOperations(1, 0, {});
        f.network.latest->finish(200, operationPage({debit()}, 2, 3, 49));
        QCOMPARE(w.operationsError(), QString("invalid"));
        w.loadPlans();
        f.network.latest->finish(302, {{"items", QJsonArray{plan(1, 100, 25)}}});
        QCOMPARE(w.plansError(), QString("service"));
        QVERIFY(w.plans().isEmpty());
    }
    void staleReplyAndRevokedSessionCannotRestoreWalletOrProfile() {
        Fixture f;
        f.signIn();
        auto& w = f.wallet;
        w.loadPlans();
        f.network.latest->finish(200, {{"items", QJsonArray{plan(1, 500, 0)}}});
        w.loadOperations(1, 0, {});
        auto* old = f.network.latest;
        w.loadOperations(1, 1, {});
        old->finish(401);
        QVERIFY(w.operationsBusy() && f.account.state() == "signedIn");
        f.network.latest->finish(200, operationPage({debit()}, 1, 1, 1));
        f.account.refresh();
        auto* profileRead = f.network.latest;
        w.loadOperations(1, 0, {});
        auto* operations = f.network.latest;
        w.loadPlans();
        f.network.latest->finish(403);
        QCOMPARE(w.plansError(), QString("forbidden"));
        QCOMPARE(f.account.state(), QString("signedIn"));
        QVERIFY(w.operationsBusy() && f.account.busy());
        w.loadPlans();
        f.network.latest->finish(401);
        operations->finish(200, operationPage({debit()}, 1, 1, 1));
        profileRead->finish(200, {{"result", "success"}, {"user", profile()}});
        QCOMPARE(f.account.state(), QString("signedOut"));
        QVERIFY(!w.operationsBusy() && !w.plansBusy() && !f.account.busy());
        QVERIFY(w.operations().isEmpty() && w.plans().isEmpty());
        QVERIFY(storedToken.isEmpty());
    }
    void rebindDropsOldAccountAndRestoreCanStartRequestsImmediately() {
        Fixture f;
        f.signIn();
        f.wallet.loadPlans();
        auto* old = f.network.latest;
        FogHubTest::Network otherNetwork;
        {
            FogHubAccount other(nullptr, &otherNetwork);
            connect(&other, &FogHubAccount::stateChanged, &f.wallet, [&]() {
                if (other.state() == "signedIn") f.wallet.loadPlans();
            });
            f.wallet.setAccount(&other);
            old->finish(401);
            QCOMPARE(other.state(), QString("restoring"));
            otherNetwork.latest->finish(200, {{"result", "success"}, {"user", profile()}});
            QVERIFY(f.wallet.plansBusy());
            otherNetwork.latest->finish(200, {{"items", QJsonArray{plan(1, 500, 0)}}});
            QCOMPARE(f.wallet.plans().size(), 1);
            f.wallet.loadOperations(1, 0, {});
        }
        QVERIFY(!f.wallet.account() && !f.wallet.operationsBusy());
        QVERIFY(f.wallet.plans().isEmpty());
    }
};
QTEST_GUILESS_MAIN(WalletTest)
#include "tst_foghubwallet.moc"
