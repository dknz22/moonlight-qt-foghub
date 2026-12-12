#pragma once

#include <QElapsedTimer>
#include <QJsonObject>
#include <QPointer>
#include <QProcess>
#include <QTimer>
#include <QVariantMap>

class FogHubRentalTerms;

// One instance per rental page. The tray uses its own instance and event loop
// because the Qt GUI thread belongs to SDL while a game is on screen.
class FogHubVoice : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool armed READ armed WRITE setArmed NOTIFY armedChanged)
    Q_PROPERTY(QVariantMap options READ options NOTIFY changed)
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(int level READ level NOTIFY levelChanged)
    Q_PROPERTY(bool testing READ testing NOTIFY changed)
public:
    explicit FogHubVoice(QObject* parent = nullptr);
    ~FogHubVoice() override;
    bool available() const;
    bool armed() const { return m_Armed; }
    void setArmed(bool value);
    QVariantMap options() const { return m_Options; }
    QVariantList devices() const { return m_Devices; }
    QString state() const { return m_State; }
    int level() const { return m_Level; }
    bool testing() const { return m_Test; }

    Q_INVOKABLE void configure(const QString& name, const QVariant& value);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void test(bool start);
    Q_INVOKABLE void bind(QObject* rental, const QString& pc);
    Q_INVOKABLE void begin();
    Q_INVOKABLE void end();
    Q_INVOKABLE void retry();
    Q_INVOKABLE void pasteLink();

#ifdef Q_OS_WIN
    static int trayMain(int argc, char** argv);
#endif
signals:
    void armedChanged();
    void changed();
    void devicesChanged();
    void levelChanged();

private:
    void setState(const QString& code);
    void setLevel(int value);
    void startAudio();
    void stopAudio();
    void readAudio();
    void finished();
    void updateControls();
    void pollKeys();
    void save();
    QJsonObject controls() const;

    QPointer<FogHubRentalTerms> m_Rental;
    qint64 m_Session = 0;
    QString m_Pc;
    QJsonObject m_Endpoint;
    QVariantMap m_Options;
    QVariantList m_Devices;
    QProcess m_Tray, m_Audio, m_Listing;
    QTimer m_Keys, m_Timeout, m_Retry;
    QElapsedTimer m_Quiet;
    QString m_State = "off", m_Result;
    int m_Level = 0, m_Retries = 0, m_Ticks = 0;
    bool m_Armed = false, m_Test = false, m_InTray = false, m_Legacy = false;
    bool m_Stopped = true, m_Held = false, m_ToggleDown = true;
    bool m_TrayStarted = false;
};
