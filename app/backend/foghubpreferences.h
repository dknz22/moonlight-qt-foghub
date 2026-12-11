#pragma once

#include "foghubaccount.h"
#include <QPointer>
#include <QVariantMap>

class FogHubPreferences : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QVariantMap values READ values NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString errorField READ errorField NOTIFY changed)

public:
    using QObject::QObject;
    ~FogHubPreferences() override;
    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    QString state() const { return m_State; }
    QVariantMap values() const { return m_Values; }
    QString error() const { return m_Error; }
    QString errorField() const { return m_ErrorField; }
    Q_INVOKABLE void load(const QString& mode);
    Q_INVOKABLE void save(const QVariantMap& draft);

signals:
    void accountChanged();
    void changed();
    void saved();

private:
    void forget();
    void cancelReply();
    void setResult(const QString& state, const QString& error = {}, const QString& field = {});
    void request(bool writing, const QJsonObject& body = {});
    void complete(QNetworkReply* reply, bool writing, const QJsonObject& expected);
    void finishSave();
    bool sameOwner() const;

    QPointer<FogHubAccount> m_Account;
    QPointer<QNetworkReply> m_Reply;
    qint64 m_Owner = 0;
    quint64 m_Generation = 0;
    QVariantMap m_Values;
    QString m_Mode, m_Error, m_ErrorField;
    QString m_State = QStringLiteral("idle");
};
