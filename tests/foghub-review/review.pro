QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubreview
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubreview.cpp ../../app/backend/foghubreview.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubreview.h ../../app/backend/foghubaccount.h
