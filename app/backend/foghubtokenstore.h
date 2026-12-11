#pragma once

#include <QByteArray>

class FogHubTokenStore
{
public:
    static QByteArray load();
    static void save(const QByteArray& token);
    static void clear();

private:
    FogHubTokenStore() = delete;
};
