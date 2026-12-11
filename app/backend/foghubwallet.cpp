#include "foghubwallet.h"
#include "qrcodegen/qrcodegen.h"

#include <QBuffer>
#include <QClipboard>
#include <QDate>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSet>
#include <QUrlQuery>
#include <algorithm>
#include <array>
#include <limits>

namespace {
QVariant integer(const QJsonValue& value)
{
    if (!value.isDouble()) return {};
    bool ok;
    const qint64 number = value.toVariant().toLongLong(&ok);
    return ok && QJsonValue(number) == value ? QVariant(number) : QVariant();
}

int nonnegativeInt(const QJsonValue& value)
{
    const auto parsed = integer(value);
    const qint64 number = parsed.toLongLong();
    return parsed.isValid() && number >= 0 && number <= (std::numeric_limits<int>::max)() ? int(number) : -1;
}

QVariantMap operation(const QJsonObject& item)
{
    const auto id = integer(item.value("id"));
    const auto amount = integer(item.value("value"));
    const int type = nonnegativeInt(item.value("type"));
    const QString date = item.value("date_in").toString();
    if (id.toLongLong() < 1 || !amount.isValid() || (type != 1 && type != 2) || date.trimmed().isEmpty()) return {};
    return {{"id", id}, {"value", amount}, {"type", type}, {"date_in", date},
            {"type_text", item.value("type_text").toString()}, {"description", item.value("description").toString()}};
}

QVariantMap plan(const QJsonObject& item)
{
    const auto id = integer(item.value("id"));
    const int price = nonnegativeInt(item.value("price"));
    const int bonus = nonnegativeInt(item.value("bonus"));
    if (id.toLongLong() < 1 || price < 0 || bonus < 0) return {};
    return {{"id", id}, {"price", price}, {"bonus", bonus}, {"title", item.value("title").toString()},
            {"name", item.value("name").toString()}, {"description", item.value("description").toString()}};
}

QString checkoutLink(const QJsonObject& payment, const QString& provider)
{
    QString field;
    if (provider == "yookassa") field = QStringLiteral("confirmation_url");
    else if (provider == "robokassa") field = QStringLiteral("payment_url");
    else return {};
    const QString link = payment.value(field).toString();
    const QUrl url(link, QUrl::StrictMode);
    if (!url.isValid() || url.scheme() != "https" || url.host().isEmpty() ||
            url.authority(QUrl::FullyEncoded).contains('@') || link.contains('\\')) return {};
    // Keep the original spelling, including signed query values and percent escapes.
    return link;
}

QString paymentQr(const QString& link)
{
    if (link.size() > 2953) return {};
    const QByteArray bytes = link.toUtf8();
    // Version 40-L has room for at most 2953 bytes in a byte segment.
    if (bytes.size() > 2953) return {};
    std::array<uint8_t, qrcodegen_BUFFER_LEN_MAX> data, scratch, matrix;
    uint8_t eci[3];
    qrcodegen_Segment segments[2];
    int count = 0;
    if (bytes.size() != link.size()) segments[count++] = qrcodegen_makeEci(26, eci); // UTF-8
    segments[count++] = qrcodegen_makeBytes(reinterpret_cast<const uint8_t*>(bytes.constData()),
                                             size_t(bytes.size()), data.data());
    if (!qrcodegen_encodeSegments(segments, count, qrcodegen_Ecc_LOW, scratch.data(), matrix.data())) return {};

    const int size = qrcodegen_getSize(matrix.data());
    const int margin = 4;
    QImage qr(size + 2 * margin, size + 2 * margin, QImage::Format_Grayscale8);
    qr.fill(Qt::white);
    for (int y = 0; y < size; ++y) {
        auto* line = qr.scanLine(margin + y) + margin;
        for (int x = 0; x < size; ++x) line[x] = qrcodegen_getModule(matrix.data(), x, y) ? 0 : 255;
    }
    QByteArray png;
    QBuffer buffer(&png);
    if (!buffer.open(QIODevice::WriteOnly) || !qr.save(&buffer, "PNG")) return {};
    return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.toBase64());
}

bool hasEmailError(const QJsonDocument& document)
{
    for (const auto& entry : document.array()) {
        if (entry.toObject().value("field").toString() == "email") return true;
    }
    return document.object().value("field").toString() == "email";
}
}

FogHubWallet::~FogHubWallet()
{
    cancel(m_Plans);
    cancel(m_Operations);
    resetCheckout();
}

void FogHubWallet::cancel(List& list)
{
    if (auto* reply = list.reply.data()) {
        list.reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
    list.error.clear();
}

void FogHubWallet::clearOperations()
{
    m_Operations.items.clear();
    m_Page = m_Pages = 0;
    m_Total = -1;
}

void FogHubWallet::clear()
{
    cancel(m_Plans);
    cancel(m_Operations);
    m_Plans.items.clear();
    clearOperations();
    resetCheckout();
    m_Type = 0;
    m_Date.clear();
}

void FogHubWallet::setAccount(FogHubAccount* account)
{
    if (m_Account == account) return;
    if (m_Account) disconnect(m_Account, nullptr, this, nullptr);
    clear();
    m_Account = account;
    if (account) {
        connect(account, &FogHubAccount::stateChanged, this, [this]() {
            if (m_Account && m_Account->state() == "signedIn") {
                if (m_Plans.error == "session") m_Plans.error.clear();
                if (m_Operations.error == "session") m_Operations.error.clear();
                if (m_CheckoutState == "session") m_CheckoutState = QStringLiteral("idle");
            } else {
                clear();
                if (m_Account && m_Account->error() == "session") {
                    m_Plans.error = m_Operations.error = QStringLiteral("session");
                    m_CheckoutState = QStringLiteral("session");
                }
            }
            emit changed();
        });
        connect(account, &QObject::destroyed, this, [this]() {
            m_Account.clear();
            clear();
            emit accountChanged();
            emit changed();
        });
    }
    emit accountChanged();
    emit changed();
}

void FogHubWallet::loadOperations(int page, int type, const QString& date)
{
    if (m_Type != type || m_Date != date) {
        clearOperations();
        m_Type = type;
        m_Date = date;
    }
    if (page < 1 || type < 0 || type > 2 || (!date.isEmpty() && QDate::fromString(date, Qt::ISODate).toString(Qt::ISODate) != date)) {
        cancel(m_Operations);
        m_Operations.error = QStringLiteral("invalid");
        emit changed();
        return;
    }
    QUrlQuery query;
    query.addQueryItem("fields", "id,date_in,type,type_text,value,description");
    query.addQueryItem("page", QString::number(page));
    query.addQueryItem("per-page", "24");
    if (type) query.addQueryItem("type", QString::number(type));
    if (!date.isEmpty()) query.addQueryItem("date_in", date);
    fetch(m_Operations, query, page);
}

void FogHubWallet::loadPlans()
{
    fetch(m_Plans, QUrlQuery(), 0);
}

void FogHubWallet::resetCheckout()
{
    if (auto* reply = m_CheckoutReply.data()) {
        m_CheckoutReply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
    m_CheckoutLink.clear();
    m_CheckoutQr.clear();
    m_OpenAttempted = m_FallbackRevealed = false;
    m_CheckoutProvider.clear();
    m_CheckoutAmount = 0;
    m_CheckoutState = QStringLiteral("idle");
}

void FogHubWallet::clearCheckout()
{
    resetCheckout();
    emit changed();
}

void FogHubWallet::createCheckout(int planId, const QString& email)
{
    if (m_CheckoutState == "creating" || m_CheckoutState == "ready" || m_CheckoutState == "uncertain") return;
    if (!m_Account || m_Account->state() != "signedIn") {
        m_CheckoutState = QStringLiteral("session");
    } else if (std::none_of(m_Plans.items.cbegin(), m_Plans.items.cend(), [planId](const QVariant& plan) {
        return plan.toMap().value("id").toLongLong() == planId;
    })) {
        m_CheckoutState = QStringLiteral("planGone");
    } else {
        auto* reply = m_Account->postCheckout(planId, email);
        m_CheckoutState = QStringLiteral("creating");
        m_CheckoutReply = reply;
        connect(reply, &QNetworkReply::finished, this, [this, reply]() { finishCheckout(reply); });
    }
    emit changed();
}

void FogHubWallet::finishCheckout(QNetworkReply* reply)
{
    if (reply != m_CheckoutReply) return;
    m_CheckoutReply.clear();
    reply->deleteLater();
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status == 401) {
        m_Account->expireSession();
        return;
    }
    m_CheckoutState = QStringLiteral("uncertain");
    if (status == 404) {
        m_CheckoutState = QStringLiteral("planGone");
    } else if (status == 400 || status == 422) {
        const auto errors = QJsonDocument::fromJson(reply->readAll());
        m_CheckoutState = hasEmailError(errors) ? QStringLiteral("invalidEmail") : QStringLiteral("rejected");
    } else if (status >= 200 && status < 300 && reply->error() == QNetworkReply::NoError) {
        const auto payment = QJsonDocument::fromJson(reply->readAll()).object();
        const QString provider = payment.value("provider").toString();
        const int amount = nonnegativeInt(payment.value("amount"));
        const auto url = checkoutLink(payment, provider);
        if (payment.value("result").toString() == "success" && integer(payment.value("payment_id")).toLongLong() > 0 &&
                amount >= 0 && !url.isEmpty()) {
            m_CheckoutLink = url;
            m_CheckoutAmount = amount;
            m_CheckoutProvider = provider;
            m_CheckoutState = QStringLiteral("ready");
        }
    }
    emit changed();
}

bool FogHubWallet::launchPaymentUrl(const QUrl& url) const
{
    return QDesktopServices::openUrl(url);
}

bool FogHubWallet::openCheckout()
{
    if (m_CheckoutState != "ready" || !m_Account || m_Account->state() != "signedIn" || m_CheckoutLink.isEmpty()) return false;
    const QString link = m_CheckoutLink;
    m_OpenAttempted = true;
    const bool opened = launchPaymentUrl(QUrl(link, QUrl::StrictMode));
    if (!opened && m_CheckoutLink == link) revealCheckoutFallback();
    return opened;
}

QString FogHubWallet::checkoutFallbackLink() const
{
    return m_FallbackRevealed && m_CheckoutState == "ready" && m_Account && m_Account->state() == "signedIn" ?
           m_CheckoutLink : QString();
}

bool FogHubWallet::revealCheckoutFallback()
{
    // A changed invoice amount must be approved on the payment screen before the
    // same link can be opened, copied or handed off to a phone.
    if (!m_OpenAttempted || m_CheckoutState != "ready" || !m_Account ||
            m_Account->state() != "signedIn" || m_CheckoutLink.isEmpty()) return false;
    if (!m_FallbackRevealed) {
        m_CheckoutQr = paymentQr(m_CheckoutLink);
        m_FallbackRevealed = true;
        emit changed();
    }
    return true;
}

bool FogHubWallet::writePaymentClipboard(const QString& text) const
{
    auto* clipboard = QGuiApplication::clipboard();
    if (!clipboard) return false;
    clipboard->setText(text);
    return clipboard->text() == text;
}

bool FogHubWallet::copyCheckoutLink() const
{
    const auto link = checkoutFallbackLink();
    return !link.isEmpty() && writePaymentClipboard(link);
}

void FogHubWallet::fetch(List& list, const QUrlQuery& query, int requestedPage)
{
    cancel(list);
    const auto endpoint = &list == &m_Plans ? FogHubAccount::ReadEndpoint::Plans : FogHubAccount::ReadEndpoint::Operations;
    auto* reply = m_Account ? m_Account->getAuthenticated(endpoint, query) : nullptr;
    if (!reply) {
        list.error = QStringLiteral("session");
        emit changed();
        return;
    }
    list.reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, &list, reply, requestedPage]() {
        if (list.reply != reply) return;
        list.reply.clear();
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 401) {
            m_Account->expireSession();
            return;
        }
        if (!status || (status >= 200 && status < 300 && reply->error() != QNetworkReply::NoError))
            list.error = QStringLiteral("network");
        else if (status == 403)
            list.error = QStringLiteral("forbidden");
        else if (status < 200 || status >= 300)
            list.error = QStringLiteral("service");
        else if (!accept(list, QJsonDocument::fromJson(reply->readAll()).object(), requestedPage))
            list.error = QStringLiteral("invalid");
        emit changed();
    });
    emit changed();
}

bool FogHubWallet::accept(List& list, const QJsonObject& body, int requestedPage)
{
    if ((body.contains("result") && body.value("result").toString() != "success") || !body.value("items").isArray()) return false;
    QVariantList items;
    QSet<qint64> ids;
    for (const auto& value : body.value("items").toArray()) {
        const auto item = &list == &m_Plans ? plan(value.toObject()) : operation(value.toObject());
        const qint64 id = item.value("id").toLongLong();
        if (item.isEmpty() || ids.contains(id)) return false;
        ids.insert(id);
        items.append(item);
    }
    if (&list == &m_Operations) {
        const auto meta = body.value("_meta").toObject();
        const int current = nonnegativeInt(meta.value("currentPage"));
        const int pages = nonnegativeInt(meta.value("pageCount"));
        const int total = nonnegativeInt(meta.value("totalCount"));
        if (current < 1 || pages < 0 || current != qMin(requestedPage, qMax(1, pages)) ||
                (meta.contains("totalCount") && total < 0) || (current < pages && items.isEmpty())) return false;
        m_Page = current;
        m_Pages = pages;
        m_Total = total;
    }
    list.items = items;
    return true;
}
