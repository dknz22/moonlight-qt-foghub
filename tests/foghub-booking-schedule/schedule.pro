QT = core testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubbookingschedule
INCLUDEPATH += ../../app/backend
SOURCES += tst_foghubbookingschedule.cpp ../../app/backend/foghubbookingschedule.cpp
HEADERS += ../../app/backend/foghubbookingschedule.h
