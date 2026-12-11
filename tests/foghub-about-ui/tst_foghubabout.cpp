#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QQmlContext>
#include <QQmlEngine>
#include <QUrl>
#include <QtQuickTest/quicktest.h>

class AboutSetup : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QStringList urls READ urls NOTIFY urlsChanged)

public:
    QStringList urls() const { return m_Urls; }

public slots:
    void applicationAvailable()
    {
        QCoreApplication::setApplicationVersion(QStringLiteral("1.2.3-foghub-test"));
        QDesktopServices::setUrlHandler(QStringLiteral("https"), this, "capture");
    }

    void qmlEngineAvailable(QQmlEngine* engine)
    {
        const QDir tests(QString::fromUtf8(QUICK_TEST_SOURCE_DIR));
        engine->addImportPath(tests.absoluteFilePath(QStringLiteral("../foghub-history-ui/imports")));
        engine->rootContext()->setContextProperty(QStringLiteral("urlCapture"), this);
    }

    void capture(const QUrl& url)
    {
        m_Urls.append(url.toString());
        emit urlsChanged();
    }

    void cleanupTestCase()
    {
        QDesktopServices::unsetUrlHandler(QStringLiteral("https"));
    }

signals:
    void urlsChanged();

private:
    QStringList m_Urls;
};

QUICK_TEST_MAIN_WITH_SETUP(foghubabout, AboutSetup)
#include "tst_foghubabout.moc"
