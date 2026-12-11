#pragma once

#include "foghubaccount.h"
#include <QPointer>
#include <QVariantList>

class FogHubBookingRequest;

class FogHubBookings : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(int pcId READ pcId NOTIFY changed)
    Q_PROPERTY(QString pcName READ pcName NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString errorField READ errorField NOTIFY changed)
    Q_PROPERTY(bool loaded READ loaded NOTIFY changed)
    Q_PROPERTY(bool canCreate READ canCreate NOTIFY changed)
    Q_PROPERTY(int days READ days NOTIFY changed)
    Q_PROPERTY(int maxLength READ maxLength NOTIFY changed)
    Q_PROPERTY(qint64 penalty READ penalty NOTIFY changed)
    Q_PROPERTY(int delay READ delay NOTIFY changed)
    Q_PROPERTY(QString firstDate READ firstDate NOTIFY changed)
    Q_PROPERTY(QString lastDate READ lastDate NOTIFY changed)
    Q_PROPERTY(QVariantList allRows READ allRows NOTIFY changed)
    Q_PROPERTY(QVariantList rows READ rows NOTIFY changed)
    Q_PROPERTY(int currentPage READ currentPage NOTIFY changed)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY changed)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY changed)

public:
    using QObject::QObject;
    ~FogHubBookings() override;
    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    int pcId() const;
    QString pcName() const;
    QString state() const;
    QString error() const;
    QString errorField() const;
    bool loaded() const;
    bool canCreate() const;
    int days() const;
    int maxLength() const;
    qint64 penalty() const;
    int delay() const;
    QString firstDate() const;
    QString lastDate() const;
    QVariantList allRows() const;
    QVariantList rows() const;
    int currentPage() const;
    int pageCount() const;
    int totalCount() const;
    Q_INVOKABLE bool validSlot(const QString& date, int hour, int length) const;
    Q_INVOKABLE bool slotAvailable(qint64 bookingId, const QString& date, int hour, int length) const;
    Q_INVOKABLE void load(int pcId);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void loadPage(int page);
    Q_INVOKABLE bool beginEdit(qint64 bookingId);
    Q_INVOKABLE void save(qint64 bookingId, const QString& date, int hour, int length);
    Q_INVOKABLE void remove(qint64 bookingId);
    Q_INVOKABLE void cancel();

signals:
    void accountChanged();
    void changed();
    void saved(const QString& action);

private:
    void detach();
    void submit(qint64 bookingId, const QString& date, int hour, int length, bool remove);
    QPointer<FogHubAccount> m_Account;
    QPointer<FogHubBookingRequest> m_Request;
    QString m_InputError;
    int m_Page = 1;
    qint64 m_Editing = -1;
    QVariantMap m_Original, m_Approval;
};
