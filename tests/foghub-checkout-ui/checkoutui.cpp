#include "foghubwallet.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QtQuickTest/quicktest.h>
#include <QQmlContext>
#include <QQmlEngine>
#include <QJsonArray>

QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

class FixtureNetwork : public FogHubTest::Network {
public:
    int posts = 0;
protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& req, QIODevice* body) override {
        if (op == PostOperation && req.url().path() == "/gamer/user/pay") ++posts;
        return Network::createRequest(op, req, body);
    }
};

class Wallet : public FogHubWallet {
public:
    bool browserAvailable = false;
    mutable QString copied;
    mutable int opens = 0;
protected:
    bool launchPaymentUrl(const QUrl&) const override { ++opens; return browserAvailable; }
    bool writePaymentClipboard(const QString& text) const override { copied = text; return true; }
};

class Fixture : public QObject {
    Q_OBJECT
    Q_PROPERTY(FogHubWallet* wallet READ wallet CONSTANT)
public:
    FogHubWallet* wallet() { return &m_Wallet; }
    Q_INVOKABLE int opens() const { return m_Wallet.opens; }
    Q_INVOKABLE int posts() const { return m_Net.posts; }
    Q_INVOKABLE QString copied() const { return m_Wallet.copied; }
    Q_INVOKABLE void setBrowser(bool available) { m_Wallet.browserAvailable = available; }
    Q_INVOKABLE void begin() {
        m_Account.logout();
        m_Wallet.setAccount(&m_Account);
        m_Account.login("fixture", "fixture");
        m_Net.latest->finish(200, {{"result","success"}, {"token","local-test"}, {"user",QJsonObject{
                {"id",1},{"balance",0},{"login","fixture"}}}});
        m_Net.posts = m_Wallet.opens = 0;
        m_Wallet.copied.clear();
    }
    Q_INVOKABLE void plans() {
        m_Net.latest->finish(200, {{"items", QJsonArray{QJsonObject{{"id",3},{"price",500},{"bonus",0}}}}});
    }
    Q_INVOKABLE void invoice(int amount, const QString& link) {
        m_Net.latest->finish(200, {{"result","success"},{"payment_id",77},{"provider","robokassa"},
                {"amount",amount},{"payment_url",link}});
    }
private:
    FixtureNetwork m_Net;
    FogHubAccount m_Account{nullptr, &m_Net};
    Wallet m_Wallet;
};

class Setup : public QObject {
    Q_OBJECT
public slots:
    void applicationAvailable() {
        qmlRegisterUncreatableType<FogHubAccount>("TestWallet", 1, 0, "Account", "Account fixture");
        qmlRegisterUncreatableType<FogHubWallet>("TestWallet", 1, 0, "Wallet", "Wallet fixture");
    }
    void qmlEngineAvailable(QQmlEngine* engine) {
        auto* fixture = new Fixture;
        fixture->setParent(engine);
        engine->rootContext()->setContextProperty("checkoutFixture", fixture);
    }
};
QUICK_TEST_MAIN_WITH_SETUP(foghubcheckoutui, Setup)
#include "checkoutui.moc"
