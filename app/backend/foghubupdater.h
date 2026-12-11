#pragma once

#include <QObject>
#include <QNetworkAccessManager>
#include <QCryptographicHash>
#include <QSaveFile>
#include <memory>

class FogHubUpdater : public QObject
{
    Q_OBJECT
    Q_PROPERTY(State state READ state NOTIFY changed)
    Q_PROPERTY(QString version READ version NOTIFY changed)
    Q_PROPERTY(int progress READ progress NOTIFY changed)
public:
    enum State { Idle, Available, Downloading, Failed, Ready, Applying };
    Q_ENUM(State)
    explicit FogHubUpdater(QObject* parent = nullptr);
    static void initialize();
    static bool installed();
    static QString profileRoot();
    State state() const { return m_State; }
    QString version() const { return m_Version; }
    int progress() const { return m_Progress; }
    Q_INVOKABLE void check();
    Q_INVOKABLE void download();
    Q_INVOKABLE void apply();
signals:
    void changed();
private:
    void setState(State state);
    void consume(QNetworkReply* reply);
    void readManifest(const QByteArray& data);
    QNetworkAccessManager m_Network;
    std::unique_ptr<QSaveFile> m_Output;
    QCryptographicHash m_Hash{QCryptographicHash::Sha256};
    State m_State = Idle;
    bool m_Checking = false;
    QString m_Version, m_File;
    QByteArray m_Digest;
    qint64 m_Size = 0;
    int m_Progress = 0;
};
