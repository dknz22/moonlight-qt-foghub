QT += gui testlib
CONFIG += console testcase c++17
DEFINES += SDL_MAIN_HANDLED
INCLUDEPATH += ../../app ../../libs/windows/include/x64/SDL2
LIBS += -L$$PWD/../../libs/windows/lib/x64 -lSDL2 user32.lib gdi32.lib
SOURCES += tst_menu.cpp ../../app/streaming/foghubmenu.cpp
