#pragma once

#include <QImage>
#include <QThread>
#include <atomic>

class FogHubAccount;
class QSslCertificate;

namespace FogHub {
enum class Alert { Hidden, Warning, Critical };

QImage balanceCard(Alert alert);
QRect balanceRect(int width, int height);

class RentalClock {
public:
    void start(qint64 rate, qint64 balance, int bonusMinutes);
    void update(qint64 elapsed, qint64 balance);
    qint64 remaining(qint64 elapsed) const { return deadline - elapsed; }
    Alert tick(qint64 elapsed);

private:
    qint64 seconds(qint64 funds) const;
    qint64 hourly = 0, lastBalance = 0, bonus = 0, deadline = 0, warningUntil = 0;
    bool warned = false;
};
}

class FogHubBalanceMonitor final : public QThread {
public:
    static void attach(FogHubAccount* account);
    void prepare(const QString& uuid, const QSslCertificate& cert);
    bool enabled() const { return session > 0; }
    void begin();
    void stop();
    std::atomic<FogHub::Alert> visible{FogHub::Alert::Hidden};

private:
    void run() override;
    FogHub::RentalClock clock;
    qint64 owner = 0, session = 0, created = 0;
    int pc = 0;
    QByteArray token;
};
