#include "foghubvoice.h"
#include "foghubrentalterms.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSettings>
#ifdef Q_OS_WIN
#include "../settings/streamingpreferences.h"
#include <QApplication>
#include <QClipboard>
#include <QLocale>
#include <QPainter>
#include <QQuickView>
#include <QQuickItem>
#include <QQmlContext>
#include <QScreen>
#include <QSystemTrayIcon>
#include <QTranslator>
#include <QQuickStyle>
#include <qt_windows.h>
#include <iostream>
#endif

namespace {
QString helper(bool legacy = false)
{
    return QCoreApplication::applicationDirPath() + (legacy ?
        "/tools/echowarp/EchoWarp-0.9.1.exe" : "/tools/echowarp/EchoWarp.exe");
}

void sendMessage(QProcess& child, const QJsonObject& data)
{
    child.write(QJsonDocument(data).toJson(QJsonDocument::Compact) + '\n');
}

void terminateChild(QProcess& child)
{
    if (child.state() == QProcess::NotRunning) return;
    child.kill();
    child.waitForFinished(1000);
}

QVariantMap preferences(const QVariantMap& input)
{
    const int mute = qBound(1, input.value("toggle", 9).toInt(), 12);
    int talk = qBound(1, input.value("talk", 8).toInt(), 12);
    if (mute == talk) talk = mute == 8 ? 7 : 8;
    return {{"device", input.value("device").toString().left(1024)},
            {"gain", qBound(0, input.value("gain", 100).toInt(), 150)},
            {"denoise", input.value("denoise").toBool()},
            {"ptt", input.value("ptt").toBool()}, {"talk", talk}, {"toggle", mute}};
}
}

FogHubVoice::FogHubVoice(QObject* parent) : QObject(parent)
{
    m_Options = preferences(QSettings().value("FogHub/voice").toMap());
    for (auto* child : {&m_Audio, &m_Listing, &m_Tray}) {
        child->setStandardErrorFile(QProcess::nullDevice());
#ifdef Q_OS_WIN
        child->setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args) {
            args->flags |= CREATE_NO_WINDOW;
        });
#endif
    }
    connect(&m_Listing, qOverload<int,QProcess::ExitStatus>(&QProcess::finished), this, [this]() {
        m_Devices = QJsonDocument::fromJson(m_Listing.readAllStandardOutput()).array().toVariantList();
        emit devicesChanged();
    });
    connect(&m_Audio, &QProcess::readyReadStandardOutput, this, &FogHubVoice::readAudio);
    connect(&m_Audio, qOverload<int,QProcess::ExitStatus>(&QProcess::finished), this, &FogHubVoice::finished);
    connect(&m_Audio, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            m_Result = "missing";
            finished();
        }
    });
    m_Retry.setSingleShot(true);
    m_Timeout.setSingleShot(true);
    connect(&m_Retry, &QTimer::timeout, this, &FogHubVoice::startAudio);
    connect(&m_Timeout, &QTimer::timeout, this, [this]() {
        if (m_Test) m_Result = "device";
        else if (m_Result != "media") m_Result = "network";
        m_Audio.kill();
    });
    connect(&m_Keys, &QTimer::timeout, this, &FogHubVoice::pollKeys);
}

FogHubVoice::~FogHubVoice()
{
    stopAudio();
    terminateChild(m_Listing);
    terminateChild(m_Tray);
}

bool FogHubVoice::available() const
{
#ifdef Q_OS_WIN
    return QFileInfo(helper()).isFile();
#else
    return false;
#endif
}

void FogHubVoice::setLevel(int value)
{
    if (m_Level == value) return;
    m_Level = value;
    emit levelChanged();
}

void FogHubVoice::setState(const QString& code)
{
    if (m_State == code) return;
    if (code != "live" && code != "test" && code != "silent") m_Quiet.invalidate();
    m_State = code;
    emit changed();
}

void FogHubVoice::setArmed(bool value)
{
    if (m_Armed == value) return;
    m_Armed = value;
    emit armedChanged();
    if (m_InTray) {
        // A shortcut can re-enable the microphone only after explicit consent.
        if (value && !m_Keys.isActive()) m_Keys.start(16);
        if (!value) m_Held = false;
        if (!m_Stopped && m_Audio.state() == QProcess::Running) {
            updateControls();
            setLevel(0);
            setState(value ? "connecting" : "off");
        } else if (value) retry();
        else stopAudio();
    }
    emit changed();
}

void FogHubVoice::save()
{
    if (!m_InTray) QSettings().setValue("FogHub/voice", m_Options);
}

void FogHubVoice::configure(const QString& name, const QVariant& value)
{
    if (!m_Options.contains(name)) return;
    if (name == "toggle" || name == "talk") {
        const auto other = name == "toggle" ? "talk" : "toggle";
        if (value.toInt() == m_Options.value(other).toInt()) m_Options[other] = m_Options.value(name);
    }
    m_Options.insert(name, value);
    m_Options = preferences(m_Options);
    if (name == "ptt" || name == "talk" || name == "toggle") {
        m_Held = false;
        m_ToggleDown = true;
    }
    save();
    updateControls();
    emit changed();
}

void FogHubVoice::refresh()
{
    if (!available() || m_Listing.state() != QProcess::NotRunning) return;
    m_Listing.start(helper(), QStringList());
    sendMessage(m_Listing, {{"mode","devices"}});
}

void FogHubVoice::test(bool start)
{
    if (m_InTray || !available()) return;
    stopAudio();
    if (start) {
        m_Test = true;
        startAudio();
    }
}

void FogHubVoice::bind(QObject* rental, const QString& pc)
{
    stopAudio();
    m_Rental = qobject_cast<FogHubRentalTerms*>(rental);
    m_Session = m_Rental ? m_Rental->sessionId() : 0;
    m_Pc = pc;
}

void FogHubVoice::begin()
{
#ifdef Q_OS_WIN
    if (!available() || !m_Rental || !m_Session || m_Session != m_Rental->sessionId() ||
        !m_Rental->activePcId() || m_TrayStarted) return;
    const auto endpoint = m_Rental->takeVoiceEndpoint();
    if (endpoint.isEmpty() && !m_Armed && !m_Rental->pcInfo().value("microphone").toBool()) return;
    m_TrayStarted = true;
    m_Tray.start(QCoreApplication::applicationFilePath(), {"--foghub-mic-tray"});
    if (!m_Tray.waitForStarted(1500)) { setState("missing"); return; }
    const auto language = StreamingPreferences::get()->language;
    const bool russian = language == StreamingPreferences::LANG_RU ||
            (language == StreamingPreferences::LANG_AUTO && QLocale::system().language() == QLocale::Russian);
    sendMessage(m_Tray, {{"endpoint", endpoint}, {"armed", m_Armed}, {"pc", m_Pc},
                        {"options", QJsonObject::fromVariantMap(m_Options)}, {"ru", russian}});
    // SDL can take over the GUI thread immediately after connectionStarted.
    if (!m_Tray.waitForBytesWritten(1000) && m_Tray.bytesToWrite()) terminateChild(m_Tray);
#endif
}

void FogHubVoice::end()
{
    if (!m_TrayStarted) return;
    m_TrayStarted = false;
    if (m_Tray.state() != QProcess::NotRunning) {
        m_Tray.closeWriteChannel();
        if (!m_Tray.waitForFinished(1200)) terminateChild(m_Tray);
    }
    const auto options = QJsonDocument::fromJson(m_Tray.readAllStandardOutput()).object();
    if (!options.isEmpty()) {
        m_Options = preferences(options.toVariantMap());
        save();
    }
    setArmed(false);
    if (m_Rental && m_Session == m_Rental->sessionId()) m_Rental->refreshVoiceEndpoint();
    emit changed();
}

QJsonObject FogHubVoice::controls() const
{
    auto data = QJsonObject::fromVariantMap(m_Options);
    data.insert("paused", m_InTray && !m_Armed);
    data.insert("open", m_Test || (m_Armed && (!m_Options.value("ptt").toBool() || m_Held)));
    return data;
}

void FogHubVoice::updateControls()
{
    if (!m_Stopped && m_Audio.state() == QProcess::Running && m_Audio.bytesToWrite() < 4096)
        sendMessage(m_Audio, controls());
}

void FogHubVoice::pollKeys()
{
#ifdef Q_OS_WIN
    const auto down = [this](const char* key) {
        return (GetAsyncKeyState(VK_F1 + m_Options.value(key).toInt() - 1) & 0x8000) != 0;
    };
    const bool toggle = down("toggle");
    if (toggle && !m_ToggleDown && !m_Endpoint.isEmpty()) setArmed(!m_Armed);
    m_ToggleDown = toggle;
    const bool held = m_Armed && m_Options.value("ptt").toBool() && down("talk");
    if (m_Held != held || ++m_Ticks >= 5) {
        m_Held = held;
        m_Ticks = 0;
        updateControls();
    }
#endif
}

void FogHubVoice::pasteLink()
{
#ifdef Q_OS_WIN
    // Read the clipboard only in response to an explicit action in the tray.
    if (!m_InTray || !m_Armed || !m_Stopped) return;
    const auto endpoint = FogHubRentalTerms::parseVoiceLink(QGuiApplication::clipboard()->text());
    if (endpoint.isEmpty()) {
        setState("invalid");
        return;
    }
    m_Endpoint = endpoint;
    m_Legacy = false;
    retry();
#endif
}

void FogHubVoice::retry()
{
    if (!m_InTray || !m_Armed) return;
    stopAudio();
    m_Retries = 0;
    startAudio();
}

void FogHubVoice::startAudio()
{
    if (!m_Test && (!m_InTray || !m_Armed)) return;
    if (!m_Test && m_Endpoint.isEmpty()) { setState("noLink"); return; }
    m_Stopped = false;
    m_Result.clear();
    setState("connecting");
    m_Timeout.start(m_Test ? 5000 : 15000);
    m_Audio.start(helper(m_Legacy), QStringList());
    if (m_Stopped) return;
    sendMessage(m_Audio, {{"mode", m_Test ? "test" : "stream"},
                         {"endpoint", m_Endpoint}, {"controls", controls()}});
}

void FogHubVoice::stopAudio()
{
    m_Stopped = true;
    m_Timeout.stop();
    m_Retry.stop();
    terminateChild(m_Audio);
    m_Test = false;
    setLevel(0);
    setState("off");
}

void FogHubVoice::readAudio()
{
    while (m_Audio.canReadLine()) {
        const auto line = m_Audio.readLine().trimmed();
        if (m_Stopped) continue;
        if (line == "negotiating") {
            // Keep the WebRTC timeout separate from the initial API and login.
            m_Result = "media";
            m_Timeout.start(20000);
        } else if (line.startsWith("level ")) {
            m_Timeout.start(4000);
            m_Retries = 0;
            if (!m_Test && !m_Armed) continue;
            setLevel(qBound(0, line.mid(6).toInt(), 100));
            if (!controls().value("open").toBool()) {
                setState("waiting");
                continue;
            }
            if (m_Level) m_Quiet.invalidate();
            else if (!m_Quiet.isValid()) m_Quiet.start();
            setState(m_Quiet.isValid() && m_Quiet.elapsed() >= 3500 ? "silent" : m_Test ? "test" : "live");
        } else m_Result = QString::fromLatin1(line);
    }
}

void FogHubVoice::finished()
{
    readAudio();
    if (m_Stopped) return;
    m_Timeout.stop();
    setLevel(0);
    if (!m_Armed && !m_Test) {
        m_Stopped = true;
        setState("off");
        return;
    }
    if (m_Result == "legacy" && !m_Legacy) {
        m_Legacy = true;
        m_Retry.start(0);
        return;
    }
    if ((m_Result == "network" || m_Result == "media") && !m_Test && m_Retries < 3) {
        setState("retrying");
        m_Retry.start(1000 << m_Retries++);
        return;
    }
    m_Test = false;
    m_Stopped = true;
    setState(m_Result.isEmpty() ? "failed" : m_Result);
    emit changed();
}

#ifdef Q_OS_WIN
int FogHubVoice::trayMain(int argc, char** argv)
{
    const auto pipe = GetStdHandle(STD_INPUT_HANDLE);
    if (GetFileType(pipe) != FILE_TYPE_PIPE) return 1;
    std::string input;
    if (!std::getline(std::cin, input) || input.size() > 16384) return 1;
    const auto data = QJsonDocument::fromJson(QByteArray::fromStdString(input)).object();
    if (!data.value("armed").isBool()) return 1;

    QApplication app(argc, argv);
    app.setOrganizationName("FogHub");
    app.setApplicationName("FogHubVoice");
    app.setQuitOnLastWindowClosed(false);
    if (!QSystemTrayIcon::isSystemTrayAvailable()) return 1;
    QTranslator translator;
    if (data.value("ru").toBool() && translator.load(":/languages/qml_ru"))
        app.installTranslator(&translator);
    QQuickStyle::setStyle("Material");
    FogHubVoice voice;
    voice.m_InTray = true;
    voice.m_Endpoint = data.value("endpoint").toObject();
    voice.m_Options = preferences(data.value("options").toObject().toVariantMap());
    const QIcon liveIcon(":/res/foghub_mic.svg");
    auto muted = liveIcon.pixmap(32, 32);
    {
        QPainter painter(&muted);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setCompositionMode(QPainter::CompositionMode_SourceIn);
        painter.fillRect(muted.rect(), QColor("#BCBEC5"));
        painter.setCompositionMode(QPainter::CompositionMode_SourceOver);
        painter.setWindow(0, 0, 32, 32);
        painter.setPen(QPen(QColor("#1B1D22"), 6, Qt::SolidLine, Qt::RoundCap));
        painter.drawLine(4, 4, 28, 28);
        painter.setPen(QPen(QColor("#FF958D"), 3, Qt::SolidLine, Qt::RoundCap));
        painter.drawLine(4, 4, 28, 28);
    }
    const QIcon mutedIcon(muted);
    QSystemTrayIcon tray(mutedIcon);
    QQuickView view;
    view.setFlags(Qt::Tool | Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint);
    view.setColor(QColor("#1B1D22"));
    view.rootContext()->setContextProperty("voiceControl", &voice);
    view.rootContext()->setContextProperty("computerName", data.value("pc").toString());
    view.setSource(QUrl("qrc:/gui/FogHubMicTray.qml"));
    if (view.status() != QQuickView::Ready) return 1;
    const auto position = [&]() {
        const auto rect = QGuiApplication::primaryScreen()->availableGeometry();
        view.setPosition(rect.right() - view.width() - 10, rect.bottom() - view.height() - 10);
    };
    connect(&view, &QQuickView::heightChanged, &view, position);
    auto show = [&]() {
        voice.refresh();
        position();
        view.show();
        view.raise();
        view.requestActivate();
    };
    connect(&tray, &QSystemTrayIcon::activated, &view, [&](QSystemTrayIcon::ActivationReason reason) {
        if (reason == QSystemTrayIcon::Trigger || reason == QSystemTrayIcon::Context) show();
    });
    connect(&tray, &QSystemTrayIcon::messageClicked, &view, show);
    QString lastWarning;
    const auto update = [&]() {
        const auto caption = view.rootObject()->property("statusText").toString();
        const auto& icon = (voice.state() == "live" || voice.state() == "silent") ? liveIcon : mutedIcon;
        if (tray.icon().cacheKey() != icon.cacheKey()) tray.setIcon(icon);
        tray.setToolTip("FogHub · " + caption);
        if (!voice.armed() || !voice.m_Stopped) lastWarning.clear();
        else if (!view.isVisible() && lastWarning != caption) {
            lastWarning = caption;
            tray.showMessage("FogHub", caption, QSystemTrayIcon::Warning);
        }
    };
    connect(&voice, &FogHubVoice::changed, &view, update, Qt::QueuedConnection);
    QTimer watchdog;
    connect(&watchdog, &QTimer::timeout, &app, [&]() {
        DWORD bytes = 0;
        if (!PeekNamedPipe(pipe, nullptr, 0, nullptr, &bytes, nullptr)) app.quit();
    });
    watchdog.start(100);
    tray.show();
    voice.setArmed(data.value("armed").toBool());
    update();
    const auto result = app.exec();
    voice.stopAudio();
    // The parent runs SDL during the stream. Send one message at shutdown so
    // frequent slider changes cannot block the tray on a full pipe.
    const auto options = QJsonObject::fromVariantMap(voice.m_Options);
    std::cout << QJsonDocument(options).toJson(QJsonDocument::Compact).constData() << std::endl;
    return result;
}
#endif
