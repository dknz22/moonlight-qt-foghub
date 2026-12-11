QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubbookings
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubbookings.cpp ../../app/backend/foghubbookings.cpp ../../app/backend/foghubbookingschedule.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubbookings.h ../../app/backend/foghubaccount.h
