QT = core gui testlib
CONFIG += console testcase c++17
TARGET = tst_foghubalert
DEFINES += SDL_MAIN_HANDLED
INCLUDEPATH += ../../app ../../libs/windows/include/x64/SDL2
LIBS += -L$$PWD/../../libs/windows/lib/x64 -lSDL2 -lSDL2_ttf
SOURCES += tst_foghubalert.cpp ../../app/backend/foghubbalancealert.cpp ../../app/streaming/video/overlaymanager.cpp
