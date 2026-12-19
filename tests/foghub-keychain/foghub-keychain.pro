!macx: error("The FogHub Keychain test requires macOS")
QT = core
CONFIG += console c++17
CONFIG -= app_bundle
TARGET = tst_foghubkeychain
DEFINES += FOGHUB_KEYCHAIN_TEST
INCLUDEPATH += ../../app/backend
SOURCES += main.cpp ../../app/backend/foghubtokenstore_mac.mm
LIBS += -framework Security -framework Foundation
