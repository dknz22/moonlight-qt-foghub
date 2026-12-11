QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubaccount
INCLUDEPATH += ../../app/backend
SOURCES += tst_foghubaccount.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubaccount.h
