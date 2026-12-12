#pragma once

#include "foghubaccount.h"
#include <QNetworkReply>
#include <QPointer>
#include <QVariantMap>
#include <functional>

class FogHubRentalTerms : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString pcName READ pcName NOTIFY changed)
    Q_PROPERTY(QVariantMap pcInfo READ pcInfo NOTIFY changed)
    Q_PROPERTY(QVariantMap gameInfo READ gameInfo NOTIFY changed)
    Q_PROPERTY(qint64 priceKopecks READ priceKopecks NOTIFY changed)
    Q_PROPERTY(qint64 balanceKopecks READ balanceKopecks NOTIFY changed)
    Q_PROPERTY(qint64 availableMinutes READ availableMinutes NOTIFY changed)
    Q_PROPERTY(int bonusMinutes READ bonusMinutes NOTIFY changed)
    Q_PROPERTY(bool requiresPin READ requiresPin NOTIFY changed)
    Q_PROPERTY(bool useBonus READ useBonus WRITE setUseBonus NOTIFY changed)
    Q_PROPERTY(bool resume READ resume NOTIFY changed)
    Q_PROPERTY(bool insecure READ insecure NOTIFY changed)
    Q_PROPERTY(bool canStart READ canStart NOTIFY changed)
    Q_PROPERTY(QString startState READ startState NOTIFY changed)
    Q_PROPERTY(bool startedHere READ startedHere NOTIFY changed)
    Q_PROPERTY(bool waitingForRestore READ waitingForRestore NOTIFY changed)
    Q_PROPERTY(QString startError READ startError NOTIFY changed)
    Q_PROPERTY(qint64 sessionId READ sessionId NOTIFY changed)
    Q_PROPERTY(QString activeAccessState READ activeAccessState NOTIFY changed)
    Q_PROPERTY(QString activeAccessError READ activeAccessError NOTIFY changed)

public:
    explicit FogHubRentalTerms(QObject* parent = nullptr) : QObject(parent) {}
    ~FogHubRentalTerms() override;

    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    QString state() const { return m_State; }
    QString pcName() const { return m_PcName; }
    QVariantMap pcInfo() const { return m_PcInfo; }
    QVariantMap gameInfo() const { return m_GameInfo; }
    qint64 priceKopecks() const { return m_Price; }
    qint64 balanceKopecks() const { return m_Balance; }
    qint64 availableMinutes() const { return m_Minutes; }
    int bonusMinutes() const { return m_Bonus; }
    bool requiresPin() const { return m_Quote.value("requires_pin").toBool(); }
    bool useBonus() const { return m_Quote.value("use_bonus").toBool(); }
    void setUseBonus(bool spend);
    bool resume() const { return m_Quote.value("resume").toBool(); }
    bool insecure() const { return m_Quote.value("insecure").toBool(); }
    bool canStart() const;
    QString startState() const { return m_StartState; }
    QString startError() const { return m_StartError; }
    qint64 sessionId() const { return m_SessionId; }
    QString activeAccessState() const { return m_AccessState; }
    QString activeAccessError() const { return m_AccessError; }

    // Available to Moonlight's pairing adapter only.
    QString pairingAddress() const;
    qint64 pairingOwnerId() const;
    int pairingPcId() const;
    qint64 signedInOwnerId() const;
    QJsonObject approvalQuote() const { return m_Quote; }
    void confirmStart(const QString& pin);
    void confirmResume(std::function<bool()> stillBound);
    bool startedHere() const { return m_StartedHere; }
    bool waitingForRestore() const;
    QString activeAddress() const;
    int activePcId() const;
    qint64 activeOwnerId() const;
    bool activeAccessVerified() const;
    bool activeBindingOnly() const;
    // Kept out of Q_PROPERTY, QML, the quote and the persistent rental guard.
    static QJsonObject parseVoiceLink(QString value);
    QJsonObject takeVoiceEndpoint();
    void refreshVoiceEndpoint();

    Q_INVOKABLE void load(int pcId, int gameId, bool preferResume = false);
    Q_INVOKABLE void loadSession(int pcId, qint64 sessionId);
    Q_INVOKABLE void requestActiveAccess();
    Q_INVOKABLE void checkStartStatus();
    Q_INVOKABLE void cancelStartCheck();

signals:
    void accountChanged();
    void changed();
    void activeAccessReady();

private:
    enum class Step { Discover, Quote, Active, ClosedCount, VerifyQuote, Submit, KnownSession,
                      AccessReport, AccessAddress, VerifyAccess, VoiceReport };
    void select(int pcId, int gameId, qint64 expectedSession, bool preferResume);
    void checkNewRental();
    void beginAccess(bool userRequested);
    void receiveAccess(Step step, const QJsonObject& body);
    void clearAccess();
    void denyAccess(const QString& reason);
    void reset();
    void abortReply();
    void clearQuote();
    void read(Step step);
    void watch(QNetworkReply* reply, Step step);
    void complete(QNetworkReply* reply, Step step);
    void receive(Step step, const QJsonObject& body);
    void fail(Step step, const QString& error);
    void submitted(int status, bool validTransport, const QJsonObject& body);
    void accept(const QJsonObject& body, int pcId, int gameId);
    void activate(qint64 id);
    QString guardKey() const;
    void restoreGuard(const QVariantMap& record);
    void beginCheck(bool userRequested);

    QPointer<FogHubAccount> m_Account;
    QPointer<QNetworkReply> m_Reply;
    QString m_State = QStringLiteral("idle");
    QString m_PcName;
    QVariantMap m_PcInfo, m_GameInfo;
    qint64 m_Price = -1;
    qint64 m_Balance = 0;
    qint64 m_Minutes = -1;
    int m_Bonus = -1;
    int m_BonusChoice = -1;
    bool m_PreferResume = false;
    bool m_ResumedSession = false;
    std::function<bool()> m_StillBound;
    QString m_StartState = QStringLiteral("idle");
    QString m_StartError;
    QJsonObject m_Quote;
    QJsonObject m_VoiceEndpoint;
    QString m_Pin;
    QString m_Attempt;
    int m_Pc = 0, m_RequestedGame = 0, m_Game = 0;
    qint64 m_ClosedBefore = -1, m_SessionId = 0;
    qint64 m_CreatedAt = 0;
    qint64 m_ResumeAfter = 0;
    quint64 m_AccessGeneration = 0;
    bool m_Recovering = false;
    bool m_UserCheck = false;
    qint64 m_ExpectedSession = 0;
    bool m_StartedHere = false;
    QString m_AccessState = QStringLiteral("idle");
    QString m_AccessError, m_ActiveAddress;
    bool m_OpenRequested = false;
    bool m_BindingOnly = false;
    QDeadlineTimer m_GrantExpiry;
};
