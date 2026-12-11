#pragma once

#include "foghubrentalterms.h"

#include <QPointer>
#include <QAtomicInt>
#include <QSharedPointer>
#include <QSslCertificate>

class FogHubPairingAttempt;
class ComputerManager;

class FogHubRentalPairing : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY changed)

public:
    explicit FogHubRentalPairing(QObject* parent = nullptr) : QObject(parent) {}
    ~FogHubRentalPairing() override;

    QString state() const { return m_State; }
    static bool isSavedCloudHost(const QString& uuid, const QSslCertificate& cert);
    static int savedCloudPcId(const QString& uuid, const QSslCertificate& cert);
    Q_INVOKABLE bool hasRepeatBinding(QObject* manager, FogHubRentalTerms* terms, int pcId);
    Q_INVOKABLE void startForTerms(QObject* manager, FogHubRentalTerms* terms, QObject* computerList = nullptr);
    Q_INVOKABLE bool hasSavedHost(QObject* manager, FogHubRentalTerms* terms);
    Q_INVOKABLE void openForActive(QObject* manager, FogHubRentalTerms* terms);
    Q_INVOKABLE void reset();

signals:
    void changed();
    void hostReady(int computerIndex, QString computerName);

private:
    void startRepeat(ComputerManager* manager, FogHubRentalTerms* terms);
    void detach();
    void update();
    void setState(const QString& state);

    QPointer<FogHubPairingAttempt> m_Attempt;
    struct {
        QPointer<FogHubRentalTerms> terms;
        qint64 owner = 0;
        int pcId = 0;
        QString uuid;
        QSslCertificate cert;
    } m_RepeatHint;
    QPointer<FogHubRentalTerms> m_Terms;
    QPointer<ComputerManager> m_WatchedManager;
    QSharedPointer<QAtomicInt> m_StopCheck;
    QString m_State = QStringLiteral("idle");
    QJsonObject m_Approval;
    quint64 m_Generation = 0;
};
