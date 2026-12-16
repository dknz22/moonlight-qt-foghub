QT = core network testlib
CONFIG += console c++17
TARGET = reports
include(../../third_party/sentry-native/sentry.pri)
DEFINES += FOGHUB_REPORT_TEST
INCLUDEPATH += ../foghub-account
SOURCES += main.cpp ../../app/backend/foghubrentalterms.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubrentalterms.h ../../app/backend/foghubaccount.h
INCLUDEPATH += ../../app/backend ../../moonlight-common-c/moonlight-common-c/src
SOURCES += ../../app/backend/foghubreport.cpp
