QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubhistory
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubhistory.cpp ../../app/backend/foghubhistory.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubhistory.h ../../app/backend/foghubaccount.h
