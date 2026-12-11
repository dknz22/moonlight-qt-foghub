#pragma once

#include <QDateTime>
#include <QJsonObject>
#include <QVariantMap>

namespace FogHubBookingSchedule {

struct Rules {
    QString pcName;
    bool enabled = false;
    bool canCreate = false;
    int days = 0;
    int maxLength = 0;
    int delay = 0;
    qint64 penalty = 0; // Rubles
};

bool parseInfo(const QJsonObject& response, int pcId, Rules& rules);
QVariantMap parseRow(const QJsonObject& row, int pcId);
QString firstDate(const QDateTime& now = QDateTime::currentDateTimeUtc());
QString lastDate(int days, const QDateTime& now = QDateTime::currentDateTimeUtc());
int firstHour(const QString& isoDate, int days, const QDateTime& now = QDateTime::currentDateTimeUtc());
bool validateSlot(const QString& isoDate, int hour, int duration, int days, int maxLength,
                  const QDateTime& now = QDateTime::currentDateTimeUtc());
// allRows must contain the complete, validated schedule for one PC.
bool isFree(const QVariantList& allRows, qint64 excludeBookingId, const QString& isoDate, int hour, int duration);
bool matchesPlannedSlot(const QVariantMap& row, const QString& isoDate, int hour, int duration);
QJsonObject body(int pcId, qint64 bookingId, const QString& isoDate, int hour, int duration);

}
