#include "foghubupdater.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSettings>
#include <QVersionNumber>

#ifdef FOGHUB_UPDATER
#include <Velopack.hpp>
#include <windows.h>
#include <openssl/pem.h>
#include "streaming/session.h"
#endif

namespace {
QString packageId;
const QString channel = QStringLiteral("win-x64");
const int manifestLimit = 256 * 1024;
QString packagePath(const QString& name)
{
    // Velopack Windows installations keep packages next to the current directory.
    return QDir(QCoreApplication::applicationDirPath() + "/../packages").filePath(name);
}

QUrl releaseFile(const QString& name, const QString& version = {})
{
    if (packageId == "FoghubCloudPlayTest")
        return QUrl("http://127.0.0.1:18479/" + name);
    const QString releases = QStringLiteral("https://github.com/dknz22/moonlight-qt-foghub/releases/");
    const QUrl base(releases + (version.isEmpty() ? QStringLiteral("latest/download/") : "download/v" + version + "/"));
    return base.resolved(QUrl(name));
}

#ifdef FOGHUB_UPDATER
// All installed GUI and CLI processes hold shared access for their lifetime.
// Exclusive access lets the helper replace files without interrupting another game.
HANDLE instanceHandle = INVALID_HANDLE_VALUE;
HANDLE openInstanceFile(DWORD sharing)
{
    const auto path = QDir::toNativeSeparators(FogHubUpdater::profileRoot() + "/running.lock").toStdWString();
    return CreateFileW(path.c_str(), GENERIC_READ, sharing, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
}

void enterInstance()
{
    instanceHandle = openInstanceFile(FILE_SHARE_READ);
    if (instanceHandle == INVALID_HANDLE_VALUE && GetLastError() == ERROR_SHARING_VIOLATION)
        ExitProcess(0); // A verified update is already shutting down the client.
}

bool authentic(const QByteArray& payload, const QByteArray& signature)
{
    QFile file(QCoreApplication::applicationDirPath() + "/update-public.pem");
    if (!file.open(QIODevice::ReadOnly)) return false;
    const auto pem = file.readAll();
    BIO* bio = BIO_new_mem_buf(pem.constData(), pem.size());
    EVP_PKEY* key = bio ? PEM_read_bio_PUBKEY(bio, nullptr, nullptr, nullptr) : nullptr;
    EVP_MD_CTX* ctx = EVP_MD_CTX_new();
    const auto message = channel.toLatin1() + '\n' + payload;
    const bool valid = ctx && key && EVP_PKEY_base_id(key) == EVP_PKEY_ED25519 &&
        EVP_DigestVerifyInit(ctx, nullptr, nullptr, nullptr, key) == 1 &&
        EVP_DigestVerify(ctx, reinterpret_cast<const unsigned char*>(signature.constData()), signature.size(),
                         reinterpret_cast<const unsigned char*>(message.constData()), message.size()) == 1;
    EVP_MD_CTX_free(ctx);
    EVP_PKEY_free(key);
    BIO_free(bio);
    return valid;
}
#endif
}

void FogHubUpdater::initialize()
{
#ifdef FOGHUB_UPDATER
    Velopack::VelopackApp::Build().SetAutoApplyOnStartup(false).Run();
    try {
        Velopack::UpdateManager manager(".");
        const auto id = QString::fromUtf8(manager.GetAppId().c_str());
        if (id == "FoghubCloudPlay" || id == "FoghubCloudPlayTest") {
            packageId = id;
            QCoreApplication::setApplicationVersion(QString::fromUtf8(manager.GetCurrentVersion().c_str()));
            QDir().mkpath(profileRoot());
            enterInstance();
        }
    } catch (const std::exception& e) {
        qInfo() << "Velopack installation unavailable:" << e.what();
    }
#endif
}

bool FogHubUpdater::installed() { return !packageId.isEmpty(); }

QString FogHubUpdater::profileRoot()
{
    return QDir(qEnvironmentVariable("LOCALAPPDATA")).filePath("FogHub/Profiles/" + packageId);
}

FogHubUpdater::FogHubUpdater(QObject* parent) : QObject(parent)
{
    m_Network.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
#if QT_VERSION >= QT_VERSION_CHECK(5, 15, 0)
    m_Network.setTransferTimeout(60000);
#endif
}

void FogHubUpdater::setState(State state)
{
    m_State = state;
    emit changed();
}

void FogHubUpdater::check()
{
    if (!installed() || m_Checking || m_State == Downloading || m_State == Ready || m_State == Applying) return;
    m_Checking = true;
    auto* reply = m_Network.get(QNetworkRequest(releaseFile("signed-" + channel + ".json")));
    reply->setReadBufferSize(manifestLimit + 1);
    connect(reply, &QIODevice::readyRead, this, [reply] {
        if (reply->bytesAvailable() > manifestLimit) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        m_Checking = false;
        if (reply->error() == QNetworkReply::NoError && (m_State == Idle || m_State == Available || m_State == Failed))
            readManifest(reply->readAll());
        reply->deleteLater();
    });
}

void FogHubUpdater::readManifest(const QByteArray& data)
{
#ifdef FOGHUB_UPDATER
    const auto envelope = QJsonDocument::fromJson(data).object();
    const auto payload = QByteArray::fromBase64(envelope["feed"].toString().toLatin1());
    const auto signature = QByteArray::fromBase64(envelope["signature"].toString().toLatin1());
    if (!authentic(payload, signature)) {
        qWarning() << "FogHub update feed signature rejected";
        return;
    }
    const auto assets = QJsonDocument::fromJson(payload).object()["Assets"].toArray();
    const QRegularExpression stable(QStringLiteral("^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)$"));
    const QRegularExpression sha256(QStringLiteral("^[a-fA-F0-9]{64}$"));
    auto best = QVersionNumber::fromString(QCoreApplication::applicationVersion());
    m_Version.clear();
    for (const auto& entry : assets) {
        const auto asset = entry.toObject();
        const auto version = asset["Version"].toString();
        const auto name = asset["FileName"].toString();
        const auto hash = asset["SHA256"].toString();
        const auto size = asset["Size"].toVariant().toLongLong();
        if (asset["PackageId"].toString() != packageId || asset["Type"].toString() != "Full" ||
            !stable.match(version).hasMatch() || name != packageId + "-" + version + "-" + channel + "-full.nupkg" ||
            !sha256.match(hash).hasMatch() || size <= 0) continue;
        const auto candidate = QVersionNumber::fromString(version);
        if (candidate <= best) continue;
        best = candidate;
        m_Version = version;
        m_File = name;
        m_Size = size;
        m_Digest = QByteArray::fromHex(hash.toLatin1());
    }
    setState(m_Version.isEmpty() ? Idle : Available);
#else
    Q_UNUSED(data)
#endif
}

void FogHubUpdater::consume(QNetworkReply* reply)
{
    while (reply->bytesAvailable() && m_Output) {
        const auto bytes = reply->read(128 * 1024);
        if (bytes.isEmpty() || bytes.size() > m_Size - m_Output->pos() ||
            m_Output->write(bytes) != bytes.size()) {
            m_Output.reset();
            reply->abort();
            return;
        }
        m_Hash.addData(bytes);
        const int percent = int(100.0 * m_Output->pos() / m_Size);
        if (percent != m_Progress) {
            m_Progress = percent;
            emit changed();
        }
    }
}

void FogHubUpdater::download()
{
    if (m_State != Available && m_State != Failed) return;
    m_Output = std::make_unique<QSaveFile>(packagePath(m_File));
    if (!m_Output->open(QIODevice::WriteOnly)) {
        m_Output.reset();
        setState(Failed);
        return;
    }
    m_Hash.reset();
    m_Progress = 0;
    setState(Downloading);
    auto* reply = m_Network.get(QNetworkRequest(releaseFile(m_File, m_Version)));
    reply->setReadBufferSize(512 * 1024);
    connect(reply, &QIODevice::readyRead, this, [this, reply] { consume(reply); });
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        consume(reply);
        const bool ok = reply->error() == QNetworkReply::NoError && m_Output &&
                        m_Output->pos() == m_Size && m_Hash.result() == m_Digest && m_Output->commit();
        if (!ok) qWarning() << "FogHub update download or verification failed:" << reply->error();
        m_Output.reset();
        reply->deleteLater();
        setState(ok ? Ready : Failed);
    });
}

void FogHubUpdater::apply()
{
#ifdef FOGHUB_UPDATER
    if (m_State != Ready || Session::get() != nullptr) return;
    if (instanceHandle == INVALID_HANDLE_VALUE) {
        setState(Failed);
        return;
    }
    CloseHandle(instanceHandle);
    instanceHandle = openInstanceFile(0);
    if (instanceHandle == INVALID_HANDLE_VALUE) {
        enterInstance();
        return;
    }
    try {
        // A game or another client may have held the prepared package for hours.
        QFile package(packagePath(m_File));
        QCryptographicHash check(QCryptographicHash::Sha256);
        if (!package.open(QIODevice::ReadOnly) || package.size() != m_Size ||
            !check.addData(&package) || check.result() != m_Digest)
            throw std::runtime_error("Staged package failed verification");
        Velopack::UpdateManager manager(".");
        Velopack::VelopackAsset asset{};
        asset.FileName = m_File.toStdString();
        QSettings().sync();
        manager.WaitExitThenApplyUpdates(asset, true, true);
        setState(Applying);
        QCoreApplication::quit();
    } catch (const std::exception& e) {
        qWarning() << "FogHub update apply failed:" << e.what();
        CloseHandle(instanceHandle);
        enterInstance();
        setState(Failed);
    }
#endif
}
