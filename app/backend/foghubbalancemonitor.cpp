#include "foghubbalancealert.h"
#include "foghubaccount.h"
#include "foghubrentalpairing.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QElapsedTimer>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QSettings>
#include <QSslCertificate>
#include <QTimer>
#include <qt_windows.h>

namespace {
// Accessed only on the GUI thread before entering the SDL loop.
QPointer<FogHubAccount> currentAccount;
}

void FogHubBalanceMonitor::attach(FogHubAccount* account)
{
    currentAccount = account;
}

void FogHubBalanceMonitor::prepare(const QString& uuid, const QSslCertificate& cert)
{
    if (!currentAccount || currentAccount->state() != "signedIn") return;
    owner = currentAccount->m_UserId;
    pc = FogHubRentalPairing::savedCloudPcId(uuid, cert);
    if (owner <= 0 || pc <= 0) return;

    QSettings settings;
    const auto binding = settings.value(QStringLiteral("foghub/pairedHosts/%1/%2").arg(owner).arg(pc)).toMap();
    const auto record = settings.value(QStringLiteral("foghub/rentalAttempts/%1/%2").arg(owner).arg(pc)).toMap();
    const auto id = record.value("session").toLongLong();
    const auto price = record.value("rate").toLongLong();
    created = record.value("created").toLongLong();
    if (id <= 0 || price <= 0 || created <= 0 || !record.contains("initialBalance") ||
        binding.value("session").toLongLong() != id || binding.value("uuid").toString() != uuid ||
        binding.value("sha256").toByteArray() != cert.digest(QCryptographicHash::Sha256)) return;

    clock.start(price, record.value("initialBalance").toLongLong(), record.value("bonusMinutes").toInt());
    token = currentAccount->m_Token;
    session = id;
}

void FogHubBalanceMonitor::begin()
{
    if (enabled()) start(QThread::LowPriority);
}

void FogHubBalanceMonitor::stop()
{
    if (!enabled()) return;
    requestInterruption();
    quit();
    wait();
    token.clear();
}

void FogHubBalanceMonitor::run()
{
    using FogHub::Alert;
    QNetworkAccessManager network;
    QElapsedTimer timer;
    timer.start();
    const auto offset = qMax<qint64>(0, QDateTime::currentMSecsSinceEpoch() - created);
    auto elapsed = [&]() { return (offset + timer.elapsed()) / 1000; };
    bool verified = false, pending = false;
    qint64 nextPoll = 0;
    QTimer tick;
    auto poll = [&]() {
        const bool profile = verified;
        const QString path = profile ? QStringLiteral("user/me") :
            QStringLiteral("session/view?id=%1&fields=id,pc_id,status").arg(session);
        QNetworkRequest req(QUrl(QStringLiteral("https://foghub.ru/gamer/") + path));
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
        req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
        req.setRawHeader("Authorization", "Bearer " + token);
        req.setRawHeader("Accept", "application/json");
        pending = true;
        auto* reply = network.get(req);
        QTimer::singleShot(10000, reply, &QNetworkReply::abort);
        connect(reply, &QNetworkReply::finished, &tick, [&, reply, profile]() {
            reply->deleteLater();
            pending = false;
            const auto code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (code == 401 || code == 403) { quit(); return; }
            if (code != 200 || reply->error() != QNetworkReply::NoError) return;
            const auto body = QJsonDocument::fromJson(reply->readAll()).object();
            if (body.value("result") != QStringLiteral("success")) return;
            if (!profile) {
                auto row = body.value("session").toObject();
                if (row.value("id").toDouble() != session || row.value("pc_id").toDouble() != pc ||
                    row.value("status").toInt() != 1) { quit(); return; }
                verified = true;
                nextPoll = 0;
            } else {
                const auto user = body.value("user").toObject();
                if (user.value("id").toDouble() != owner) { quit(); return; }
                const auto balance = user.value("balance");
                if (!balance.isDouble() || qAbs(balance.toDouble()) > 9007199254740991.) return;
                clock.update(elapsed(), qint64(balance.toDouble()));
            }
        });
    };
    bool firstProfile = true;
    Alert previous = Alert::Hidden;
    connect(&tick, &QTimer::timeout, &tick, [&]() {
        if (isInterruptionRequested()) { quit(); return; }
        const auto now = elapsed();
        if (verified && clock.remaining(now) <= 600) nextPoll = qMin(nextPoll, now + 15);
        if (!pending && now >= nextPoll) {
            nextPoll = now + (verified && clock.remaining(now) > 600 ? 60 : 15);
            poll();
        }
        if (!verified || (firstProfile && pending)) return;
        firstProfile = false;
        const auto alert = clock.tick(now);
        if (previous == alert) return;
        previous = alert;
        visible.store(alert, std::memory_order_relaxed);
        if (alert != Alert::Hidden) {
            MessageBeep(MB_ICONEXCLAMATION);
            if (alert == Alert::Critical)
                QTimer::singleShot(450, &tick, [] { MessageBeep(MB_ICONEXCLAMATION); });
        }
    });
    tick.start(1000);
    poll();
    nextPoll = elapsed() + 15;
    if (!isInterruptionRequested()) exec();
    visible.store(Alert::Hidden, std::memory_order_relaxed);
}
