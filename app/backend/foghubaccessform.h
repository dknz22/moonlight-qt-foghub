#pragma once

#include "foghubaccount.h"
#include <QPointer>

class FogHubAccessForm : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString errorField READ errorField NOTIFY changed)
public:
    using QObject::QObject;
    ~FogHubAccessForm() override;
    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    QString state() const { return m_State; }
    QString error() const { return m_Error; }
    QString errorField() const { return m_Field; }
    Q_INVOKABLE void registerUser(const QString& login, const QString& password, bool agree,
                                  const QString& referral, const QString& region, bool onlyFh);
    Q_INVOKABLE void requestLink(const QString& login);
    Q_INVOKABLE void changePassword(const QString& tokenOrLink, const QString& password);
    Q_INVOKABLE void reset();
signals:
    void accountChanged();
    void changed();
private:
    enum Operation { Register, Restore, ChangePassword };
    bool canSubmit() const;
    void abort();
    void setState(const QString& state, const QString& error = {}, const QString& field = {});
    void send(Operation operation, const QJsonObject& body);
    void finish(Operation operation, QNetworkReply* reply);
    QPointer<FogHubAccount> m_Account;
    QPointer<QNetworkReply> m_Reply;
    QString m_State = QStringLiteral("idle");
    QString m_Error, m_Field;
};
