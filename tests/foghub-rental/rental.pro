QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubrentalterms
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubrentalterms.cpp ../../app/backend/foghubrentalterms.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubrentalterms.h ../../app/backend/foghubaccount.h
