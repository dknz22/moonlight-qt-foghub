#include "foghubaccessform.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QtQuickTest/quicktest.h>
#include <QQmlContext>
#include <QQmlEngine>

QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

class Fixture : public QObject {
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account CONSTANT)
public:
    FogHubTest::Network net;
    FogHubAccount user{nullptr, &net};
    FogHubAccount* account() { return &user; }
    Q_INVOKABLE QString path() const { return net.latest ? net.latest->url().path() : QString(); }
    Q_INVOKABLE QVariantMap payload() const { return net.sent.toVariantMap(); }
    Q_INVOKABLE void finish(int status, const QVariantMap& body) {
        if (net.latest) net.latest->finish(status, QJsonObject::fromVariantMap(body));
        net.latest = nullptr;
    }
};

class Setup : public QObject {
    Q_OBJECT
public slots:
    void applicationAvailable() {
        qmlRegisterType<FogHubAccessForm>("FogHubAccessForm", 1, 0, "FogHubAccessForm");
        qmlRegisterUncreatableType<FogHubAccount>("TestAccount", 1, 0, "Account", "Account fixture");
    }
    void qmlEngineAvailable(QQmlEngine* engine) {
        auto* fixture = new Fixture;
        fixture->setParent(engine);
        engine->rootContext()->setContextProperty("accessFixture", fixture);
    }
};
QUICK_TEST_MAIN_WITH_SETUP(foghubaccessui, Setup)
#include "accessui.moc"
