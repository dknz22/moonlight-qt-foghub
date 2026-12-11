QT = core gui qml quick qmltest network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubcheckoutui
DEFINES += QUICK_TEST_SOURCE_DIR=\\\"$$PWD\\\"
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += checkoutui.cpp ../../app/backend/foghubwallet.cpp ../../app/backend/foghubaccount.cpp ../../app/backend/qrcodegen/qrcodegen.c
HEADERS += ../../app/backend/foghubwallet.h ../../app/backend/foghubaccount.h
