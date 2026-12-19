#pragma once

#include <QCoreApplication>
#include <QImage>
#include <QRect>
#include "SDL_compat.h"

// The Qt event loop is suspended while SDL owns the display.
class FogHubMenu
{
    Q_DECLARE_TR_FUNCTIONS(FogHubMenu)
public:
    enum Action { Ignore, Consume, Cancel, Apply };
    ~FogHubMenu();
    bool open(SDL_Window* window, int bitrate, int limit);
    void close();
    bool visible() const { return m_Popup != nullptr; }
    int value() const { return m_Value; }
    Action handle(const SDL_Event& event);
    bool freeze();
    void progress(bool restoring);
    void restored();

private:
    void draw();
    QImage render();
    friend class MenuTest;
    bool present(const QImage& image);
    void slide(int x);
    void step(int direction);

    void* m_Popup = nullptr;
    void* m_Owner = nullptr;
    QSize m_Size;
    QImage m_Frame;
    QRect m_Slider, m_Minus, m_Plus, m_Cancel, m_Apply, m_Close;
    QPoint m_Hover{-1, -1};
    int m_Value = 0, m_Limit = 0;
    bool m_Dragging = false;
    bool m_CancelSelected = false;
    bool m_Restored = false;
};
