#include "foghubtokenstore.h"
#include <QCoreApplication>
#include <QDebug>
#include <QProcess>
#include <QSettings>
#include <QTemporaryDir>

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName("FogHubTests");
    app.setApplicationName("Keychain");
    const auto args = app.arguments();
    if (args.size() == 3) {
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, args.at(1));
        const auto step = args.at(2);
        if (step == "save") FogHubTokenStore::save("test-first");
        else if (step == "restore") return FogHubTokenStore::load() != "test-first";
        else if (step == "replace") FogHubTokenStore::save("test-second");
        else if (step == "updated") return FogHubTokenStore::load() != "test-second";
        else if (step == "logout") FogHubTokenStore::clear();
        else if (step == "empty") return !FogHubTokenStore::load().isEmpty();
        else if (step == "deleted") {
            // Confirm the item itself is gone, even if restoration is re-enabled.
            QSettings().setValue("foghub/restoreKeychainSession", true);
            return !FogHubTokenStore::load().isEmpty();
        }
        else return 2;
        return 0;
    }

    QTemporaryDir profile;
    if (!profile.isValid()) return 1;
    const auto run = [&](const QString& step) {
        return QProcess::execute(app.applicationFilePath(), {profile.path(), step});
    };
    for (const auto* step : {"empty", "save", "restore", "replace", "updated", "logout", "empty", "deleted"}) {
        if (run(step) != 0) {
            qCritical() << "Keychain test failed at" << step;
            run("logout");
            return 1;
        }
    }
    return 0;
}
