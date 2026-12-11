#pragma once

#include "foghubaccount.h"
#include <QNetworkReply>
#include <QPointer>
#include <QVariant>

class FogHubWallet : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(QVariantList operations READ operations NOTIFY changed)
    Q_PROPERTY(int currentPage READ currentPage NOTIFY changed)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY changed)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY changed)
    Q_PROPERTY(bool operationsBusy READ operationsBusy NOTIFY changed)
    Q_PROPERTY(QString operationsError READ operationsError NOTIFY changed)
    Q_PROPERTY(QVariantList plans READ plans NOTIFY changed)
    Q_PROPERTY(bool plansBusy READ plansBusy NOTIFY changed)
    Q_PROPERTY(QString plansError READ plansError NOTIFY changed)
    Q_PROPERTY(QString checkoutState READ checkoutState NOTIFY changed)
    Q_PROPERTY(int checkoutAmount READ checkoutAmount NOTIFY changed)
    Q_PROPERTY(QString checkoutProvider READ checkoutProvider NOTIFY changed)
    Q_PROPERTY(QString checkoutFallbackLink READ checkoutFallbackLink NOTIFY changed)
    Q_PROPERTY(QString checkoutQrImage READ checkoutQrImage NOTIFY changed)

public:
    explicit FogHubWallet(QObject* parent = nullptr) : QObject(parent) {}
    ~FogHubWallet() override;

    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    QVariantList operations() const { return m_Operations.items; }
    int currentPage() const { return m_Page; }
    int pageCount() const { return m_Pages; }
    int totalCount() const { return m_Total; }
    bool operationsBusy() const { return m_Operations.reply; }
    QString operationsError() const { return m_Operations.error; }
    QVariantList plans() const { return m_Plans.items; }
    bool plansBusy() const { return m_Plans.reply; }
    QString plansError() const { return m_Plans.error; }
    QString checkoutState() const { return m_CheckoutState; }
    int checkoutAmount() const { return m_CheckoutAmount; }
    QString checkoutProvider() const { return m_CheckoutProvider; }
    QString checkoutFallbackLink() const;
    QString checkoutQrImage() const { return checkoutFallbackLink().isEmpty() ? QString() : m_CheckoutQr; }

    Q_INVOKABLE void loadOperations(int page, int type, const QString& date);
    Q_INVOKABLE void loadPlans();
    Q_INVOKABLE void createCheckout(int planId, const QString& email);
    Q_INVOKABLE bool openCheckout();
    Q_INVOKABLE bool revealCheckoutFallback();
    Q_INVOKABLE bool copyCheckoutLink() const;
    Q_INVOKABLE void clearCheckout();

signals:
    void accountChanged();
    void changed();

protected:
    virtual bool launchPaymentUrl(const QUrl& url) const;
    virtual bool writePaymentClipboard(const QString& text) const;

private:
    struct List {
        QPointer<QNetworkReply> reply;
        QVariantList items;
        QString error;
    };
    void cancel(List& list);
    void clear();
    void clearOperations();
    void resetCheckout();
    void finishCheckout(QNetworkReply* reply);
    void fetch(List& list, const QUrlQuery& query, int requestedPage);
    bool accept(List& list, const QJsonObject& body, int requestedPage);

    QPointer<FogHubAccount> m_Account;
    List m_Operations, m_Plans;
    int m_Page = 0, m_Pages = 0, m_Total = -1;
    int m_Type = 0;
    QString m_Date;
    QPointer<QNetworkReply> m_CheckoutReply;
    QString m_CheckoutState = QStringLiteral("idle");
    int m_CheckoutAmount = 0;
    QString m_CheckoutProvider;
    QString m_CheckoutLink, m_CheckoutQr;
    bool m_OpenAttempted = false, m_FallbackRevealed = false;
};
