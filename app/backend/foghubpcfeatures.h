#pragma once

#include <QJsonObject>
#include <QVariantMap>

// Keep the authenticated views consistent with FogHubApi.pc(). Missing quote
// fields must not overwrite more complete information from the PC library.
inline QVariantMap fogHubPcFeatures(const QJsonObject& pc)
{
    QVariantMap info;
    const auto resolution = pc.value("resolution_text").toString().trimmed();
    if (!resolution.isEmpty()) info.insert("resolution", resolution);
    if (pc.value("virtual_display").isBool()) info.insert("virtualDisplay", pc.value("virtual_display").toBool());
    if (pc.value("microphone").isBool() && pc.value("streaming_microphone").isBool())
        info.insert("microphone", pc.value("microphone").toBool() && pc.value("streaming_microphone").toBool());
    const auto enabled = pc.value("booking").toObject().value("enabled");
    if (enabled.isBool()) info.insert("bookingEnabled", enabled.toBool());
    if (pc.value("free_install").isBool()) info.insert("freeInstall", pc.value("free_install").toBool());
    if (pc.value("ram").toInt() > 0) info.insert("ram", pc.value("ram").toInt());
    return info;
}
