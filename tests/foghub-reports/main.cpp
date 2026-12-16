#include "foghubreport.h"
#include "foghubrentalterms.h"
#include "foghubtokenstore.h"
#include "fakenetwork.h"
#include <QSettings>
#include <QTemporaryDir>
#include <cstdio>
#include <Limelight.h>
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTimer>
#include <QElapsedTimer>

#ifndef FOGHUB_REPORT_TEST
#error Test must only use the loopback transport
#endif

using namespace FogReport;
#define CHECK(test) do { if (!(test)) qFatal("Failed at line %d: %s", __LINE__, #test); } while (false)

QByteArray FogHubTokenStore::load() { return {}; }
void FogHubTokenStore::save(const QByteArray&) {}
void FogHubTokenStore::clear() {}

static void checkRecovery()
{
    QTemporaryDir settings;
    CHECK(settings.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, settings.path());
    FogHubTest::Network network;
    FogHubAccount account(nullptr, &network);
    FogHubRentalTerms terms;
    terms.setAccount(&account);
    account.login("sample", "test");
    QJsonObject user{{"id", 1}, {"login", "sample"}, {"balance", 1777}};
    network.latest->finish(200, {{"result", "success"}, {"token", "SECRET"}, {"user", user}});
    QJsonObject session{{"id", 42}, {"status", 1}, {"pc_id", 8}, {"game_id", 3}};
    QJsonObject live{{"result", "success"}, {"session", session}, {"pc", QJsonObject{{"id", 8}}}};
    terms.loadSession(8, 42);
    network.latest->finish(200, live);
    network.latest->finish(200, live);
    network.latest->finish(409);
    network.latest->finish(200, live);
    for (int status : {200, 504}) {
        terms.requestActiveAccess();
        network.latest->finish(200, live);
        network.latest->finish(503);
        CHECK(network.latest->url().path() == "/gamer/session/view");
        network.latest->finish(status, live);
        CHECK(terms.activeAccessVerified() == (status == 200));
    }
}

static void logDetail(Startup& attempt, const char* format, ...)
{
    va_list args;
    va_start(args, format);
    attempt.log(format, args);
    va_end(args);
}

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    app.setApplicationVersion("1.2.3");
    QTcpServer server;
    CHECK(server.listen(QHostAddress::LocalHost));
    qputenv("FOGHUB_TEST_PORT", QByteArray::number(server.serverPort()));
    qputenv("SENTRY_RELEASE", "SECRET");
    qputenv("SENTRY_ENVIRONMENT", "SECRET");
    const auto text = QStringLiteral("Connection reset https://10.2.3.4/?token=SECRET "
        "user@example.com +79991234567 Cookie: session=SECRET PIN=9876 C:\\Users\\SECRET\\game");
    QElapsedTimer elapsed;
    elapsed.start();
    const bool expiry = app.arguments().contains("--expiry");
    int received = 0;
    QObject::connect(&server, &QTcpServer::newConnection, [&] {
        auto socket = server.nextPendingConnection();
        QObject::connect(socket, &QTcpSocket::readyRead, socket, [&, socket, buffer = QByteArray()]() mutable {
            buffer += socket->readAll();
            int pos = buffer.indexOf("\r\n\r\n");
            if (pos < 0) return;
            auto headers = buffer.left(pos);
            auto body = buffer.mid(pos + 4);
            int length = -1;
            for (auto line : headers.toLower().split('\n'))
                if (line.startsWith("content-length:")) length = line.mid(15).trimmed().toInt();
            CHECK(length > 0);
            if (body.size() < length) return;
            CHECK(headers.startsWith("POST /api/1/envelope/ "));
            CHECK(headers.contains("sentry_key=local"));
            CHECK(!headers.toLower().contains("cookie:"));
            for (auto value : {"SECRET", "PIN=", "10.2.3.4", "@", "79991234567", "://", "Users", "cookie", "token"})
                CHECK(!body.contains(value));
            const auto lines = body.split('\n');
            CHECK(lines.size() == 4 && lines.last().isEmpty());
            const auto meta = QJsonDocument::fromJson(lines[0]).object();
            const auto item = QJsonDocument::fromJson(lines[1]).object();
            CHECK(item["type"] == "event" && item["length"].toInt() == lines[2].size());
            const auto event = QJsonDocument::fromJson(lines[2]).object();
            CHECK(meta.size() == 1 && meta["event_id"] == event["event_id"]);
            CHECK(event["level"] == "error" && event["environment"] == "prod" && event["release"] == "1.2.3");
            CHECK(!event.contains("contexts") && !event.contains("user") && !event.contains("debug_meta"));
            auto tags = event["tags"].toObject();
            CHECK(tags["app"] == "qt" && !tags["os_version"].toString().isEmpty());
            const auto frames = event["exception"].toObject()["values"].toArray().at(0).toObject()
                    ["stacktrace"].toObject()["frames"].toArray();
            CHECK(!frames.isEmpty());
            for (const auto& frame : frames) {
                CHECK(frame.toObject().size() == 2);
                CHECK(frame.toObject()["function"].toString().startsWith("Moonlight+0x"));
            }
            ++received;
            if (received == 1 || (expiry && received == 4)) {
                CHECK(tags["stage"] == "application launch" && tags["reason"] == "connection reset");
                CHECK(tags["code"] == "2" && tags["trace_source"] == "exception");
                if (received == 4) {
                    CHECK(elapsed.elapsed() >= 60000);
                    QTimer::singleShot(500, &app, &QCoreApplication::quit);
                }
            } else if (received == 2) {
                CHECK(tags["stage"] == "RTSP handshake" && tags["reason"] == "connection refused");
                CHECK(tags["code"] == "10061" && tags["trace_source"] == "callback");
            } else {
                CHECK(received == 3 && tags["stage"] == "access restoration");
                CHECK(tags["code"] == "504" && tags["reason"] == "timeout");
                if (!expiry) QTimer::singleShot(500, &app, &QCoreApplication::quit);
            }
            socket->write("HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            socket->disconnectFromHost();
        });
    });
    CHECK(Failure::network(1, {}).reason == Reason::Refused);
    CHECK(Failure::network(4, {}).reason == Reason::Timeout);
    CHECK(Failure::network(99, "ENETUNREACH").reason == Reason::Network);
    CHECK(Failure::host(401, "Server certificate mismatch").reason == Reason::Certificate);
    CHECK(Failure::access(503, QNetworkReply::ServiceUnavailableError, {}).reason == Reason::Api);
    for (int status : {400, 401, 402, 403, 404, 409, 422})
        Failure::access(status, QNetworkReply::ContentAccessDenied, text).send(Stage::Access);
    Failure::access(0, QNetworkReply::OperationCanceledError, text).send(Stage::Access);
    const auto failure = Failure::network(QNetworkReply::RemoteHostClosedError, text, Failure::Exception);
    Startup local, cancelled, recovered;
    local.launchFailed(failure);
    cancelled.active = true;
    cancelled.stop();
    cancelled.finish(-1);
    recovered.active = true;
    recovered.starting(STAGE_RTSP_HANDSHAKE);
    logDetail(recovered, "connect() failed: %d\n", 10060);
    recovered.finish(0);
    recovered.finish(10054);
    for (int i = 0; i < 2; ++i) {
        Startup launch;
        launch.active = true;
        launch.launchFailed(failure);
    }
    Startup rtsp;
    rtsp.active = true;
    rtsp.starting(STAGE_RTSP_HANDSHAKE);
    logDetail(rtsp, "connect() failed: %d\n", 10061);
    rtsp.failed(STAGE_RTSP_HANDSHAKE, 0, 0);
    rtsp.finish(-1);
    checkRecovery();
    if (expiry) {
        QTimer::singleShot(59000, Qt::PreciseTimer, &app, [failure] { failure.send(Stage::Launch); });
        QTimer::singleShot(61000, Qt::PreciseTimer, &app, [failure] { failure.send(Stage::Launch); });
    }
    QTimer::singleShot(expiry ? 70000 : 10000, &app, [] { qFatal("No loopback delivery"); });
    app.exec();
    CHECK(received == (expiry ? 4 : 3));
    printf("OK: %d clean envelopes, recovery/cancel/local/business/duplicates suppressed\n", received);
}
