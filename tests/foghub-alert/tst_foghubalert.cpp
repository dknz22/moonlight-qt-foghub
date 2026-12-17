#include <QtTest>
#include <QTranslator>
#include "path.h"
#include "streaming/video/overlaymanager.h"

using namespace FogHub;
using namespace Overlay;

QByteArray Path::readDataFile(QString) { return {}; }

class AlertTest : public QObject, public IOverlayRenderer {
    Q_OBJECT
    OverlayManager manager;
    std::atomic<Alert> visible{Alert::Hidden};
    SDL_Renderer* renderer = nullptr;
    SDL_Texture* textures[OverlayMax] = {};
    int uploads = 0;

    void notifyOverlayUpdated(OverlayType type) override
    {
        auto* surface = manager.getUpdatedOverlaySurface(type);
        QVERIFY(surface);
        QVERIFY(surface->format->format == SDL_PIXELFORMAT_ARGB8888);
        if (textures[type]) SDL_DestroyTexture(textures[type]);
        textures[type] = SDL_CreateTextureFromSurface(renderer, surface);
        SDL_FreeSurface(surface);
        QVERIFY(textures[type]);
        SDL_SetTextureScaleMode(textures[type], SDL_ScaleModeLinear);
        ++uploads;
    }

private slots:
    void billing()
    {
        RentalClock clock;
        clock.start(9000, 12000, 15);
        QCOMPARE(clock.remaining(0), 5700LL);
        clock.update(600, 12000);
        QCOMPARE(clock.remaining(600), 5100LL);
        clock.update(960, 11850);
        QCOMPARE(clock.remaining(960), 4740LL);
        clock.update(1020, 11850);
        QCOMPARE(clock.remaining(1020), 4680LL);
        clock.update(1020, 14850);
        QCOMPARE(clock.remaining(1020), 5880LL);
        clock.start(0, 0, 0);
        QCOMPARE(clock.tick(10), Alert::Hidden);
        clock.start(6000, 0, 10);
        QCOMPARE(clock.tick(0), Alert::Hidden);
        QCOMPARE(clock.tick(571), Alert::Critical);
    }

    void transitions()
    {
        RentalClock clock;
        clock.start(6000, 1000, 0);
        QCOMPARE(clock.tick(269), Alert::Hidden);
        QCOMPARE(clock.tick(270), Alert::Warning);
        QCOMPARE(clock.tick(276), Alert::Warning);
        QCOMPARE(clock.tick(277), Alert::Hidden);
        QCOMPARE(clock.tick(540), Alert::Critical);
        clock.update(540, 100);
        QCOMPARE(clock.tick(541), Alert::Critical);
        clock.update(541, 1100);
        QCOMPARE(clock.tick(541), Alert::Hidden);
        QCOMPARE(clock.tick(870), Alert::Warning);
        clock.start(6000, 1000, 0);
        QCOMPARE(clock.tick(580), Alert::Critical);
    }

    void hiddenCost()
    {
        manager.prepareBalanceCards(visible);
        QBENCHMARK {
            for (int i = 0; i < 100000; ++i) {
                if (manager.isOverlayEnabled(BalanceWarning) || manager.isOverlayEnabled(BalanceCritical))
                    QFAIL("unexpected alert");
            }
        }
    }

    void render()
    {
        QTranslator ru;
        const auto output = qEnvironmentVariable("FOGHUB_CAPTURE");
        if (!output.isEmpty()) {
            QVERIFY(ru.load("qml_ru.qm"));
            QCoreApplication::installTranslator(&ru);
        }
        SDL_SetMainReady();
        QVERIFY2(SDL_Init(SDL_INIT_VIDEO) == 0, SDL_GetError());
        SDL_SetHint(SDL_HINT_RENDER_DRIVER, "direct3d11");
        auto* window = SDL_CreateWindow("FogHub test", 0, 0, 1920, 1080, SDL_WINDOW_HIDDEN);
        QVERIFY2(window, SDL_GetError());
        renderer = SDL_CreateRenderer(window, -1, 0);
        QVERIFY2(renderer, SDL_GetError());
        SDL_RendererInfo info;
        SDL_GetRendererInfo(renderer, &info);
        qInfo() << "SDL backend" << info.name;
        manager.prepareBalanceCards(visible);
        for (auto size : {QSize(1920,1080), QSize(480,640)}) {
            manager.setOverlayRenderer(this);
            auto* target = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_TARGET,
                                             size.width(), size.height());
            QVERIFY(target);
            QVERIFY(SDL_SetRenderTarget(renderer, target) == 0);
            const auto r = balanceRect(size.width(), size.height());
            QVERIFY(QRect(QPoint(), size).contains(r));
            const SDL_Rect dst{r.x(), r.y(), r.width(), r.height()};
            for (auto stage : {Alert::Hidden, Alert::Warning, Alert::Critical}) {
                visible = stage;
                for (int y = 0; y < size.height(); ++y) {
                    const int value = 70 * y / size.height();
                    SDL_SetRenderDrawColor(renderer, 91-value, 117-value, 126-value, 255);
                    SDL_RenderDrawLine(renderer, 0, y, size.width()-1, y);
                }
                for (auto type : {BalanceWarning, BalanceCritical}) {
                    if (manager.isOverlayEnabled(type))
                        QCOMPARE(SDL_RenderCopy(renderer, textures[type], nullptr, &dst), 0);
                }
                QImage shot(size, QImage::Format_RGB32);
                QCOMPARE(SDL_RenderReadPixels(renderer, nullptr, SDL_PIXELFORMAT_ARGB8888, shot.bits(), shot.bytesPerLine()), 0);
                QCOMPARE(shot.pixelColor(r.center()) == shot.pixelColor(0, r.center().y()), stage == Alert::Hidden);
                if (!output.isEmpty() && stage != Alert::Hidden) {
                    const auto name = QString("%1/%2-%3.png").arg(output).arg(size.width()).arg(int(stage));
                    QVERIFY(shot.save(name));
                    QVERIFY(shot.copy(r.adjusted(-16,-16,16,16)).save(name + ".crop.png"));
                }
            }
            SDL_SetRenderTarget(renderer, nullptr);
            SDL_DestroyTexture(target);
            manager.setOverlayRenderer(nullptr);
        }
        QCOMPARE(uploads, 4);
        for (auto texture : textures) if (texture) SDL_DestroyTexture(texture);
        SDL_DestroyRenderer(renderer);
        SDL_DestroyWindow(window);
        SDL_QuitSubSystem(SDL_INIT_VIDEO);
    }
};
QTEST_MAIN(AlertTest)
#include "tst_foghubalert.moc"
