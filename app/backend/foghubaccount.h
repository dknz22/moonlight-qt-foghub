#pragma once

#include <QDeadlineTimer>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QTimer>

class QNetworkAccessManager;
class QNetworkReply;
class QUrlQuery;

class FogHubGameReply : public QObject
{
    Q_OBJECT
public:
    explicit FogHubGameReply(QNetworkReply* reply);
    Q_INVOKABLE void abort();

signals:
    void completed(int status, const QString& body);

private:
    QNetworkReply* m_Reply;
};

class FogHubAccount : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString userName READ userName NOTIFY changed)
    Q_PROPERTY(qint64 balanceKopecks READ balanceKopecks NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QList<int> pendingGameFavorites READ pendingGameFavorites NOTIFY pendingGameFavoritesChanged)
    Q_PROPERTY(QObject* favorites READ favorites CONSTANT)

public:
    explicit FogHubAccount(QObject* parent = nullptr, QNetworkAccessManager* network = nullptr);
    ~FogHubAccount() override;

    QString state() const { return m_State; }
    bool busy() const { return m_Reply != nullptr; }
    QString userName() const { return m_UserName; }
    qint64 balanceKopecks() const { return m_Balance; }
    QString error() const { return m_Error; }
    QObject* favorites() const { return m_Favorites; }

    Q_INVOKABLE void login(const QString& name, const QString& password);
    Q_INVOKABLE void confirmCode(const QString& code);
    Q_INVOKABLE void cancelCode();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void logout();
    QList<int> pendingGameFavorites() const { return m_GameWrites.keys(); }
    Q_INVOKABLE void setGameFavorite(int id, bool favorite);
    Q_INVOKABLE QObject* getGameCatalog(const QString& path);

signals:
    void stateChanged();
    void changed();
    void rentalEnded(qint64 sessionId, int pcId);
    void pendingGameFavoritesChanged();
    void gameFavoriteChanged(int id, bool favorite);
    void gameFavoriteFailed(int id);
    void reviewSaved(qint64 sessionId, int pcId);

private:
    friend class FogHubAccessForm;
    friend class FogHubPreferences;
    friend class FogHubHistory;
    friend class FogHubWallet;
    friend class FogHubRentalTerms;
    friend class FogHubBalanceMonitor;
    friend class FogHubEndAttempt;
    friend class FogHubReviewEditor;
    friend class FogHubFavorites;
    friend class FogHubBookingRequest;
    enum class ReadEndpoint { Sessions, Session, Operations, Plans, RentalTerms, RentalStatus, Review, FavoritePcs, FavoriteInfo, BookingInfo, Bookings };
    QNetworkReply* getAuthenticated(ReadEndpoint endpoint, const QUrlQuery& query);
    QNetworkReply* sendAccountForm(const QByteArray& method, const QString& path,
                                   const QJsonObject& body, bool authenticated);
    QNetworkReply* postCheckout(int planId, const QString& email);
    QNetworkReply* postRental(int pcId, const QJsonObject& quote, const QString& pin);
    enum class WriteEndpoint { Checkout, Rental, EndRental, Review, Favorite, GameFavorite, CreateBooking };
    QNetworkReply* postOnce(WriteEndpoint endpoint, const QJsonObject& body);
    QNetworkReply* patchBooking(const QJsonObject& body);
    QNetworkReply* deleteBooking(qint64 id);
    void reportRentalEnded(qint64 owner, qint64 sessionId, int pcId);
    void expireSession();
    enum Operation { Login, Confirm, Profile };
    void request(Operation operation, const QJsonObject& body = {});
    void complete(Operation operation, QNetworkReply* reply);
    void handleSuccess(Operation operation, const QJsonObject& body);
    void handleFailure(Operation operation, int status);
    void abortRequest();
    void cancelGameWrites();
    QHash<int, QNetworkReply*> m_GameWrites;
    void discardChallenge();
    void clearSession();
    void notify(const QString& previousState);

    QNetworkAccessManager* m_Network;
    QObject* m_Favorites = nullptr;
    QNetworkReply* m_Reply = nullptr;
    QTimer m_ChallengeTimer;
    QDeadlineTimer m_Deadline;
    QByteArray m_Token;
    QString m_Challenge;
    QString m_State = QStringLiteral("signedOut");
    QString m_Error;
    QString m_UserName;
    qint64 m_UserId = 0;
    qint64 m_Balance = 0;
};
