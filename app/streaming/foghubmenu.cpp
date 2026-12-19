#include "foghubmenu.h"
#include <QPainter>
#include <QLocale>
#include <SDL_syswm.h>

namespace {
const QColor mint("#83EACE"), paper("#1B1D22"), card("#282B31"), muted("#BCBEC5");
void label(QPainter& p, QRect rect, const QString& text, int size, QColor color,
           int alignment = Qt::AlignCenter)
{
    QFont font(QStringLiteral("Segoe UI"));
    font.setPixelSize(size);
    font.setWeight(QFont::DemiBold);
    p.setFont(font);
    p.setPen(color);
    p.drawText(rect, alignment, text);
}
}

FogHubMenu::~FogHubMenu()
{
    close();
}

bool FogHubMenu::open(SDL_Window* window, int bitrate, int limit)
{
    SDL_SysWMinfo info{};
    SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(window, &info)) return false;
    HWND owner = info.info.win.window;
    RECT rect{};
    if (!GetClientRect(owner, &rect) || !rect.right || !rect.bottom) return false;
    m_Size = QSize(rect.right, rect.bottom);
    m_Owner = owner;
    // Keep focus and all input on the existing SDL window, including in borderless mode.
    m_Popup = CreateWindowExW(WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW,
                              L"STATIC", L"", WS_POPUP, 0, 0, 0, 0, owner, nullptr, nullptr, nullptr);
    if (!m_Popup) return false;
    m_Value = bitrate;
    m_Hover = {-1, -1};
    m_Limit = limit;
    m_Dragging = m_CancelSelected = m_Restored = false;
    draw();
    return visible();
}

void FogHubMenu::close()
{
    if (m_Popup) DestroyWindow(static_cast<HWND>(m_Popup));
    m_Popup = m_Owner = nullptr;
    m_Frame = {};
    m_Dragging = false;
}

bool FogHubMenu::present(const QImage& image)
{
    if (!m_Popup || image.isNull()) return false;
    POINT pos{}, origin{};
    if (!ClientToScreen(static_cast<HWND>(m_Owner), &pos)) return false;
    SIZE size{image.width(), image.height()};
    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = size.cx;
    bmi.bmiHeader.biHeight = -size.cy;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    void* bits = nullptr;
    HDC dc = CreateCompatibleDC(nullptr);
    if (!dc) return false;
    HBITMAP bitmap = CreateDIBSection(dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
    bool ok = false;
    if (bitmap) {
        memcpy(bits, image.constBits(), size_t(image.bytesPerLine()) * image.height());
        auto previous = SelectObject(dc, bitmap);
        BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
        HWND popup = static_cast<HWND>(m_Popup);
        ok = UpdateLayeredWindow(popup, nullptr, &pos, &size, dc, &origin, 0, &blend, ULW_ALPHA);
        if (ok) ShowWindow(popup, SW_SHOWNOACTIVATE);
        SelectObject(dc, previous);
        DeleteObject(bitmap);
    }
    DeleteDC(dc);
    return ok;
}

void FogHubMenu::draw()
{
    if (!present(render())) close();
}

QImage FogHubMenu::render()
{
    QImage image(m_Size, QImage::Format_ARGB32_Premultiplied);
    image.fill(QColor(4, 8, 12, 118));
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing);
    const int w = image.width(), h = image.height();
    const double scale = qMin(w / 1500., h / 810.);
    auto px = [scale](double n) { return qMax(1, qRound(n * scale)); };
    const bool narrow = w < 940 || w < h;
    const int left = w/16, top = h/9, right = w-left, bottom = h-top;
    const int split = left + (right-left)/5;
    const int x = split + px(31), end = right-px(31);
    const int header = top+px(52);
    const QColor edge("#3C444E"), over("#353D47"), dim("#CFD5DB");
    const int align = Qt::AlignVCenter | Qt::AlignLeft;
    auto panel = [&](QRect rect, QColor fill, int radius, QColor stroke = Qt::transparent) {
        p.setPen(QPen(stroke, qMax(1., scale)));
        p.setBrush(fill);
        p.drawRoundedRect(rect, px(radius), px(radius));
    };
    panel({left, top, right-left, bottom-top}, QColor(19, 23, 29, 249), 21, QColor("#303741"));
    p.setPen(QPen(edge, px(1)));
    p.drawLine(split, top, split, bottom);
    panel({left+px(20), header-px(29), split-left-px(40), px(58)}, QColor("#183B3D"), 12);
    panel({left+px(35), header-px(12), px(6), px(24)}, mint, 3);
    label(p, {left+px(55), header-px(24), split-left-px(78), px(48)},
          tr("Connection"), px(20), Qt::white, align);
    label(p, {x, header-px(32), end-x-px(120), px(64)},
          tr("Stream settings"), px(39), Qt::white, align);
    m_Close = {end-px(109), header-px(22), px(109), px(44)};
    if (m_Close.contains(m_Hover)) panel(m_Close, over, 8);
    label(p, m_Close, QStringLiteral("Alt + M"), px(23), dim);

    const int row = top+px(123), cy = row+px(38);
    const int track = narrow ? cy+px(60) : cy;
    const int padding = px(23);
    panel({x, row, end-x, px(narrow ? 134 : 76)}, QColor(27, 31, 38, 228), 14, QColor("#505963"));
    label(p, {x+padding, cy-px(24), px(190), px(48)}, tr("Video bitrate"), px(narrow ? 27 : 21), Qt::white, align);
    const int side = px(narrow ? 52 : 42);
    m_Plus = {end-padding-side, cy-side/2, side, side};
    m_Minus = m_Plus.translated(-side-px(10), 0);
    for (const QRect& rect : {m_Minus, m_Plus}) {
        panel(rect, rect.contains(m_Hover) ? over : QColor("#141920"), 10, QColor("#505963"));
        QPoint c = rect.center();
        p.setPen(QPen(rect.contains(m_Hover) ? mint : QColor(Qt::white), px(2.3), Qt::SolidLine, Qt::RoundCap));
        p.drawLine(c-QPoint(px(8),0), c+QPoint(px(8),0));
        if (rect == m_Plus) p.drawLine(c-QPoint(0,px(8)), c+QPoint(0,px(8)));
    }
    const int valueWidth = px(narrow ? 194 : 151);
    QRect value(m_Minus.left()-px(24)-valueWidth, cy-side/2, valueWidth, side);
    panel(value, QColor("#171C23"), 10, edge);
    const auto number = QLocale().toString(m_Value/1000., 'f', m_Value%1000 ? 1 : 0);
    label(p, value, tr("%1 Mbps").arg(number), px(narrow ? 26 : 19), Qt::white);

    const int a = x+px(narrow ? 36 : 232);
    const int b = narrow ? end-px(36) : value.left()-px(34);
    m_Slider = {a, track-px(24), b-a+1, px(49)};
    const int cx = a+qRound(double(m_Value-500)*(b-a)/(m_Limit-500));
    p.setPen(QPen(QColor("#69717C"), px(7), Qt::SolidLine, Qt::RoundCap));
    p.drawLine(a, track, b, track);
    p.setPen(QPen(mint, px(7), Qt::SolidLine, Qt::RoundCap));
    p.drawLine(a, track, cx, track);
    p.setPen(Qt::NoPen);
    if (m_Dragging) {
        p.setBrush(QColor(131,234,206,65));
        p.drawEllipse(QPoint(cx,track), px(18), px(18));
    }
    p.setBrush(mint);
    p.drawEllipse(QPoint(cx,track), px(11), px(11));

    const int foot = bottom-px(54);
    const int buttonHeight = px(narrow ? 58 : 42);
    m_Apply = {end-px(172), foot-buttonHeight/2, px(172), buttonHeight};
    m_Cancel = {m_Apply.left()-px(180), m_Apply.top(), px(157), buttonHeight};
    auto button = [&](QRect rect, const QString& text, bool active) {
        const bool hover = rect.contains(m_Hover);
        panel(rect, active ? (hover ? mint.lighter(110) : mint) : (hover ? over : card),
              11, active ? mint : edge);
        label(p, rect, text, px(narrow ? 26 : 19), active ? paper : QColor(Qt::white));
    };
    button(m_Cancel, tr("Cancel"), m_CancelSelected);
    button(m_Apply, tr("Apply"), !m_CancelSelected);
    label(p, {x, foot-px(41), m_Cancel.left()-x-px(18), px(82)},
          tr("The game keeps running during the brief pause."), px(narrow ? 23 : 17),
          dim, align | Qt::TextWordWrap);
    p.end();
    return image;
}

void FogHubMenu::slide(int x)
{
    const double t = double(x - m_Slider.left()) / qMax(1, m_Slider.width()-1);
    const int value = qBound(500, 500 + qRound(t * (m_Limit-500) / 500.) * 500, m_Limit);
    if (value == m_Value && !m_CancelSelected) return;
    m_Value = value;
    m_CancelSelected = false;
    draw();
}

void FogHubMenu::step(int direction)
{
    m_Value = qBound(500, m_Value + direction * 5000, m_Limit);
    m_CancelSelected = false;
    draw();
}

FogHubMenu::Action FogHubMenu::handle(const SDL_Event& e)
{
    if (!visible()) return Ignore;
    switch (e.type) {
    case SDL_KEYDOWN:
        switch (e.key.keysym.sym) {
        case SDLK_ESCAPE: return Cancel;
        case SDLK_RETURN: case SDLK_KP_ENTER: return m_CancelSelected ? Cancel : Apply;
        case SDLK_LEFT: step(-1); break;
        case SDLK_RIGHT: step(1); break;
        case SDLK_TAB: m_CancelSelected = !m_CancelSelected; draw(); break;
        }
        break;
    case SDL_MOUSEBUTTONDOWN:
        if (e.button.button == SDL_BUTTON_LEFT) {
            QPoint pos(e.button.x, e.button.y);
            if (m_Cancel.contains(pos) || m_Close.contains(pos)) return Cancel;
            if (m_Apply.contains(pos)) return Apply;
            if (m_Plus.contains(pos)) step(1);
            if (m_Minus.contains(pos)) step(-1);
            if (m_Slider.contains(pos)) {
                m_Dragging = true;
                slide(pos.x());
            }
        }
        break;
    case SDL_MOUSEBUTTONUP:
        if (m_Dragging) {
            m_Dragging = false;
            draw();
        }
        break;
    case SDL_MOUSEMOTION: {
        const QPoint pos(e.motion.x, e.motion.y);
        auto changed = [&](const QRect& r) { return r.contains(pos) != r.contains(m_Hover); };
        bool redraw = changed(m_Cancel) || changed(m_Apply) || changed(m_Minus) || changed(m_Plus) || changed(m_Close);
        m_Hover = pos;
        if (m_Dragging) slide(pos.x());
        else if (redraw) draw();
        break;
    }
    case SDL_MOUSEWHEEL: if (e.wheel.y) step(e.wheel.y > 0 ? 1 : -1); break;
    case SDL_KEYUP: case SDL_FINGERUP: case SDL_FINGERDOWN: case SDL_FINGERMOTION: break;
    default: return Ignore;
    }
    return Consume;
}

bool FogHubMenu::freeze()
{
    // Copy only the client area. SRCCOPY excludes the layered settings window.
    HWND owner = static_cast<HWND>(m_Owner);
    HDC dc = GetDC(owner);
    if (!dc) return false;
    HDC target = CreateCompatibleDC(dc);
    HBITMAP bitmap = CreateCompatibleBitmap(dc, m_Size.width(), m_Size.height());
    if (target && bitmap) {
        auto old = SelectObject(target, bitmap);
        bool copied = BitBlt(target, 0, 0, m_Size.width(), m_Size.height(), dc, 0, 0, SRCCOPY);
        SelectObject(target, old);
        if (copied) m_Frame = QImage::fromHBITMAP(bitmap).convertToFormat(QImage::Format_RGB32);
    }
    if (bitmap) DeleteObject(bitmap);
    if (target) DeleteDC(target);
    ReleaseDC(owner, dc);
    if (m_Frame.isNull()) {
        SDL_LogWarn(SDL_LOG_CATEGORY_APPLICATION, "Could not capture video window for bitrate change");
        return false;
    }
    progress(false);
    return visible();
}

void FogHubMenu::progress(bool restoring)
{
    if (!visible() || m_Frame.isNull()) return;
    QImage image = m_Frame.copy();
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing);
    int u = qMax(1, qMin(image.width()/66, image.height()/48));
    QRect box(0, 0, 22*u, 4*u);
    box.moveCenter(image.rect().center());
    p.setPen(Qt::NoPen);
    p.setBrush(paper);
    p.drawRoundedRect(box, u/2, u/2);
    p.setPen(QPen(mint, u*0.2, Qt::SolidLine, Qt::RoundCap));
    p.drawArc(QRect(box.left()+u, box.top()+u, 2*u, 2*u), -int(SDL_GetTicks()%1000)*576/100, 4300);
    label(p, box.adjusted(3*u,0,0,0), m_Restored ? tr("Previous bitrate restored") :
          restoring ? tr("Restoring bitrate…") : tr("Applying settings…"), u, Qt::white);
    p.end();
    if (!present(image)) close();
}

void FogHubMenu::restored()
{
    m_Restored = true;
    progress(true);
}
