#pragma once

#include <QHash>
#include <QJsonObject>
#include <QPointer>
#include <QSet>
#include <QSharedPointer>
#include <QVariantList>
#include <optional>

class FogHubAccount;
class QNetworkReply;

class FogHubFavorites : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList items READ items NOTIFY listChanged)
    Q_PROPERTY(QVariantList regions READ regions NOTIFY listChanged)
    Q_PROPERTY(QString listState READ listState NOTIFY listChanged)
    Q_PROPERTY(QString listError READ listError NOTIFY listChanged)
    Q_PROPERTY(int listGameId READ listGameId NOTIFY listChanged)
    Q_PROPERTY(QString listQuery READ listQuery NOTIFY listChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(int pcId READ pcId NOTIFY editorChanged)
    Q_PROPERTY(QString pcName READ pcName NOTIFY editorChanged)
    Q_PROPERTY(bool isFavorite READ isFavorite NOTIFY editorChanged)
    Q_PROPERTY(QString savedNote READ savedNote NOTIFY editorChanged)
    Q_PROPERTY(QString note READ note NOTIFY editorChanged)
    Q_PROPERTY(bool editorLoaded READ editorLoaded NOTIFY editorChanged)
    Q_PROPERTY(QString editorState READ editorState NOTIFY editorChanged)
    Q_PROPERTY(QString editorError READ editorError NOTIFY editorChanged)
    Q_PROPERTY(bool dirty READ dirty NOTIFY editorChanged)
    Q_PROPERTY(bool conflict READ conflict NOTIFY editorChanged)
public:
    static FogHubFavorites* attach(FogHubAccount* account);
    ~FogHubFavorites() override;

    QVariantList items() const { return m_Items; }
    QVariantList regions() const { return m_Regions; }
    QString listState() const { return m_ListState; }
    QString listError() const { return m_ListError; }
    int listGameId() const { return m_Game; }
    QString listQuery() const { return m_Query; }
    int revision() const { return m_Revision; }
    Q_INVOKABLE QString membership(int pcId) const;
    Q_INVOKABLE void loadList(int gameId = 0, const QString& query = {});

    int pcId() const;
    QString pcName() const;
    bool isFavorite() const;
    QString savedNote() const;
    QString note() const;
    bool editorLoaded() const;
    QString editorState() const;
    QString editorError() const;
    bool dirty() const;
    bool conflict() const;
    Q_INVOKABLE void openEditor(int pcId);
    Q_INVOKABLE void closeEditor();
    Q_INVOKABLE void refreshEditor();
    Q_INVOKABLE void setNote(const QString& note);
    Q_INVOKABLE void save();
    Q_INVOKABLE void remove();
    Q_INVOKABLE void acceptServerNote();

signals:
    void listChanged();
    void revisionChanged();
    void favoriteChanged(int pcId);
    void editorChanged();
    void saved(int pcId);

private:
    explicit FogHubFavorites(FogHubAccount* account);
    void reset();
    void scanPage();
    void readPage(QNetworkReply* reply);
    void verifyScan();
    void finishList(const QString& error);
    void publishList();
    void observe(int pcId, bool member);
    void cancel(QPointer<QNetworkReply>& reply);

    using Note = std::optional<QString>; // Absent means outside the collection. Empty is a valid saved note.
    struct Editor {
        int id = 0;
        QString name, error, writeError;
        QString state = QStringLiteral("loading");
        Note baseline, draft, desired;
        bool loaded = false, conflict = false, dispatched = false;
        QPointer<QNetworkReply> reply;
    };
    using Entry = QSharedPointer<Editor>;
    void checkWrite(const Note& desired);
    void request(const Entry& entry, const QString& state);
    void receive(const Entry& entry, QNetworkReply* reply);
    void readDetail(const Entry& entry, const QJsonObject& body);
    void confirmed(const Entry& entry);
    void notifyEditor(const Entry& entry);
    void cleanup(const Entry& entry);

    FogHubAccount* m_Account;
    int m_Game = 0, m_Revision = 0;
    QString m_Query, m_ListError;
    QString m_ListState = QStringLiteral("idle");
    QVariantList m_Items, m_Regions;
    QHash<int, bool> m_Known;
    bool m_Complete = false;
    struct Scan {
        int page = 1, pages = -1, total = -1;
        bool stableOrder = false;
        QList<int> order;
        QHash<int, QVariantMap> rows;
        QSet<int> seen;
        QPointer<QNetworkReply> reply;
    } m_Scan;
    QHash<int, Entry> m_Editors;
    Entry m_Current;
};
