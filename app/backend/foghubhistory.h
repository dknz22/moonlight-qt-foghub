#pragma once

#include "foghubaccount.h"
#include <QMap>
#include <QNetworkReply>
#include <QPointer>
#include <QSet>
#include <QVariant>
#include <functional>

class FogHubHistory : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(QVariantList rows READ rows NOTIFY changed)
    Q_PROPERTY(int currentPage READ currentPage NOTIFY changed)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY changed)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY changed)
    Q_PROPERTY(bool listBusy READ listBusy NOTIFY changed)
    Q_PROPERTY(bool choicesBusy READ choicesBusy NOTIFY changed)
    Q_PROPERTY(bool detailBusy READ detailBusy NOTIFY changed)
    Q_PROPERTY(QString listError READ listError NOTIFY changed)
    Q_PROPERTY(QString choicesError READ choicesError NOTIFY changed)
    Q_PROPERTY(QString detailError READ detailError NOTIFY changed)
    Q_PROPERTY(QVariantList computers READ computers NOTIFY changed)
    Q_PROPERTY(QVariantList games READ games NOTIFY changed)
    Q_PROPERTY(QVariantMap detail READ detail NOTIFY changed)

public:
    explicit FogHubHistory(QObject* parent = nullptr) : QObject(parent) {}
    ~FogHubHistory() override;

    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    QVariantList rows() const { return m_Rows; }
    int currentPage() const { return m_Page; }
    int pageCount() const { return m_Pages; }
    int totalCount() const { return m_Total; }
    bool listBusy() const { return m_List.reply; }
    bool choicesBusy() const { return m_Choices.reply; }
    bool detailBusy() const { return m_DetailRequest.reply; }
    QString listError() const { return m_List.error; }
    QString choicesError() const { return m_Choices.error; }
    QString detailError() const { return m_DetailRequest.error; }
    QVariantList computers() const;
    QVariantList games() const;
    QVariantMap detail() const { return m_Detail; }

    Q_INVOKABLE void loadPage(int page, const QVariantMap& filters);
    Q_INVOKABLE void loadChoices();
    Q_INVOKABLE void loadDetail(qint64 id, qint64 pcId);

signals:
    void accountChanged();
    void changed();

private:
    struct Request {
        QPointer<QNetworkReply> reply;
        QString error;
    };
    struct Names {
        QMap<qint64, QString> computers, games;
        void remember(const QVariantMap& row);
    };
    struct ChoiceScan {
        Names names;
        QSet<qint64> sessions;
        int pages = 0, total = -1;
    };
    void cancel(Request& request);
    void clear();
    void clearList();
    void fetch(Request& request, const QUrlQuery& query,
               const std::function<bool(const QJsonObject&)>& accept);
    void fetchChoices(int page, bool canRestart);

    QPointer<FogHubAccount> m_Account;
    Request m_List, m_Choices, m_DetailRequest;
    QVariantMap m_Filters, m_Detail;
    QVariantList m_Rows;
    Names m_KnownNames;
    int m_Page = 0, m_Pages = 0, m_Total = -1;
    ChoiceScan m_Scan;
};
