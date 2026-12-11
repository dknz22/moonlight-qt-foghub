#pragma once

#include "nvcomputer.h"

class ComputerManager : public QObject
{
    Q_OBJECT
public:
    QVector<NvComputer*> computers;
    int pairings = 0, discoveries = 0;
    QVector<NvComputer*> getComputers() const { return computers; }
    QString generatePinString() const { return QStringLiteral("0123"); }
    void pairHost(NvComputer*, const QString&) { ++pairings; }
    void addNewHost(const NvAddress&, bool) { ++discoveries; }
    void clientSideAttributeUpdated(NvComputer* computer) { emit computerStateChanged(computer); }
signals:
    void computerStateChanged(NvComputer*);
    void pairingCompleted(NvComputer*, QString);
};
