# Official sentry-native 0.17.8, 3a75314cf1549faf24ba34e63162687469d57b69
# Static SDK, backend/transport/screenshot=none. Only the Qt transport can send.
SENTRY_ROOT = $$PWD
INCLUDEPATH += $$SENTRY_ROOT/include $$SENTRY_ROOT/src
DEFINES += FOGHUB_REPORTS SENTRY_BUILD_STATIC SENTRY_SCREENSHOT_NONE \
    SENTRY_HANDLER_STACK_SIZE=64 SENTRY_CRASH_MEMORY_RESERVE=0 SENTRY_BATCHER_BUFFER_COUNT=3
SENTRY_C = $$files($$SENTRY_ROOT/src/*.c, true)
win32 {
    SENTRY_C -= $$files($$SENTRY_ROOT/src/*unix*.c, true) $$files($$SENTRY_ROOT/src/*linux*.c, true) $$files($$SENTRY_ROOT/src/*posix*.c, true)
    DEFINES += SIZEOF_LONG=4 SENTRY_THREAD_STACK_GUARANTEE_FACTOR=10
    LIBS += -ladvapi32 -ldbghelp -lshlwapi -lversion -lsynchronization
    QMAKE_CFLAGS += /std:c11
} else {
    SENTRY_C -= $$files($$SENTRY_ROOT/src/*windows*.c, true)
    SENTRY_C += $$SENTRY_ROOT/vendor/stb_sprintf.c
    DEFINES += SIZEOF_LONG=8
    LIBS += -ldl -lrt
}
SOURCES += $$SENTRY_C
