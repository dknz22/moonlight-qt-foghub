#include "foghubreport.h"
#include <Limelight.h>
#include <sentry.h>
#include <QCoreApplication>
#include <QEventLoop>
#include <QVersionNumber>
#include <QNetworkProxy>
#include <QTemporaryDir>
#include <QThreadPool>
#include <QTimer>
#include <chrono>
#include <cstring>
#ifdef Q_OS_WIN
#include <windows.h>
#else
#include <dlfcn.h>
#include <execinfo.h>
#endif

namespace FogReport {
namespace {
constexpr const char* stages[] = {
    "stream initialization", "platform initialization", "name resolution",
    "audio stream initialization", "RTSP handshake", "control stream initialization",
    "video stream initialization", "input stream initialization", "control stream establishment",
    "video stream establishment", "audio stream establishment", "input stream establishment",
    "application launch", "host discovery", "pairing", "access restoration"
};
constexpr const char* reasons[] = {
    "ignored", "stage failed", "connection refused", "connection reset", "timeout",
    "network unreachable", "host unreachable", "dns", "TLS handshake", "certificate mismatch",
    "remote host closed", "connection aborted", "broken pipe", "host access denied",
    "invalid response", "host response", "cannot resume another device session",
    "application minimized", "pairing failed", "host identity mismatch", "API response",
    "invalid RTSP response", "RTSP decryption failed", "no compatible codec",
    "network disconnected", "unsupported stream configuration"
};
static_assert(int(Stage::Access) + 1 == std::size(stages));
static_assert(int(Reason::Configuration) + 1 == std::size(reasons));
static_assert(STAGE_MAX == int(Stage::Launch) && STAGE_RTSP_HANDSHAKE == int(Stage::Rtsp));

Reason socketReason(int code)
{
    switch (code) {
    case 10061: case 111: return Reason::Refused;
    case 10054: case 104: return Reason::Reset;
    case 10060: case 110: return Reason::Timeout;
    case 10051: case 101: return Reason::Network;
    case 10065: case 113: return Reason::Host;
    case 10053: case 103: return Reason::Aborted;
    case 10050: case 10052: return Reason::Disconnected;
    case 11001: case 11002: return Reason::Dns;
    case 32: return Reason::BrokenPipe;
    default: return Reason::Failed;
    }
}

Reason classify(const QString& text)
{
    // Match locally only. Never pass the string or any extracted substring to the SDK.
    const auto t = text.toLower();
    if (t.contains("econnreset") || t.contains("connection reset") || t.contains("forcibly closed")) return Reason::Reset;
    if (t.contains("econnrefused") || t.contains("connection refused")) return Reason::Refused;
    if (t.contains("enetunreach") || t.contains("network is unreachable") || t.contains("network unreachable")) return Reason::Network;
    if (t.contains("ehostunreach") || t.contains("no route to host") || t.contains("host unreachable")) return Reason::Host;
    if (t.contains("timed out") || t.contains("timeout") || t.contains("etimedout")) return Reason::Timeout;
    if (t.contains("certificate")) return Reason::Certificate;
    if (t.contains("broken pipe")) return Reason::BrokenPipe;
    return Reason::Failed;
}
}

Failure::Failure(Reason why, int number, Source origin) : reason(why), code(number), source(origin)
{
    if (reason == Reason::Ignore) return;
#ifdef Q_OS_WIN
    count = CaptureStackBackTrace(1, ULONG(frames.size()), frames.data(), nullptr);
#else
    count = backtrace(frames.data(), int(frames.size()));
#endif
}

Failure Failure::network(int code, const QString& text, Source source)
{
    Reason why = classify(text);
    switch (code) {
    case QNetworkReply::OperationCanceledError: return {};
    case QNetworkReply::ConnectionRefusedError: why = Reason::Refused; break;
    case QNetworkReply::TimeoutError: why = Reason::Timeout; break;
    case QNetworkReply::HostNotFoundError: why = Reason::Dns; break;
    case QNetworkReply::RemoteHostClosedError:
        if (why == Reason::Failed) why = Reason::Closed;
        break;
    case QNetworkReply::SslHandshakeFailedError:
        if (why == Reason::Failed) why = Reason::Tls;
        break;
    case QNetworkReply::NetworkSessionFailedError:
    case QNetworkReply::TemporaryNetworkFailureError:
        if (why == Reason::Failed) why = Reason::Disconnected;
        break;
    }
    return {why, code, source};
}

Failure Failure::host(int code, const QString& text)
{
    auto why = classify(text);
    if (why == Reason::Failed) {
        switch (code) {
        case 401: why = Reason::AccessDenied; break;
        case 470: why = Reason::Resume; break;
        case 525: why = Reason::Minimized; break;
        case -1: why = Reason::Malformed; break;
        default: why = Reason::Response;
        }
    }
    return {why, code, Exception};
}

Failure Failure::access(int status, QNetworkReply::NetworkError error, const QString& text)
{
    if (error == QNetworkReply::OperationCanceledError) return {};
    if (status == 408 || status == 504) return {Reason::Timeout, status};
    if (status == 429 || (status >= 500 && status < 600)) return {Reason::Api, status};
    if (status && (status < 200 || status >= 300)) return {};
    return error == QNetworkReply::NoError ? Failure() : network(error, text);
}

void Startup::starting(int id)
{
    stage = id > 0 && id < STAGE_MAX ? Stage(id) : Stage::Stream;
    detail = {};
}

void Startup::log(const char* fmt, va_list args)
{
    // Only read known format signatures from the pinned common-c revision.
    // No formatting, host names, logs or successful retry history.
    if (!strcmp(fmt, "connect() failed: %d\n") || !strcmp(fmt, "socket() failed: %d\n") ||
        !strcmp(fmt, "Failed to receive RTSP reply: %d\n") ||
        !strcmp(fmt, "Failed to read RTSP response: %d\n") ||
        !strcmp(fmt, "Failed to send RTSP message: %d\n") ||
        !strcmp(fmt, "Start A failed: %d\n") || !strcmp(fmt, "Start B failed: %d\n")) {
        int code = va_arg(args, int);
        detail = {socketReason(code), code};
    } else if (!strcmp(fmt, "Failed to establish ENet connection on UDP port %u: error %d\n") ||
               !strcmp(fmt, "RTSP: Failed to connect to UDP port %u: error %d\n")) {
        (void)va_arg(args, int);
        int code = va_arg(args, int);
        detail = {socketReason(code), code};
    } else if (!strcmp(fmt, "Failed to establish ENet connection on UDP port %u: timed out\n") ||
               !strcmp(fmt, "RTSP request timed out\n")) detail = {Reason::Timeout};
    else if (!strcmp(fmt, "Failed to parse RTSP response\n")) detail = {Reason::RtspParse};
    else if (!strcmp(fmt, "Failed to decrypt RTSP response\n")) detail = {Reason::RtspDecrypt};
    else if (!strcmp(fmt, "No mutually supported video codec found in RTSP DESCRIBE response\n")) detail = {Reason::Codec};
}

void Startup::failed(int id, int code, int socketError)
{
    if (int(stage) != id) starting(id);
    auto why = socketReason(code);
    if (why == Reason::Failed && (code == 0 || code == -1)) {
        if (detail.reason != Reason::Ignore) {
            if (!detail.code) detail.code = code;
            return;
        }
        if (!code && socketReason(socketError) != Reason::Failed) {
            code = socketError;
            why = socketReason(code);
        }
    }
    if (why == Reason::Failed && stage == Stage::Resolve) why = Reason::Dns;
    if (why == Reason::Failed && stage == Stage::Rtsp && code >= 300 && code < 600) why = Reason::Response;
    detail = {why, code};
}

void Startup::finish(int result)
{
    if (!active.exchange(false) || !result) return;
    if (detail.reason == Reason::Ignore) failed(int(stage), result, 0);
    detail.send(stage);
}

void Startup::launchFailed(const Failure& failure)
{
    if (active.exchange(false)) failure.send(Stage::Launch);
}

namespace {
struct Report {
    Stage stage;
    Failure failure;
    QByteArray release;
    QByteArray payload;
};

void field(sentry_value_t object, const char* key, const QByteArray& value)
{
    sentry_value_set_by_key(object, key, sentry_value_new_string(value.constData()));
}

// Discard the entire enriched scope. Rebuild exclusively from typed diagnostics.
sentry_value_t cleanEvent(sentry_value_t enriched, sentry_hint_t*, void* data)
{
    sentry_value_decref(enriched);
    const auto& report = *static_cast<Report*>(data);
    const auto& failure = report.failure;
    const QByteArray stage = stages[int(report.stage)];
    const QByteArray reason = reasons[int(failure.reason)];
    const auto summary = "FogHub Qt / " + stage + " / " + reason;
    auto event = sentry_value_new_message_event(SENTRY_LEVEL_ERROR, nullptr, summary.constData());
    field(event, "environment", "prod");
    field(event, "release", report.release);
    auto tags = sentry_value_new_object();
    field(tags, "app", "qt");
#ifdef Q_OS_WIN
    field(tags, "platform", "Windows");
#else
    field(tags, "platform", "Linux");
#endif
    field(tags, "os_version", QVersionNumber::fromString(QSysInfo::kernelVersion()).toString().toLatin1());
    field(tags, "stage", stage);
    field(tags, "reason", reason);
    field(tags, "code", QByteArray::number(failure.code));
    field(tags, "trace_source", failure.source == Failure::Exception ? "exception" : "callback");
    sentry_value_set_by_key(event, "tags", tags);
    auto fingerprint = sentry_value_new_list();
    for (const auto& part : {QByteArray("qt"), stage, reason, QByteArray::number(failure.code)})
        sentry_value_append(fingerprint, sentry_value_new_string(part.constData()));
    sentry_value_set_by_key(event, "fingerprint", fingerprint);

    // Keep only offsets within Moonlight. No ASLR bases, DLL names, paths or debug images.
    auto frames = sentry_value_new_list();
#ifdef Q_OS_WIN
    const auto base = GetModuleHandleW(nullptr);
#else
    Dl_info self{};
    dladdr(reinterpret_cast<void*>(&cleanEvent), &self);
    const auto base = self.dli_fbase;
#endif
    for (int i = failure.count - 1; i >= 0; --i) {
        auto pc = failure.frames[i];
#ifdef Q_OS_WIN
        MEMORY_BASIC_INFORMATION info{};
        if (!VirtualQuery(pc, &info, sizeof(info)) || info.AllocationBase != base) continue;
#else
        Dl_info info{};
        if (!dladdr(pc, &info) || info.dli_fbase != base) continue;
#endif
        auto frame = sentry_value_new_object();
        field(frame, "module", "Moonlight");
        field(frame, "function", "Moonlight+0x" + QByteArray::number(quintptr(pc) - quintptr(base), 16));
        sentry_value_append(frames, frame);
    }
    auto trace = sentry_value_new_object();
    sentry_value_set_by_key(trace, "frames", frames);
    auto exception = sentry_value_new_exception("FogHubConnectionError", summary.constData());
    sentry_value_set_by_key(exception, "stacktrace", trace);
    sentry_event_add_exception(event, exception);
    return event;
}

void collect(sentry_envelope_t* envelope, void* data)
{
    // Only the event item is allowed. Omit the SDK envelope's DSN and trace headers.
    auto event = sentry_envelope_get_event(envelope);
    if (!sentry_value_is_null(event)) {
        auto id = sentry_value_as_string(sentry_value_get_by_key(event, "event_id"));
        if (char* json = sentry_value_to_json(event)) {
            static_cast<Report*>(data)->payload = QByteArray("{\"event_id\":\"") + id +
                "\"}\n{\"type\":\"event\",\"length\":" + QByteArray::number(strlen(json)) + "}\n" + json + "\n";
            sentry_free(json);
        }
    }
    sentry_envelope_free(envelope);
}

void deliver(Report report)
{
#ifdef FOGHUB_REPORT_TEST
    const auto port = qEnvironmentVariableIntValue("FOGHUB_TEST_PORT");
    if (port <= 0 || port > 65535) return;
    const QByteArray dsn = "http://local@127.0.0.1:" + QByteArray::number(port) + "/1";
#else
    const QByteArray dsn = "https://52a2edf1d3e850e752b171cad2296dd8@vseok.su/1009";
#endif
    // Isolate SDK persistence from other clients and previous runs.
    QTemporaryDir directory;
    if (!directory.isValid()) return;
    if (QCoreApplication::closingDown()) return;
    auto options = sentry_options_new();
    if (!options) return;
    sentry_options_set_debug(options, 0);
    sentry_options_set_dsn(options, dsn.constData());
    sentry_options_set_database_path(options, directory.path().toUtf8().constData());
    sentry_options_set_auto_session_tracking(options, 0);
    sentry_options_set_send_client_reports(options, 0);
    sentry_options_set_symbolize_stacktraces(options, 0);
    sentry_options_set_max_breadcrumbs(options, 0);
    sentry_options_set_traces_sample_rate(options, 0);
    sentry_options_set_sample_rate(options, 1);
    sentry_options_set_before_send(options, cleanEvent, &report);
    auto transport = sentry_transport_new(collect);
    if (!transport) {
        sentry_options_free(options);
        return;
    }
    sentry_transport_set_state(transport, &report);
    sentry_options_set_transport(options, transport);
    if (sentry_init(options)) return;
    sentry_capture_event(sentry_value_new_event());
    sentry_close();
    if (report.payload.isEmpty() || QCoreApplication::closingDown()) return;

    QUrl url = QUrl::fromEncoded(dsn);
    const auto key = url.userName().toLatin1();
    url.setUserName({});
    url.setPath("/api" + url.path() + "/envelope/");
    QNetworkRequest request(url);
    request.setRawHeader("Content-Type", "application/x-sentry-envelope");
    request.setRawHeader("X-Sentry-Auth", "Sentry sentry_version=7, sentry_key=" + key);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
    QNetworkAccessManager network;
#ifdef FOGHUB_REPORT_TEST
    network.setProxy(QNetworkProxy::NoProxy);
#endif
    QEventLoop loop;
    QObject::connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, &loop, &QEventLoop::quit);
    auto reply = network.post(request, report.payload);
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    QTimer::singleShot(4000, &loop, &QEventLoop::quit);
    if (!reply->isFinished()) loop.exec();
    if (!reply->isFinished()) reply->abort();
}

struct Queue {
    QHash<QByteArray, std::chrono::steady_clock::time_point> recent;
    std::atomic<int> pending{0};
    QThreadPool pool;
    Queue() { pool.setMaxThreadCount(1); }
};
Q_GLOBAL_STATIC(Queue, queue)
}

void Failure::send(Stage stage) const
{
    if (reason == Reason::Ignore || QCoreApplication::closingDown()) return;
    auto worker = queue();
    if (!worker) return;
    if (worker->pending.fetch_add(1) >= 8) {
        --worker->pending;
        return;
    }
    using Clock = std::chrono::steady_clock;
    const auto now = Clock::now();
    Report report{stage, *this, QCoreApplication::applicationVersion().toUtf8(), {}};
    worker->pool.start([worker, report, now] {
        // Serialized with SDK initialization on our own thread, independent of host polling.
        auto& recent = worker->recent;
        const auto key = QByteArray::number(int(report.stage)) + '/' +
                QByteArray::number(int(report.failure.reason)) + '/' + QByteArray::number(report.failure.code);
        for (auto it = recent.begin(); it != recent.end(); ) {
            if (now - it.value() >= std::chrono::seconds(60)) it = recent.erase(it);
            else ++it;
        }
        if (!recent.contains(key) && !QCoreApplication::closingDown()) {
            recent.insert(key, now);
            deliver(report);
        }
        --worker->pending;
    });
}
}
