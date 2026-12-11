#include "foghubbookingschedule.h"

#include <QtTest>

namespace Schedule = FogHubBookingSchedule;

namespace {
QJsonObject rules()
{
    return {{"enabled", true}, {"can_book", true}, {"days", 2}, {"max_length", 4}, {"penalty", 20}, {"delay", 5}};
}

QJsonObject info(const QJsonObject& booking, bool canBook = true)
{
    return {{"result", "success"}, {"pc", QJsonObject{{"id", 42}, {"name", "Sample"}, {"booking", booking}}},
            {"can_book", canBook}};
}

QJsonObject booking(int id, bool own, int status, const QString& start, int length)
{
    return {{"id", id}, {"pc_id", 42}, {"is_own", own}, {"status", status}, {"length", length}, {"date_start", start}};
}

const QDateTime beforeMidnight = QDateTime::fromString(QStringLiteral("2026-12-03T20:45:00Z"), Qt::ISODate);
const QString thursday = QStringLiteral("2026-12-03");
const QString friday = QStringLiteral("2026-12-04");
}

class BookingScheduleTest : public QObject
{
    Q_OBJECT
private slots:
    void rulesAndPermissions()
    {
        Schedule::Rules value;
        QVERIFY(Schedule::parseInfo(info(rules()), 42, value));
        QVERIFY(value.enabled && value.canCreate);
        QCOMPARE(value.days, 2);
        QCOMPARE(value.maxLength, 4);
        QCOMPARE(value.delay, 5);
        QCOMPARE(value.penalty, qint64(20));
        QCOMPARE(value.pcName, QString("Sample"));
        QVERIFY(Schedule::parseInfo(info(rules(), false), 42, value));
        QVERIFY(value.enabled && !value.canCreate);
        auto denied = rules();
        denied["can_book"] = false;
        QVERIFY(Schedule::parseInfo(info(denied), 42, value));
        QVERIFY(!value.canCreate);
        QVERIFY(Schedule::parseInfo(info({{"enabled",false}}, false), 42, value));
        QVERIFY(!value.enabled && !value.canCreate);
        QVERIFY(!Schedule::parseInfo(info(rules()), 7, value));
        auto malformed = info(rules());
        malformed.remove("can_book");
        QVERIFY(!Schedule::parseInfo(malformed, 42, value));
        malformed = info(rules());
        malformed["result"] = "error";
        QVERIFY(!Schedule::parseInfo(malformed, 42, value));
    }

    void invalidRules_data()
    {
        QTest::addColumn<QString>("field");
        QTest::addColumn<QJsonValue>("invalid");
        QTest::newRow("missing flag") << QString("enabled") << QJsonValue(QJsonValue::Undefined);
        QTest::newRow("missing permission") << QString("can_book") << QJsonValue(QJsonValue::Undefined);
        QTest::newRow("negative penalty") << QString("penalty") << QJsonValue(-1);
        QTest::newRow("text penalty") << QString("penalty") << QJsonValue("20");
        QTest::newRow("fractional days") << QString("days") << QJsonValue(2.5);
        QTest::newRow("missing duration") << QString("max_length") << QJsonValue(QJsonValue::Undefined);
        QTest::newRow("overflow delay") << QString("delay") << QJsonValue(2147483648.);
    }
    void invalidRules()
    {
        QFETCH(QString, field);
        QFETCH(QJsonValue, invalid);
        auto malformed = rules();
        malformed[field] = invalid;
        Schedule::Rules value;
        QVERIFY(!Schedule::parseInfo(info(malformed), 42, value));
        QVERIFY(!value.enabled && !value.canCreate);
    }

    void moscowClockAndInclusiveDays()
    {
        // The same instant is December 3 UTC and 23:45 in Moscow.
        QCOMPARE(Schedule::firstDate(beforeMidnight), friday);
        QCOMPARE(Schedule::lastDate(0, beforeMidnight), thursday);
        QCOMPARE(Schedule::firstHour(friday, 0, beforeMidnight), -1);
        QCOMPARE(Schedule::firstHour(friday, 1, beforeMidnight), 0);
        QVERIFY(Schedule::validateSlot(friday, 0, 4, 1, 4, beforeMidnight));
        QVERIFY(Schedule::validateSlot(friday, 23, 2, 1, 4, beforeMidnight));
        QVERIFY(!Schedule::validateSlot(friday, 0, 5, 1, 4, beforeMidnight));
        QVERIFY(!Schedule::validateSlot(friday, 0, 0, 1, 4, beforeMidnight));
        QVERIFY(!Schedule::validateSlot(thursday, 23, 1, 1, 4, beforeMidnight));
        QVERIFY(!Schedule::validateSlot(friday, 24, 1, 1, 4, beforeMidnight));
        QVERIFY(!Schedule::validateSlot("2026-12-05", 0, 1, 1, 4, beforeMidnight));

        const auto midnight = QDateTime::fromString("2026-12-03T21:00:00Z", Qt::ISODate);
        QCOMPARE(Schedule::firstDate(midnight), friday);
        QCOMPARE(Schedule::firstHour(friday, 0, midnight), 1);
        QVERIFY(!Schedule::validateSlot(friday, 0, 1, 0, 4, midnight));
        const auto sameInstant = QDateTime::fromString("2026-12-03T13:00:00-08:00", Qt::ISODate);
        QCOMPARE(Schedule::firstHour(friday, 0, sameInstant), 1);
        QVERIFY(!Schedule::validateSlot("2026-2-3", 1, 1, 9, 4, beforeMidnight));
        QVERIFY(!Schedule::validateSlot(friday, 1, 1, 3, 4, {}));
    }

    void datesAndOriginalValues()
    {
        auto raw = booking(7, true, 1, "29.02.2028 23:30:48", 2);
        raw["date_end"] = QJsonValue::Null;
        auto row = Schedule::parseRow(raw, 42);
        QCOMPARE(row.value("startDate").toString(), QString("2028-02-29"));
        QCOMPARE(row.value("startTime").toString(), QString("23:30"));
        QCOMPARE(row.value("endDate").toString(), QString("2028-03-01"));
        QCOMPARE(row.value("endTime").toString(), QString("01:30"));
        QCOMPARE(row.value("endStamp").toString(), QString("01.03.2028 01:30:48"));
        QVERIFY(row.value("editable").toBool());
        QVERIFY(!Schedule::matchesPlannedSlot(row, "2028-02-29", 23, 2));
        raw["date_end"] = "01.03.2028 00:01:59";
        row = Schedule::parseRow(raw, 42);
        QCOMPARE(row.value("endStamp").toString(), QString("01.03.2028 00:01:59"));
        QVERIFY(Schedule::parseRow(raw, 99).isEmpty());
        raw["date_end"] = "29.02.2028 23:30:48";
        QVERIFY(Schedule::parseRow(raw, 42).isEmpty());
        raw.remove("date_end");
        raw["date_start"] = "29.02.2027 23:30:48";
        QVERIFY(Schedule::parseRow(raw, 42).isEmpty());
        raw["date_start"] = "03.12.2026 23:00:00";
        raw["is_own"] = "false";
        QVERIFY(Schedule::parseRow(raw, 42).isEmpty());
    }

    void overlapsUseAllRowsAndActualEnds()
    {
        auto raw = booking(7, false, 1, "03.12.2026 23:00:00", 3);
        raw["date_end"] = "04.12.2026 01:00:01";
        const auto first = Schedule::parseRow(raw, 42);
        const auto second = Schedule::parseRow(booking(9, true, 2, "04.12.2026 04:00:00", 1), 42);
        const QVariantList rows{first, second};
        QVERIFY(Schedule::isFree(rows, 0, thursday, 21, 2));
        QVERIFY(!Schedule::isFree(rows, 0, thursday, 22, 2));
        QVERIFY(!Schedule::isFree(rows, 0, friday, 1, 1));
        QVERIFY(Schedule::isFree(rows, 0, friday, 2, 2));
        QVERIFY(!Schedule::isFree(rows, 0, friday, 2, 3));
        QVERIFY(Schedule::isFree(rows, 0, friday, 5, 1));
        QVERIFY(!Schedule::isFree({QVariantMap{}}, 0, friday, 2, 1));
        QVERIFY(!Schedule::isFree(rows, 7, friday, 2, 1)); // another player's booking cannot be edited
        QVERIFY(!Schedule::isFree(rows, 9, friday, 4, 1)); // own, no longer planned
    }

    void excludeOnlyTheOwnedPlannedBooking()
    {
        const auto mine = Schedule::parseRow(booking(17, true, 1, "03.12.2026 23:00:00", 2), 42);
        const auto other = Schedule::parseRow(booking(19, false, 1, "04.12.2026 02:00:00", 1), 42);
        const QVariantList rows{mine, other};
        QVERIFY(Schedule::matchesPlannedSlot(mine, thursday, 23, 2));
        QVERIFY(!Schedule::matchesPlannedSlot(mine, thursday, 23, 1));
        QVERIFY(!Schedule::matchesPlannedSlot(other, friday, 2, 1));
        QVERIFY(!Schedule::isFree(rows, 0, thursday, 23, 2));
        QVERIFY(Schedule::isFree(rows, 17, thursday, 23, 2));
        QVERIFY(Schedule::isFree(rows, 17, friday, 0, 2));
        QVERIFY(!Schedule::isFree(rows, 17, friday, 0, 3));
        QVERIFY(!Schedule::isFree(rows, 199, friday, 10, 1));
        QVERIFY(!Schedule::isFree({mine, mine}, 17, friday, 10, 1));
    }

    void payload()
    {
        const QJsonObject create{{"pc_id", 42}, {"date", "04.12.2026"}, {"time", "00:00"}, {"length", 2}};
        const QJsonObject edit{{"id", 75}, {"date", "04.12.2026"}, {"time", "23:00"}, {"length", 4}};
        QCOMPARE(Schedule::body(42, 0, friday, 0, 2), create);
        QCOMPARE(Schedule::body(42, 75, friday, 23, 4), edit);
        QVERIFY(Schedule::body(42, -1, friday, 0, 2).isEmpty());
        QVERIFY(Schedule::body(42, 0, "2026-02-30", 0, 2).isEmpty());
    }
};

QTEST_GUILESS_MAIN(BookingScheduleTest)
#include "tst_foghubbookingschedule.moc"
