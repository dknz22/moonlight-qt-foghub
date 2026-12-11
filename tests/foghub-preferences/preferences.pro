QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubpreferences
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubpreferences.cpp ../../app/backend/foghubpreferences.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubpreferences.h ../../app/backend/foghubaccount.h
