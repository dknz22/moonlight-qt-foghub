QT = core gui network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubwallet
INCLUDEPATH += ../../app/backend ../foghub-account
SOURCES += tst_foghubwallet.cpp ../../app/backend/foghubwallet.cpp ../../app/backend/foghubaccount.cpp
SOURCES += ../../app/backend/qrcodegen/qrcodegen.c
HEADERS += ../../app/backend/foghubwallet.h ../../app/backend/foghubaccount.h
