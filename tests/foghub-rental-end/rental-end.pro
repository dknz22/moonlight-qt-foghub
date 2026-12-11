QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubrentalend
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubrentalend.cpp ../../app/backend/foghubrentalend.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubrentalend.h ../../app/backend/foghubaccount.h
