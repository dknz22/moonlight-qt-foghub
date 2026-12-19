#include <QtTest>
#include <qt_windows.h>
#include "streaming/foghubmenu.h"

class MenuTest : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase()
    {
        SDL_SetMainReady();
        QVERIFY(SDL_Init(SDL_INIT_VIDEO) == 0);
    }

    void cleanupTestCase() { SDL_Quit(); }

    void closedIdle()
    {
        auto window = SDL_CreateWindow("Idle test", 0, 0, 640, 480, SDL_WINDOW_HIDDEN);
        QVERIFY(window);
        FogHubMenu menu;
        QVERIFY(menu.open(window, 20000, 150000));
        QVERIFY(menu.freeze());
        menu.close();

        // Observe the isolated test process, without a streaming host or UI event pump.
        auto cpuTime = [] {
            FILETIME created, exited, kernel, user;
            if (!GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user)) return qint64(-1);
            return (qint64(kernel.dwHighDateTime) << 32) + kernel.dwLowDateTime +
                   (qint64(user.dwHighDateTime) << 32) + user.dwLowDateTime;
        };
        auto before = cpuTime();
        QVERIFY(before >= 0);
        QTest::qSleep(3000);
        auto after = cpuTime();
        QVERIFY(after >= before);
        qInfo() << "Closed overlay, 3 s idle, test process CPU time (ms):" << (after-before)/10000.;
        QVERIFY(!menu.visible());
        QVERIFY(menu.m_Frame.isNull());
        SDL_DestroyWindow(window);
    }

    void controls_data()
    {
        QTest::addColumn<QSize>("size");
        QTest::newRow("fullhd") << QSize(1920, 1080);
        QTest::newRow("normal") << QSize(1280, 720);
        QTest::newRow("compact") << QSize(640, 480);
    }

    void controls()
    {
        QFETCH(QSize, size);
        auto window = SDL_CreateWindow("FogHub menu test", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                                       size.width(), size.height(), SDL_WINDOW_HIDDEN);
        QVERIFY(window);
        FogHubMenu menu;
        QVERIFY(menu.open(window, 35000, 150000));
        SDL_Event event{};
        event.type = SDL_KEYDOWN;
        event.key.keysym.sym = SDLK_RIGHT;
        QCOMPARE(menu.handle(event), FogHubMenu::Consume);
        QCOMPARE(menu.value(), 40000);
        event.key.keysym.sym = SDLK_RETURN;
        QCOMPARE(menu.handle(event), FogHubMenu::Apply);
        event.key.keysym.sym = SDLK_TAB;
        menu.handle(event);
        event.key.keysym.sym = SDLK_RETURN;
        QCOMPARE(menu.handle(event), FogHubMenu::Cancel);
        event.type = SDL_MOUSEBUTTONDOWN;
        event.button.button = SDL_BUTTON_LEFT;
        auto click = [&](QRect rect) {
            event.button.x = rect.center().x();
            event.button.y = rect.center().y();
            return menu.handle(event);
        };
        QCOMPARE(click(menu.m_Close), FogHubMenu::Cancel);
        QCOMPARE(click(menu.m_Plus), FogHubMenu::Consume);
        QCOMPARE(menu.value(), 45000);
        for (int i = 0; i < 5; ++i) QCOMPARE(click(menu.m_Minus), FogHubMenu::Consume);
        QCOMPARE(menu.value(), 20000);
        QVERIFY(menu.m_Slider.width() > 0);
        QVERIFY(!menu.m_Slider.intersects(menu.m_Minus));
        QCOMPARE(click(menu.m_Apply), FogHubMenu::Apply);
        QCOMPARE(click(menu.m_Cancel), FogHubMenu::Cancel);
        if (qEnvironmentVariableIsSet("FOGHUB_MENU_PREVIEW")) {
            QTranslator ru;
            QVERIFY(ru.load(qEnvironmentVariable("FOGHUB_MENU_PREVIEW")));
            QCoreApplication::installTranslator(&ru);
            QVERIFY(menu.render().save(QStringLiteral("menu-%1.png").arg(size.width())));
            QCoreApplication::removeTranslator(&ru);
        }
        event.button.x = menu.m_Slider.center().x();
        event.button.y = menu.m_Slider.center().y();
        menu.handle(event);
        QVERIFY(menu.value() >= 74500 && menu.value() <= 76000);
        event.type = SDL_MOUSEMOTION;
        event.motion.x = -1;
        menu.handle(event);
        QCOMPARE(menu.value(), 500);
        event.motion.x = size.width();
        menu.handle(event);
        QCOMPARE(menu.value(), 150000);
        QVERIFY(menu.freeze());
        menu.progress(true);
        menu.restored();
        QVERIFY(menu.visible());
        HWND popup = static_cast<HWND>(menu.m_Popup);
        menu.close();
        QVERIFY(!menu.visible());
        QVERIFY(!IsWindow(popup));
        QVERIFY(menu.m_Frame.isNull());
        QVERIFY(!menu.m_Owner);
        QCOMPARE(menu.handle(event), FogHubMenu::Ignore);
        menu.progress(false);
        QVERIFY(!menu.visible());
        const auto process = GetCurrentProcess();
        const auto gdi = GetGuiResources(process, GR_GDIOBJECTS);
        const auto user = GetGuiResources(process, GR_USEROBJECTS);
        for (int i = 0; i < 10; ++i) {
            QVERIFY(menu.open(window, 20000, 150000));
            QVERIFY(menu.m_Frame.isNull());
            menu.close();
        }
        QCOMPARE(GetGuiResources(process, GR_GDIOBJECTS), gdi);
        QCOMPARE(GetGuiResources(process, GR_USEROBJECTS), user);
        SDL_DestroyWindow(window);
    }
};
QTEST_MAIN(MenuTest)
#include "tst_menu.moc"
