#include "foghubbookings.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QJsonArray>
#include <QNetworkProxy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QUrlQuery>
#include <QtTest>

QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

namespace {
const int pc = 8;
QDate day() { return QDateTime::currentDateTimeUtc().addDays(2).date(); }
QString iso() { return day().toString(Qt::ISODate); }
QJsonObject row(int id = 100, int hour = 12, int length = 2, bool own = true, int status = 1) {
    return {{"id", id}, {"pc_id", pc}, {"status", status}, {"is_own", own}, {"length", length},
            {"date_start", day().toString("dd.MM.yyyy") + " " + QTime(hour, 0).toString("HH:mm:ss")}};
}
QJsonObject info(bool can = true, bool enabled = true, int fee = 20) {
    const QJsonObject rules{{"enabled", enabled}, {"can_book", can}, {"days", 6}, {"max_length", 4}, {"penalty", fee}, {"delay", 10}};
    return {{"result", "success"}, {"can_book", true}, {"pc", QJsonObject{{"id", pc}, {"name", "fixture"}, {"booking", rules}}}};
}
QJsonObject page(const QJsonArray& rows, int page = 1, int pages = 1, int total = -1) {
    return {{"items", rows}, {"_meta", QJsonObject{{"currentPage", page}, {"pageCount", pages},
            {"totalCount", total < 0 ? int(rows.size()) : total}}}};
}
struct Fixture {
    FogHubTest::Network net;
    FogHubAccount account{nullptr, &net};
    FogHubBookings schedule;
    Fixture() { schedule.setAccount(&account); login(); }
    void login() {
        account.login("sample", "test");
        net.latest->finish(200, {{"result", "success"}, {"token", "test-token"},
            {"user", QJsonObject{{"id", 1}, {"login", "sample"}, {"balance", 0}}}});
    }
    void rules(QJsonObject body = info()) {
        QCOMPARE(net.latest->url().path(), "/gamer/pc/view");
        QCOMPARE(QUrlQuery(net.latest->url()).queryItemValue("id"), QString::number(pc));
        QCOMPARE(net.method, QNetworkAccessManager::GetOperation);
        net.latest->finish(200, body);
    }
    void rows(QJsonArray list = {}) {
        QCOMPARE(net.latest->url().path(), "/gamer/pc/bookings");
        QCOMPARE(net.method, QNetworkAccessManager::GetOperation);
        net.latest->finish(200, page(list));
    }
    void open(QJsonArray list = {}, bool can = true) {
        schedule.load(pc);
        rules(info(can));
        rows(list);
        QCOMPARE(schedule.state(), "ready");
    }
};
class LoopbackNetwork : public QNetworkAccessManager {
public:
    quint16 port = 0;
protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& request, QIODevice* body) override {
        QNetworkRequest local(request);
        auto url = request.url();
        url.setScheme("http");
        url.setHost("127.0.0.1");
        url.setPort(port);
        local.setUrl(url);
        return QNetworkAccessManager::createRequest(op, local, body);
    }
};
}

class BookingsTest : public QObject {
    Q_OBJECT
private slots:
    void allPagesRequiredAndReadOnlyStillShowsAvailableHours() {
        Fixture f;
        f.schedule.load(pc);
        f.rules(info(false));
        auto* list = f.net.latest;
        QCOMPARE(list->request().rawHeader("Authorization"), "Bearer test-token");
        list->finish(200, page({row(4, 8, 1, false)}, 1, 2, 2));
        QVERIFY(!f.schedule.loaded());
        QCOMPARE(QUrlQuery(f.net.latest->url()).queryItemValue("page"), "2");
        f.net.latest->finish(200, page({row(5, 15, 2)}, 2, 2, 2));
        QCOMPARE(f.schedule.allRows().size(), 2);
        QCOMPARE(f.schedule.pageCount(), 2);
        f.schedule.loadPage(2);
        QCOMPARE(f.schedule.rows().first().toMap().value("id").toInt(), 5);
        QVERIFY(!f.schedule.slotAvailable(0, iso(), 15, 1));
        QVERIFY(f.schedule.slotAvailable(0, iso(), 17, 1));
        QVERIFY(!f.schedule.canCreate());
        f.schedule.save(0, iso(), 17, 1);
        QCOMPARE(f.schedule.error(), "forbidden");
        QVERIFY(!f.schedule.beginEdit(4));
        QVERIFY(f.schedule.beginEdit(5));
    }
    void createChecksOtherPagesAndRulesBeforeSinglePostThenReadsBack() {
        Fixture f;
        QSignalSpy saved(&f.schedule, &FogHubBookings::saved);
        f.open();
        f.schedule.save(0, iso(), 12, 1);
        f.rules();
        f.net.latest->finish(200, page({row(1, 8, 1, false)}, 1, 2, 2));
        f.net.latest->finish(200, page({row(2, 12, 1, false)}, 2, 2, 2));
        QCOMPARE(f.schedule.error(), "slot");
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.schedule.save(0, iso(), 14, 1);
        f.rules();
        f.rows();
        QCOMPARE(f.net.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(f.net.latest->url().path(), "/gamer/pc/book");
        QCOMPARE(f.net.sent, QJsonObject({{"pc_id",pc},{"date",day().toString("dd.MM.yyyy")},{"time","14:00"},{"length",1}}));
        auto* post = f.net.latest;
        f.schedule.save(0, iso(), 14, 1);
        f.schedule.refresh();
        QCOMPARE(f.net.latest, post);
        post->finish(201, {{"result","success"},{"booking",row(7,14,1)}});
        f.rules();
        f.rows({row(7,14,1)});
        QCOMPARE(saved.count(), 1);
        QCOMPARE(saved.first().first().toString(), "created");
        QCOMPARE(f.schedule.allRows().size(), 1);
    }
    void editAndRemoveRequireSameOwnedPlannedOriginal() {
        Fixture f;
        f.open({row()});
        QVERIFY(f.schedule.beginEdit(100));
        f.schedule.remove(100);
        f.rules();
        f.rows({row(100, 13)});
        QCOMPARE(f.schedule.error(), "changed");
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        QVERIFY(f.schedule.beginEdit(100));
        f.schedule.save(100, iso(), 15, 2);
        f.rules();
        f.rows({row(100, 13)});
        QCOMPARE(f.net.latest->request().attribute(QNetworkRequest::CustomVerbAttribute).toByteArray(), "PATCH");
        QCOMPARE(f.net.sent, QJsonObject({{"id",100},{"date",day().toString("dd.MM.yyyy")},{"time","15:00"},{"length",2}}));
        f.net.latest->finishJson(422, QJsonDocument(QJsonArray{QJsonObject{{"field","length"},{"message","test"}}}));
        QCOMPARE(f.schedule.errorField(), "length");
        QCOMPARE(f.schedule.state(), "ready");
        f.schedule.remove(100);
        f.rules();
        f.rows({row(100, 13, 2, false)});
        QCOMPARE(f.schedule.error(), "changed");
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
    }
    void dispatchedDeleteSurvivesNavigationAndReconciliationNeverResends() {
        Fixture f;
        f.open({row()});
        f.schedule.remove(100);
        f.rules();
        f.rows({row()});
        auto* mutation = f.net.latest;
        QCOMPARE(mutation->url().path(), "/gamer/pc/book");
        QCOMPARE(QUrlQuery(mutation->url()).queryItemValue("id"), "100");
        QVERIFY(f.net.sent.isEmpty());
        QCOMPARE(f.net.method, QNetworkAccessManager::DeleteOperation);
        f.schedule.cancel();
        f.schedule.load(pc);
        QCOMPARE(f.net.latest, mutation);
        mutation->finish(503);
        f.rules();
        f.net.latest->finish(0);
        QCOMPARE(f.schedule.state(), "uncertain");
        auto* stopped = f.net.latest;
        f.schedule.remove(100);
        QCOMPARE(f.net.latest, stopped);
        f.schedule.refresh();
        f.rules();
        f.rows();
        QCOMPARE(f.schedule.state(), "ready");
        QVERIFY(f.schedule.allRows().isEmpty());
    }
    void logoutMismatchedPcAndLeavingPreflightNeverWrite() {
        Fixture f;
        f.open({row()});
        f.schedule.remove(100);
        auto* old = f.net.latest;
        f.schedule.cancel();
        old->finish(200, info());
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
        f.open({row()});
        f.schedule.remove(100);
        f.rules();
        auto bad = row();
        bad["pc_id"] = pc + 1;
        f.rows({bad});
        QCOMPARE(f.schedule.state(), "error");
        QCOMPARE(f.schedule.error(), "invalid");
        f.schedule.refresh();
        old = f.net.latest;
        f.account.logout();
        f.login();
        old->finish(200, info());
        QVERIFY(f.schedule.allRows().isEmpty());
        QCOMPARE(f.schedule.pcId(), 0);
    }
    void changedFinancialRulesAndDisabledAccessCannotWrite() {
        Fixture f;
        f.open();
        f.schedule.save(0, iso(), 16, 1);
        f.rules(info(true, true, 65));
        f.rows();
        QCOMPARE(f.schedule.error(), "changed");
        f.schedule.save(0, iso(), 16, 1);
        f.rules(info(true, false));
        QCOMPARE(f.schedule.state(), "disabled");
        QCOMPARE(f.net.method, QNetworkAccessManager::GetOperation);
    }
    void oneDeleteOnWire_data() {
        QTest::addColumn<QString>("mode");
        QTest::newRow("accepted") << QString("accepted");
        QTest::newRow("connection-lost-after-receipt") << QString("drop");
        QTest::newRow("503-retry-after-zero") << QString("503");
    }
    void oneDeleteOnWire() {
        QFETCH(QString, mode);
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        int deletes = 0, readsAfterDelete = 0;
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto* socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [&, socket, buffer = QByteArray()]() mutable {
                buffer += socket->readAll();
                const auto split = buffer.indexOf("\r\n\r\n");
                if (split < 0) return;
                const auto header = buffer.left(split).split('\n');
                int length = 0;
                for (const auto& line : header)
                    if (line.toLower().startsWith("content-length:")) length = line.mid(15).trimmed().toInt();
                if (buffer.size() < split + 4 + length) return;
                buffer.clear();
                QByteArray status = "200 OK", extra;
                QJsonObject response;
                if (header.first().startsWith("POST /gamer/user/login ")) {
                    response = {{"result","success"},{"token","test-token"},
                                {"user",QJsonObject{{"id",1},{"login","fixture"},{"balance",0}}}};
                } else if (header.first().startsWith("GET /gamer/pc/view?")) {
                    response = info();
                } else if (header.first().startsWith("GET /gamer/pc/bookings?")) {
                    response = page(deletes ? QJsonArray() : QJsonArray{row()});
                    if (deletes) ++readsAfterDelete;
                } else {
                    QVERIFY(header.first().startsWith("DELETE /gamer/pc/book?id=100 "));
                    QCOMPARE(length, 0);
                    ++deletes;
                    if (mode == "drop") { socket->abort(); return; }
                    if (mode == "503") {
                        status = "503 Service Unavailable";
                        extra = "Retry-After: 0\r\n";
                    }
                    response = {{"result","success"}};
                }
                const QByteArray body = QJsonDocument(response).toJson(QJsonDocument::Compact);
                socket->write("HTTP/1.1 " + status + "\r\n" + extra +
                    "Connection: keep-alive\r\nContent-Type: application/json\r\nContent-Length: " +
                    QByteArray::number(body.size()) + "\r\n\r\n" + body);
            });
        });
        LoopbackNetwork net;
        net.port = server.serverPort();
        net.setProxy(QNetworkProxy::NoProxy);
        FogHubAccount account(nullptr, &net);
        FogHubBookings booking;
        booking.setAccount(&account);
        account.login("fixture", "fixture");
        QTRY_COMPARE_WITH_TIMEOUT(account.state(), "signedIn", 5000);
        booking.load(pc);
        QTRY_COMPARE_WITH_TIMEOUT(booking.state(), "ready", 5000);
        QSignalSpy saved(&booking, &FogHubBookings::saved);
        booking.remove(100);
        booking.remove(100);
        QTRY_COMPARE_WITH_TIMEOUT(saved.count(), 1, 5000);
        QCOMPARE(deletes, 1);
        QCOMPARE(readsAfterDelete, 1);
        QVERIFY(booking.allRows().isEmpty());
    }
};
QTEST_GUILESS_MAIN(BookingsTest)
#include "tst_foghubbookings.moc"
