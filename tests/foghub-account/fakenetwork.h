#pragma once

#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>

namespace FogHubTest {
class Reply : public QNetworkReply {
public:
    Reply(const QNetworkRequest& request, QObject* parent) : QNetworkReply(parent) {
        setRequest(request);
        setUrl(request.url());
        open(ReadOnly);
    }

    void finish(int status, QJsonObject body = {}) {
        finishJson(status, QJsonDocument(body));
    }
    void finishJson(int status, const QJsonDocument& document) {
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, status);
        content = document.toJson(QJsonDocument::Compact);
        setFinished(true);
        emit finished();
    }
    void abort() override {
        setError(OperationCanceledError, QStringLiteral("cancelled"));
        finish(0);
    }
    qint64 bytesAvailable() const override {
        return content.size() + QNetworkReply::bytesAvailable();
    }
protected:
    qint64 readData(char* data, qint64 maxSize) override {
        const qint64 count = qMin<qint64>(maxSize, content.size());
        if (!count) return -1;
        memcpy(data, content.constData(), size_t(count));
        content.remove(0, int(count));
        return count;
    }
private:
    QByteArray content;
};

class Network : public QNetworkAccessManager {
public:
    Reply* latest = nullptr;
    QJsonObject sent;
    Operation method;
protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& request, QIODevice* body) override {
        method = op;
        sent = body ? QJsonDocument::fromJson(body->readAll()).object() : QJsonObject();
        latest = new Reply(request, this);
        return latest;
    }
};
}
