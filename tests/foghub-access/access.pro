QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubaccess
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubaccess.cpp ../../app/backend/foghubaccessform.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubaccessform.h ../../app/backend/foghubaccount.h
