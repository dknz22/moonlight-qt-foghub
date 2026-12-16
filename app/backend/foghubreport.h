#pragma once

#ifdef FOGHUB_REPORTS
#include <QNetworkReply>
#include <array>
#include <atomic>
#include <cstdarg>

namespace FogReport {
enum class Stage {
    Stream, Platform, Resolve, AudioInit, Rtsp, ControlInit, VideoInit, InputInit,
    ControlStart, VideoStart, AudioStart, InputStart, Launch, Discovery, Pairing, Access
};
enum class Reason {
    Ignore, Failed, Refused, Reset, Timeout, Network, Host, Dns, Tls, Certificate,
    Closed, Aborted, BrokenPipe, AccessDenied, Malformed, Response, Resume, Minimized,
    Pair, Identity, Api, RtspParse, RtspDecrypt, Codec, Disconnected, Configuration
};

struct Failure {
    Reason reason = Reason::Ignore;
    int code = 0;
    enum Source { Callback, Exception } source = Callback;
    std::array<void*, 24> frames{};
    int count = 0;

    Failure() = default;
    Failure(Reason reason, int code = 0, Source source = Callback);
    static Failure network(int code, const QString& text, Source source = Callback);
    static Failure host(int code, const QString& text);
    static Failure access(int status, QNetworkReply::NetworkError error, const QString& text);
    void send(Stage stage) const;
};

// One per Session. Only the connection thread records stage diagnostics.
struct Startup {
    std::atomic<bool> active{false};
    Stage stage = Stage::Stream;
    Failure detail;
    void starting(int id);
    void log(const char* format, va_list args);
    void failed(int id, int code, int socketError);
    void finish(int result);
    void stop() { active = false; }
    void launchFailed(const Failure& failure);
};
}
Q_DECLARE_METATYPE(FogReport::Failure)
#endif
