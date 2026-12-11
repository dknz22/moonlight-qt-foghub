QT = core network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubfavorites
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubfavorites.cpp ../../app/backend/foghubfavorites.cpp ../../app/backend/foghubaccount.cpp
HEADERS += ../../app/backend/foghubfavorites.h ../../app/backend/foghubaccount.h
