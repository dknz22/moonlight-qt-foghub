#pragma once

#include "foghubaccount.h"
#include <QPointer>

class FogHubReviewEditor;

class FogHubReview : public QObject
{
    Q_OBJECT
    Q_PROPERTY(FogHubAccount* account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(qint64 sessionId READ sessionId NOTIFY changed)
    Q_PROPERTY(int pcId READ pcId NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(bool loaded READ loaded NOTIFY changed)
    Q_PROPERTY(bool hasReview READ hasReview NOTIFY changed)
    Q_PROPERTY(int rating READ rating WRITE setRating NOTIFY changed)
    Q_PROPERTY(QString comment READ comment WRITE setComment NOTIFY changed)
    Q_PROPERTY(int savedRating READ savedRating NOTIFY changed)
    Q_PROPERTY(QString savedComment READ savedComment NOTIFY changed)
    Q_PROPERTY(QString answer READ answer NOTIFY changed)
    Q_PROPERTY(int commentLength READ commentLength NOTIFY changed)
    Q_PROPERTY(bool ratingConflict READ ratingConflict NOTIFY changed)
    Q_PROPERTY(bool commentConflict READ commentConflict NOTIFY changed)
    Q_PROPERTY(bool ratingError READ ratingError NOTIFY changed)
    Q_PROPERTY(bool commentError READ commentError NOTIFY changed)

public:
    explicit FogHubReview(QObject* parent = nullptr) : QObject(parent) {}
    ~FogHubReview() override;
    FogHubAccount* account() const { return m_Account; }
    void setAccount(FogHubAccount* account);
    qint64 sessionId() const;
    int pcId() const;
    QString state() const;
    QString error() const;
    bool loaded() const;
    bool hasReview() const;
    int rating() const;
    QString comment() const;
    int savedRating() const;
    QString savedComment() const;
    QString answer() const;
    int commentLength() const;
    bool ratingConflict() const;
    bool commentConflict() const;
    bool ratingError() const;
    bool commentError() const;
    void setRating(int value);
    void setComment(const QString& value);

    Q_INVOKABLE void load(qint64 sessionId, int pcId);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void save();
    Q_INVOKABLE void useSaved();
    Q_INVOKABLE void cancel();

signals:
    void accountChanged();
    void changed();
    void saved();

private:
    void detach();
    QPointer<FogHubAccount> m_Account;
    QPointer<FogHubReviewEditor> m_Editor;
    bool m_Saved = false;
    QString m_InputError;
};
