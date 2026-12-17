#include "foghubbalancealert.h"

#include <QCoreApplication>
#include <QPainter>

namespace FogHub {
qint64 RentalClock::seconds(qint64 funds) const
{
    // Cap malformed values before converting to integral seconds.
    return hourly > 0 ? qint64(qBound(0., double(funds) * 3600. / hourly, 315360000.)) : 0;
}

void RentalClock::start(qint64 rate, qint64 balance, int bonusMinutes)
{
    hourly = rate;
    lastBalance = qMax<qint64>(0, balance);
    bonus = qMax(0, bonusMinutes) * 60LL;
    deadline = seconds(lastBalance) + bonus;
    warned = false;
    warningUntil = 0;
}

void RentalClock::update(qint64 elapsed, qint64 balance)
{
    balance = qMax<qint64>(0, balance);
    // A delayed debit must neither reset the local countdown nor be charged twice.
    // Only a positive delta extends it. A lower balance can shorten the estimate.
    if (balance > lastBalance)
        deadline = qMax(deadline, elapsed) + seconds(balance - lastBalance);
    deadline = qMin(deadline, qMax(bonus, elapsed) + seconds(balance));
    lastBalance = balance;
}

Alert RentalClock::tick(qint64 elapsed)
{
    if (hourly <= 0) return Alert::Hidden;
    const auto left = remaining(elapsed);
    if (left > 330) {
        warned = false;
        warningUntil = 0;
    } else if (left <= 60) {
        warned = true;
        return Alert::Critical;
    } else if (!warned) {
        warned = true;
        warningUntil = elapsed + 7;
    }
    return elapsed < warningUntil ? Alert::Warning : Alert::Hidden;
}

QRect balanceRect(int width, int height)
{
    const int w = qMin(width * 2 / 3, qMin(height * 4, qBound(320, height * 406 / 1080, 812)));
    const int margin = w / 20;
    return QRect(width - w - margin, margin, w, w * 82 / 406);
}

QImage balanceCard(Alert alert)
{
    const bool urgent = alert == Alert::Critical;
    const QColor accent(urgent ? "#FF958D" : "#F8BF55");
    QImage image(812, 164, QImage::Format_ARGB32);
    image.fill(Qt::transparent);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setBrush(QColor(27, 29, 34, 246));
    painter.setPen(QPen(QColor("#50545C"), 2));
    painter.drawRoundedRect(QRectF(1, 1, 810, 162), 22, 22);
    QColor tint = accent;
    tint.setAlpha(30);
    painter.setPen(Qt::NoPen);
    painter.setBrush(tint);
    painter.drawEllipse(QPoint(82, 82), 48, 48);
    painter.setBrush(Qt::NoBrush);
    painter.setPen(QPen(accent, 4, Qt::SolidLine, Qt::RoundCap));
    painter.drawEllipse(QPoint(82, 82), 24, 24);
    painter.drawLine(82, 67, 82, 82);
    painter.drawLine(82, 82, 93, 89);

    auto label = [&](QRect area, QString text, QColor color, int size, int align) {
        QFont font(QStringLiteral("Segoe UI"), -1, QFont::DemiBold);
        do {
            font.setPixelSize(size--);
        } while (size > 16 && QFontMetrics(font).horizontalAdvance(text) > area.width());
        painter.setFont(font);
        painter.setPen(color);
        painter.drawText(area, align | Qt::AlignVCenter, text);
    };
    label({158, 30, 400, 40}, QStringLiteral("FogHub"), QColor("#83EACE"), 25, Qt::AlignLeft);
    label({156, 68, 420, 58}, QCoreApplication::translate("FogHubBalanceAlert", "Low balance"),
          Qt::white, 37, Qt::AlignLeft);
    label({582, 40, 190, 84}, QCoreApplication::translate("FogHubBalanceAlert", "≈ %1 min").arg(urgent ? 1 : 5),
          accent, 43, Qt::AlignRight);
    painter.end();
    return image;
}
}
