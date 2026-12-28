#pragma once
#include <QQuickWindow>
#include <QGuiApplication>
#include <QCryptographicHash>
#include <QPointer>
#include <QCloseEvent>
#include <QTimer>
#include <QDir>
#include <windows.h>
#include <shellapi.h>

// A separate top-level HWND survives Qt hiding or recreating the main window.
class Tray final:public QObject {
    QPointer<QQuickWindow> window;
    NOTIFYICONDATAW icon{};
    UINT taskbarCreated=RegisterWindowMessageW(L"TaskbarCreated");
    static constexpr UINT notifyEvent=WM_APP+47,restoreEvent=WM_APP+48;
    bool installed=false;
    Qt::WindowState previous=Qt::WindowNoState;
    void install(){
        if(!icon.hWnd||!icon.hIcon)return;
        icon.uFlags=NIF_ICON|NIF_TIP|NIF_MESSAGE;
        installed=Shell_NotifyIconW(NIM_ADD,&icon)||Shell_NotifyIconW(NIM_MODIFY,&icon);
        if(!installed&&window&&!window->isVisible())restore();
    }
    void restore(){
        if(!window)return;
        if(!window->isVisible()||window->windowState()==Qt::WindowMinimized){
            window->setWindowState(previous);
            window->show();
        }
        window->raise();window->requestActivate();
        SetForegroundWindow(HWND(window->winId()));
    }
    void menu(){
        HMENU popup=CreatePopupMenu();
        if(!popup)return;
        AppendMenuW(popup,MF_STRING,1,L"Открыть Remote");
        AppendMenuW(popup,MF_SEPARATOR,0,nullptr);
        AppendMenuW(popup,MF_STRING,2,L"Выйти");
        SetMenuDefaultItem(popup,1,FALSE);
        POINT pos{};GetCursorPos(&pos);
        SetForegroundWindow(icon.hWnd);
        int cmd=TrackPopupMenu(popup,TPM_RETURNCMD|TPM_RIGHTBUTTON|TPM_BOTTOMALIGN,pos.x,pos.y,0,icon.hWnd,nullptr);
        DestroyMenu(popup);
        PostMessageW(icon.hWnd,WM_NULL,0,0);
        if(cmd)PostMessageW(icon.hWnd,WM_COMMAND,cmd,0);
    }
    static LRESULT CALLBACK handler(HWND hwnd,UINT message,WPARAM wp,LPARAM lp){
        auto self=reinterpret_cast<Tray*>(GetWindowLongPtrW(hwnd,GWLP_USERDATA));
        if(self){
            if(message==self->taskbarCreated&&message){self->install();return 0;}
            if(message==restoreEvent){self->restore();return 0;}
            if(message==notifyEvent){
                if(lp==WM_LBUTTONUP||lp==NIN_BALLOONUSERCLICK||lp==NIN_KEYSELECT)self->restore();
                if(lp==WM_RBUTTONUP)self->menu();
                return 0;
            }
            if(message==WM_COMMAND){
                if(LOWORD(wp)==1)self->restore();
                if(LOWORD(wp)==2)QCoreApplication::exit(0);
                return 0;
            }
        }
        return DefWindowProcW(hwnd,message,wp,lp);
    }
    bool eventFilter(QObject *obj,QEvent *event)override{
        if(obj==window&&event->type()==QEvent::Close&&installed&&!qGuiApp->isSavingSession()){
            if(window->windowState()!=Qt::WindowMinimized)previous=window->windowState();
            event->ignore();window->hide();return true;
        }
        return false;
    }
public:
    bool initialize(){
        const auto dir=QCoreApplication::applicationDirPath().toLower().toUtf8();
        const auto name=(QStringLiteral("Remote.Tray.")+QString::fromLatin1(QCryptographicHash::hash(dir,QCryptographicHash::Sha256).toHex())).toStdWString();
        if(auto existing=FindWindowW(name.c_str(),nullptr)){
            DWORD pid=0;GetWindowThreadProcessId(existing,&pid);AllowSetForegroundWindow(pid);
            PostMessageW(existing,restoreEvent,0,0);return false;
        }
        WNDCLASSW cls{};cls.hInstance=GetModuleHandleW(nullptr);cls.lpfnWndProc=handler;cls.lpszClassName=name.c_str();
        if(!RegisterClassW(&cls))return true;
        icon.cbSize=sizeof(icon);icon.uID=1;icon.uCallbackMessage=notifyEvent;
        icon.hWnd=CreateWindowExW(WS_EX_TOOLWINDOW,cls.lpszClassName,L"Remote.Tray",WS_POPUP,0,0,0,0,nullptr,nullptr,cls.hInstance,nullptr);
        if(icon.hWnd)SetWindowLongPtrW(icon.hWnd,GWLP_USERDATA,LONG_PTR(this));
        icon.hIcon=HICON(LoadImageW(cls.hInstance,MAKEINTRESOURCEW(1),IMAGE_ICON,GetSystemMetrics(SM_CXSMICON),GetSystemMetrics(SM_CYSMICON),LR_DEFAULTCOLOR));
        wcscpy_s(icon.szTip,L"Remote");
        return true;
    }
    void attach(QQuickWindow *main){
        window=main;
        if(window){window->installEventFilter(this);install();}
    }
    void notify(QString title,QString body){
        if(!installed)return;
        icon.uFlags=NIF_INFO;icon.dwInfoFlags=NIIF_INFO;
        wcscpy_s(icon.szInfoTitle,title.left(60).toStdWString().c_str());
        wcscpy_s(icon.szInfo,body.left(240).toStdWString().c_str());
        Shell_NotifyIconW(NIM_MODIFY,&icon);
    }
    ~Tray(){
        if(installed)Shell_NotifyIconW(NIM_DELETE,&icon);
        if(icon.hWnd)DestroyWindow(icon.hWnd);
        if(icon.hIcon)DestroyIcon(icon.hIcon);
    }
};
