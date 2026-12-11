#include "foghubaccessform.h"
#include "fakenetwork.h"
#include "foghubtokenstore.h"
#include <QJsonArray>
#include <QtTest>

namespace {
QByteArray storedToken;
struct Fixture {
    FogHubTest::Network net;
    FogHubAccount account{nullptr, &net};
    FogHubAccessForm form;
    Fixture() { form.setAccount(&account); }
    void submit() { form.registerUser("  fixture  ", " 123456 ", true, "", "", true); }
};
QJsonObject success() {
    return {{"result","success"},{"token","test-bearer"},{"token_type","Bearer"},
            {"user",QJsonObject{{"id",1},{"balance",20},{"login","fixture"}}}};
}
}
QByteArray FogHubTokenStore::load() { return storedToken; }
void FogHubTokenStore::save(const QByteArray& value) { storedToken = value; }
void FogHubTokenStore::clear() { storedToken.clear(); }
class AccessTest : public QObject {
    Q_OBJECT
private slots:
    void init() { storedToken.clear(); }
    void registrationUsesPublicFormAndAccountValidation() {
        Fixture f;
        f.submit();
        QCOMPARE(f.net.method, QNetworkAccessManager::PostOperation);
        QCOMPARE(f.net.latest->url().toString(), "https://foghub.ru/gamer/user/register");
        QVERIFY(!f.net.latest->request().hasRawHeader("Authorization"));
        QCOMPARE(f.net.sent, QJsonObject({{"login","fixture"},{"password"," 123456 "},{"align",true},{"only_fh",true}}));
        auto* post = f.net.latest;
        f.submit();
        QCOMPARE(post, f.net.latest);
        post->finish(201, success());
        QCOMPARE(f.account.state(), "signedIn");
        QCOMPARE(f.account.balanceKopecks(), 20);
        QCOMPARE(storedToken, "test-bearer");
        QCOMPARE(f.form.state(), "authenticated");
    }
    void optionalRegistrationDataAndChallengeOrNoSession() {
        Fixture f;
        f.form.registerUser("fixture","password",true,"  code  "," -3 ",false);
        QCOMPARE(f.net.sent["region"].toInt(), -3);
        QCOMPARE(f.net.sent["referral"].toString(), "  code  ");
        QCOMPARE(f.net.sent["only_fh"].toBool(true), false);
        f.net.latest->finish(201, {{"result","success"},{"registered",true}});
        QCOMPARE(f.form.state(), "registered");
        QCOMPARE(f.account.state(), "signedOut");
        QVERIFY(storedToken.isEmpty());
        f.form.reset();
        f.submit();
        f.net.latest->finish(200, {{"result","2fa_required"},{"two_factor_token","challenge"}});
        QCOMPARE(f.form.state(), "challenge");
        QCOMPARE(f.account.state(), "codeRequired");
        QVERIFY(storedToken.isEmpty());
        f.account.confirmCode("123456");
        QCOMPARE(f.net.sent.value("two_factor_token").toString(), "challenge");
    }
    void requiredFieldsAndCodePointLimits() {
        Fixture f;
        f.form.registerUser(" ","password",false,"","",true);
        QCOMPARE(f.form.errorField(), "login");
        f.form.registerUser("name","short",false,"","",true);
        QCOMPARE(f.form.errorField(), "password");
        const QString pass = QString::fromUtf8("\xf0\x9f\x8e\xae").repeated(20);
        f.form.registerUser("name",pass,false,"","",true);
        QCOMPARE(f.form.errorField(), "align");
        f.form.registerUser("name",pass,true,"","1.5",true);
        QCOMPARE(f.form.errorField(), "region");
        QVERIFY(!f.net.latest);
        f.form.registerUser("name",pass,true,"","2147483648",true);
        QCOMPARE(f.net.sent.value("password").toString(), pass);
        QCOMPARE(f.net.sent.value("region").toVariant().toLongLong(), 2147483648LL);
    }
    void recoveryAndResetExtractOnlyToken() {
        Fixture f;
        f.form.requestLink(" sample ");
        QCOMPARE(f.net.latest->url().path(), "/gamer/user/restore");
        QCOMPARE(f.net.sent,QJsonObject({{"login","sample"}}));
        f.net.latest->finish(200, {{"result","success"}});
        QCOMPARE(f.form.state(), "linkSent");
        f.form.reset();
        f.form.changePassword("https://example.test/reset?other=value#token=wrong","password");
        QCOMPARE(f.form.errorField(), "token");
        f.form.changePassword("https://example.test/reset?token=AB%2B%2F%3D&other=value#frag"," password ");
        QCOMPARE(f.net.latest->url().toString(), "https://foghub.ru/gamer/user/change-password");
        QCOMPARE(f.net.sent, QJsonObject({{"token","AB+/="},{"password"," password "}}));
        QVERIFY(!f.net.latest->request().hasRawHeader("Authorization"));
        f.net.latest->finish(200, {{"result","success"}});
        QCOMPARE(f.form.state(), "passwordChanged");
        QCOMPARE(f.account.state(), "signedOut");
    }
    void lateOrAmbiguousResponsesCannotChangeIdentityOrResubmit() {
        Fixture f;
        f.submit();
        auto* late = f.net.latest;
        f.form.reset();
        late->finish(201,success());
        QCOMPARE(f.account.state(), "signedOut");
        f.submit();
        f.net.latest->finish(503);
        QCOMPARE(f.form.state(), "uncertain");
        auto* stopped = f.net.latest;
        f.submit();
        QCOMPARE(f.net.latest, stopped);
        f.form.reset();
        f.submit();
        late = f.net.latest;
        f.account.login("other","password");
        late->finish(201,success());
        QCOMPARE(f.account.state(), "signedOut");
        QVERIFY(storedToken.isEmpty());
    }
    void serverValidationAndMalformedBearer() {
        Fixture f;
        f.submit();
        f.net.latest->finishJson(422,QJsonDocument(QJsonArray{QJsonObject{{"field","login"},{"message","invalid"}}}));
        QCOMPARE(f.form.errorField(), "login");
        QCOMPARE(f.form.error(), "validation");
        f.submit();
        auto bad = success();
        bad["token"] = "bad bearer";
        f.net.latest->finish(201,bad);
        QCOMPARE(f.form.state(), "uncertain");
        QCOMPARE(f.account.state(), "signedOut");
        QVERIFY(storedToken.isEmpty());
    }
    void registrationNeedsExplicitConfirmationWhenNoSessionReturned() {
        Fixture f;
        for (const auto& reply : {QJsonObject{{"result","success"}},
                                  QJsonObject{{"result","success"},{"registered",false}},
                                  QJsonObject{{"result","success"},{"registered",true},{"token","bad token"}}}) {
            f.form.reset();
            f.submit();
            f.net.latest->finish(201, reply);
            QCOMPARE(f.form.state(), "uncertain");
            QCOMPARE(f.account.state(), "signedOut");
            QVERIFY(storedToken.isEmpty());
        }
    }
};
QTEST_GUILESS_MAIN(AccessTest)
#include "tst_foghubaccess.moc"
