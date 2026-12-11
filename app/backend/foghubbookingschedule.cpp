#include "foghubbookingschedule.h"

#include <QTimeZone>
#include <limits>

namespace {
const QString timestampFormat = QStringLiteral("dd.MM.yyyy HH:mm:ss");
const QString dateFormat = QStringLiteral("dd.MM.yyyy");
const QString hourFormat = QStringLiteral("HH:mm");
// QML sends these identifiers back to C++ as JavaScript numbers.
constexpr qint64 maxBookingId = 9007199254740991LL;

const QTimeZone& moscow()
{
    static const QTimeZone zone("Europe/Moscow");
    return zone;
}

qint64 integer(const QJsonValue& value, qint64 maximum = (std::numeric_limits<int>::max)())
{
    if (!value.isDouble()) return -1;
    bool ok;
    const auto number = value.toVariant().toLongLong(&ok);
    return ok && number >= 0 && number <= maximum && QJsonValue(number) == value ? number : -1;
}

QDate isoDay(const QString& text)
{
    const auto date = QDate::fromString(text, Qt::ISODate);
    return date.isValid() && date.toString(Qt::ISODate) == text ? date : QDate();
}

QDateTime timestamp(const QString& text)
{
    // Parse the civil fields directly. QDateTime::fromString without a zone would
    // first use the device timezone, including any gap in its local clock.
    const auto date = QDate::fromString(text.left(10), dateFormat);
    const auto time = QTime::fromString(text.mid(11), QStringLiteral("HH:mm:ss"));
    if (!date.isValid() || !time.isValid()) return {};
    const QDateTime stamp(date, time, moscow());
    return stamp.isValid() && stamp.toString(timestampFormat) == text ? stamp : QDateTime();
}

QDateTime slotStart(const QString& date, int hour)
{
    const auto day = isoDay(date);
    if (!day.isValid() || hour < 0 || hour > 23) return {};
    return QDateTime(day, QTime(hour, 0), moscow());
}

QDateTime nextWholeHour(const QDateTime& now)
{
    if (!now.isValid()) return {};
    const auto local = now.toTimeZone(moscow());
    return QDateTime(local.date(), QTime(local.time().hour(), 0), moscow()).addSecs(3600);
}
}

namespace FogHubBookingSchedule {

bool parseInfo(const QJsonObject& response, int pcId, Rules& rules)
{
    rules = {};
    const auto pc = response.value("pc").toObject();
    const auto booking = pc.value("booking").toObject();
    if (response.value("result").toString() != "success" || pcId <= 0 || integer(pc.value("id")) != pcId ||
            !response.value("can_book").isBool() || !booking.value("enabled").isBool()) return false;
    Rules parsed;
    parsed.pcName = pc.value("name").toString().trimmed();
    parsed.enabled = booking.value("enabled").toBool();
    if (parsed.enabled) {
        parsed.days = int(integer(booking.value("days")));
        parsed.maxLength = int(integer(booking.value("max_length")));
        parsed.delay = int(integer(booking.value("delay")));
        parsed.penalty = integer(booking.value("penalty"));
        if (parsed.days < 0 || parsed.maxLength < 0 || parsed.delay < 0 || parsed.penalty < 0 ||
                !booking.value("can_book").isBool()) return false;
        parsed.canCreate = response.value("can_book").toBool() && booking.value("can_book").toBool();
    }
    rules = parsed;
    return true;
}

QVariantMap parseRow(const QJsonObject& row, int pcId)
{
    const auto id = integer(row.value("id"), maxBookingId);
    const int length = int(integer(row.value("length")));
    const int status = int(integer(row.value("status")));
    if (id <= 0 || pcId <= 0 || integer(row.value("pc_id")) != pcId || length <= 0 ||
            status < 0 || !row.value("is_own").isBool()) return {};
    const auto start = timestamp(row.value("date_start").toString());
    if (!start.isValid()) return {};
    const auto rawEnd = row.value("date_end");
    const auto end = rawEnd.isUndefined() || rawEnd.isNull() ? start.addSecs(qint64(length) * 3600)
                                                              : timestamp(rawEnd.toString());
    if (!end.isValid() || end <= start || end.date().year() > 9999) return {};
    const bool own = row.value("is_own").toBool();
    return {{"id", id}, {"pcId", pcId}, {"own", own}, {"editable", own && status == 1},
            {"length", length}, {"status", status}, {"statusText", row.value("status_text").toString()},
            {"startDate", start.date().toString(Qt::ISODate)}, {"startTime", start.time().toString(hourFormat)},
            {"endDate", end.date().toString(Qt::ISODate)}, {"endTime", end.time().toString(hourFormat)},
            {"startStamp", start.toString(timestampFormat)}, {"endStamp", end.toString(timestampFormat)},
            {"startMs", start.toMSecsSinceEpoch()}, {"endMs", end.toMSecsSinceEpoch()}};
}

QString firstDate(const QDateTime& now)
{
    return nextWholeHour(now).date().toString(Qt::ISODate);
}

QString lastDate(int days, const QDateTime& now)
{
    if (days < 0 || !now.isValid()) return {};
    const auto today = now.toTimeZone(moscow()).date();
    return qMin(today.addDays(days), QDate(9999, 12, 31)).toString(Qt::ISODate);
}

int firstHour(const QString& isoDate, int days, const QDateTime& now)
{
    const auto day = isoDay(isoDate);
    const auto first = nextWholeHour(now);
    if (!day.isValid() || !first.isValid() || days < 0 || day < first.date() ||
            day > now.toTimeZone(moscow()).date().addDays(days)) return -1;
    return day == first.date() ? first.time().hour() : 0;
}

bool validateSlot(const QString& isoDate, int hour, int duration, int days, int maxLength, const QDateTime& now)
{
    const int earliest = firstHour(isoDate, days, now);
    return earliest >= 0 && hour >= earliest && hour <= 23 && duration >= 1 && duration <= maxLength;
}

bool isFree(const QVariantList& allRows, qint64 excludeBookingId, const QString& isoDate, int hour, int duration)
{
    const auto start = slotStart(isoDate, hour);
    if (!start.isValid() || duration < 1 || excludeBookingId < 0) return false;
    const auto from = start.toMSecsSinceEpoch();
    const auto until = from + qint64(duration) * 3600000;
    bool canExclude = excludeBookingId == 0;
    for (const auto& item : allRows) {
        const auto row = item.toMap();
        bool validStart, validEnd;
        const auto rowStart = row.value("startMs").toLongLong(&validStart);
        const auto rowEnd = row.value("endMs").toLongLong(&validEnd);
        if (!validStart || !validEnd || rowStart >= rowEnd) return false;
        if (excludeBookingId > 0 && row.value("id").toLongLong() == excludeBookingId) {
            if (canExclude || !row.value("editable").toBool()) return false;
            canExclude = true;
        } else if (from < rowEnd && rowStart < until) {
            return false;
        }
    }
    return canExclude;
}

bool matchesPlannedSlot(const QVariantMap& row, const QString& isoDate, int hour, int duration)
{
    const auto start = slotStart(isoDate, hour);
    return start.isValid() && duration > 0 && row.value("editable").toBool() &&
           row.value("startStamp").toString() == start.toString(timestampFormat) && row.value("length").toInt() == duration;
}

QJsonObject body(int pcId, qint64 bookingId, const QString& isoDate, int hour, int duration)
{
    const auto start = slotStart(isoDate, hour);
    if (pcId <= 0 || bookingId < 0 || bookingId > maxBookingId || !start.isValid() || duration < 1) return {};
    return {{bookingId ? QStringLiteral("id") : QStringLiteral("pc_id"), bookingId ? bookingId : qint64(pcId)},
            {"date", start.date().toString(dateFormat)}, {"time", start.time().toString(hourFormat)}, {"length", duration}};
}
}
