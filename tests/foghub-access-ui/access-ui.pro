QT = core gui qml quick qmltest network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubaccessui
DEFINES += QUICK_TEST_SOURCE_DIR=\\\"$$PWD\\\"
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += accessui.cpp ../../app/backend/foghubaccessform.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubaccessform.h ../../app/backend/foghubaccount.h
