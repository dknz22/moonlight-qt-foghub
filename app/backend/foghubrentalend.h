#pragma once

#include "foghubaccount.h"
#include <QPointer>

class FogHubEndAttempt;

class FogHubRentalEnd : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(qint64 sessionId READ sessionId NOTIFY changed)
    Q_PROPERTY(int pcId READ pcId NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    explicit FogHubRentalEnd(QObject* parent = nullptr) : QObject(parent) {}
    ~FogHubRentalEnd() override;

    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    qint64 sessionId() const;
    int pcId() const;
    QString state() const;
    QString error() const;

    Q_INVOKABLE void prepare(qint64 sessionId, int pcId);
    Q_INVOKABLE void confirm(qint64 sessionId, int pcId);
    Q_INVOKABLE void checkStatus();
    Q_INVOKABLE void cancel();

signals:
    void accountChanged();
    void changed();

private:
    void detach();
    QPointer<FogHubAccount> m_Account;
    QPointer<FogHubEndAttempt> m_Attempt;
    QString m_InputError;
};
