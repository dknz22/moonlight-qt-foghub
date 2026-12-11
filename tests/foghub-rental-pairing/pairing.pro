QT = core gui network testlib
CONFIG += console testcase c++17
CONFIG -= app_bundle
TARGET = tst_foghubrentalpairing
backend = $$PWD/../../app/backend
INCLUDEPATH += $$PWD $$backend $$PWD/../../app $$PWD/../foghub-account \
               $$PWD/../../moonlight-common-c/moonlight-common-c/src

# Give this translation unit the test ComputerManager while retaining real terms,
# persisted Moonlight hosts, and the same adapter source as the application.
pairing.input = $$backend/foghubrentalpairing.cpp
pairing.output = $$OUT_PWD/foghubrentalpairing.cpp
pairing.CONFIG = verbatim
QMAKE_SUBSTITUTES += pairing
SOURCES += tst_foghubrentalpairing.cpp $$pairing.output $$backend/foghubrentalterms.cpp $$backend/foghubaccount.cpp \
           $$backend/nvcomputer.cpp $$backend/nvaddress.cpp $$backend/nvapp.cpp $$backend/nvhttp.cpp
HEADERS += computermanager.h $$backend/foghubrentalpairing.h $$backend/foghubrentalterms.h $$backend/foghubaccount.h $$backend/nvhttp.h
