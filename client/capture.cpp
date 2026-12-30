#define NOMINMAX
#include <windows.h>
#include <roapi.h>
#include <d3d11.h>
#include <emmintrin.h>
#include <dxgi1_2.h>
#include <QPainter>
#include <dwmapi.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>
#include "capture.h"
#include <QElapsedTimer>

using namespace winrt;
using namespace winrt::Windows::Graphics::Capture;
using namespace winrt::Windows::Graphics::DirectX;
using namespace winrt::Windows::Graphics::DirectX::Direct3D11;

// Both capture APIs return padded rows. The fourth byte of a monitor pixel
// can be undefined. Qt RGB32 requires an opaque high byte, also for previews.
static QImage readBGRA(const D3D11_MAPPED_SUBRESOURCE &mapped,int w,int h){
    if(w<=0||h<=0||!mapped.pData||mapped.RowPitch<UINT(w)*4)return {};
    QImage image(w,h,QImage::Format_RGB32);
    if(image.isNull())return {};
    for(int y=0;y<h;y++){
        auto src=reinterpret_cast<const quint32*>(static_cast<const uchar*>(mapped.pData)+size_t(y)*mapped.RowPitch);
        auto dst=reinterpret_cast<quint32*>(image.scanLine(y));
        const auto opaque=_mm_set1_epi32(-16777216);
        int x=0;
        for(;x+4<=w;x+=4){
            auto px=_mm_loadu_si128(reinterpret_cast<const __m128i*>(src+x));
            _mm_storeu_si128(reinterpret_cast<__m128i*>(dst+x),_mm_or_si128(px,opaque));
        }
        for(;x<w;x++)dst[x]=src[x]|0xff000000u;
    }
    return image;
}

// Desktop Duplication is a fallback only for an explicitly selected monitor.
// Never fall back from a window to the entire desktop.
static bool desktopFrames(HMONITOR monitor,int fps,std::stop_token cancel,
                          const std::function<void(QImage)> &frame){
    com_ptr<IDXGIFactory1> factory;
    if(FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1),factory.put_void())))return false;
    for(UINT a=0;;++a){
        com_ptr<IDXGIAdapter1> adapter;
        if(FAILED(factory->EnumAdapters1(a,adapter.put())))return false;
        for(UINT i=0;;++i){
            com_ptr<IDXGIOutput> out;
            if(FAILED(adapter->EnumOutputs(i,out.put())))break;
            DXGI_OUTPUT_DESC info{};
            if(FAILED(out->GetDesc(&info))||info.Monitor!=monitor)continue;
            if(info.Rotation!=DXGI_MODE_ROTATION_IDENTITY)return false;
            auto output=out.try_as<IDXGIOutput1>();
            com_ptr<ID3D11Device> device;
            com_ptr<ID3D11DeviceContext> context;
            if(!output||FAILED(D3D11CreateDevice(adapter.get(),D3D_DRIVER_TYPE_UNKNOWN,nullptr,0,nullptr,0,
                    D3D11_SDK_VERSION,device.put(),nullptr,context.put())))return false;
            com_ptr<IDXGIOutputDuplication> stream;
            if(FAILED(output->DuplicateOutput(device.get(),stream.put())))return false;
            com_ptr<ID3D11Texture2D> staging;
            winrt::handle wake{CreateWaitableTimerExW(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,TIMER_ALL_ACCESS)};
            QImage last,cursor;
            HCURSOR shape=nullptr;
            QPoint hotspot;
            bool separateCursor=false;
            QElapsedTimer clock;clock.start();
            const auto period=1000000000LL/fps;
            qint64 due=0;
            while(!cancel.stop_requested()){
                const auto wait=due-clock.nsecsElapsed();
                if(wait>0){
                    LARGE_INTEGER delay{};delay.QuadPart=-std::max<qint64>(1,wait/100);
                    if(wake&&SetWaitableTimer(wake.get(),&delay,0,nullptr,nullptr,FALSE))
                        WaitForSingleObject(wake.get(),100);
                    else std::this_thread::sleep_for(std::chrono::nanoseconds(wait));
                    continue;
                }
                DXGI_OUTDUPL_FRAME_INFO state{};
                com_ptr<IDXGIResource> resource;
                auto result=stream->AcquireNextFrame(2,&state,resource.put());
                if(result==DXGI_ERROR_WAIT_TIMEOUT){
                    if(last.isNull()){if(clock.elapsed()>1500)return false;continue;}
                }else{
                    if(FAILED(result))return false;
                    auto src=resource.try_as<ID3D11Texture2D>();
                    if(!src)return false;
                    D3D11_TEXTURE2D_DESC desc{};src->GetDesc(&desc);
                    if(!staging){
                        desc.Usage=D3D11_USAGE_STAGING;desc.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
                        desc.BindFlags=desc.MiscFlags=0;
                        if(FAILED(device->CreateTexture2D(&desc,nullptr,staging.put())))return false;
                    }
                    if(desc.Format!=DXGI_FORMAT_B8G8R8A8_UNORM)return false;
                    if(state.LastMouseUpdateTime.QuadPart)separateCursor=state.PointerPosition.Visible;
                    context->CopyResource(staging.get(),src.get());
                    D3D11_MAPPED_SUBRESOURCE map{};
                    if(FAILED(context->Map(staging.get(),0,D3D11_MAP_READ,0,&map)))return false;
                    last=readBGRA(map,desc.Width,desc.Height);
                    context->Unmap(staging.get(),0);
                    stream->ReleaseFrame();
                }
                QImage image=last;
                CURSORINFO ci{sizeof(ci)};
                if(separateCursor&&GetCursorInfo(&ci)&&(ci.flags&CURSOR_SHOWING)){
                    if(shape!=ci.hCursor){
                        ICONINFO icon{};
                        if(GetIconInfo(ci.hCursor,&icon)){
                            shape=ci.hCursor;hotspot=QPoint(icon.xHotspot,icon.yHotspot);
                            cursor=QImage::fromHICON(shape);
                            if(icon.hbmColor)DeleteObject(icon.hbmColor);
                            if(icon.hbmMask)DeleteObject(icon.hbmMask);
                        }
                    }
                    QPainter paint(&image);
                    paint.drawImage(QPoint(ci.ptScreenPos.x-info.DesktopCoordinates.left,
                                           ci.ptScreenPos.y-info.DesktopCoordinates.top)-hotspot,cursor);
                }
                frame(std::move(image));
                due=std::max<qint64>(due+period,clock.nsecsElapsed()+period/3);
            }
            return true;
        }
    }
}

QVariantList Capture::sources(){
    items.clear();
    EnumDisplayMonitors(nullptr,nullptr,[](HMONITOR display,HDC,LPRECT r,LPARAM ctx)->BOOL{
        auto &items=reinterpret_cast<Capture*>(ctx)->items;
        items.push_back({display,true,QString("Экран %1   ·   %2 × %3").arg(items.size()+1).arg(r->right-r->left).arg(r->bottom-r->top),0});
        return TRUE;
    },reinterpret_cast<LPARAM>(this));
    EnumWindows([](HWND window,LPARAM ctx)->BOOL{
        DWORD pid=0,cloaked=0;
        GetWindowThreadProcessId(window,&pid);
        if(!IsWindowVisible(window)||IsIconic(window)||(GetWindowLongPtrW(window,GWL_EXSTYLE)&WS_EX_TOOLWINDOW))return TRUE;
        DwmGetWindowAttribute(window,DWMWA_CLOAKED,&cloaked,sizeof cloaked);
        wchar_t title[512]{};
        if(!pid||cloaked||!GetWindowTextW(window,title,512)||pid==GetCurrentProcessId())return TRUE;
        reinterpret_cast<Capture*>(ctx)->items.push_back({window,false,QString::fromWCharArray(title),pid});
        return TRUE;
    },reinterpret_cast<LPARAM>(this));
    QVariantList sources;
    for(const auto &item:items)sources.append(QVariantMap{
        {"screen",item.screen},{"title",item.name},{"index",sources.size()}});
    return sources;
}

// Snapshots are local only. Never substitute desktop pixels for a window.
std::function<QImage()> Capture::preview(int index) const{
    if(index<0||index>=int(items.size()))return {};
    return [target=items[index]]()->QImage{
        RECT r{};
        auto hwnd=static_cast<HWND>(target.id);
        if(target.screen){
            MONITORINFO m{sizeof(m)};
            if(!GetMonitorInfoW(static_cast<HMONITOR>(target.id),&m))return {};
            r=m.rcMonitor;
        }else{
            DWORD pid=0;GetWindowThreadProcessId(hwnd,&pid);
            if(pid!=target.pid||!IsWindowVisible(hwnd)||IsHungAppWindow(hwnd)||!GetWindowRect(hwnd,&r))return {};
        }
        const int w=r.right-r.left,h=r.bottom-r.top;
        if(w<=0||h<=0||qint64(w)*h>35000000)return {};
        const QSize thumbSize=QSize(w,h).scaled(400,224,Qt::KeepAspectRatio);
        const QSize size=target.screen?thumbSize:QSize(w,h);
        HDC desktop=GetDC(nullptr),dc=CreateCompatibleDC(desktop);
        auto bitmap=CreateCompatibleBitmap(desktop,size.width(),size.height());
        auto previous=SelectObject(dc,bitmap);
        QImage result;
        if(desktop&&dc&&bitmap&&previous){
            PatBlt(dc,0,0,size.width(),size.height(),BLACKNESS);
            SetStretchBltMode(dc,HALFTONE);
            bool ok=target.screen?StretchBlt(dc,0,0,size.width(),size.height(),desktop,r.left,r.top,w,h,SRCCOPY):
                                  PrintWindow(hwnd,dc,2);
            SelectObject(dc,previous);
            if(ok)result=QImage::fromHBITMAP(bitmap).scaled(thumbSize,Qt::KeepAspectRatio,Qt::SmoothTransformation);
        }
        DeleteObject(bitmap);DeleteDC(dc);ReleaseDC(nullptr,desktop);
        return result;
    };
}

bool Capture::start(int index,int fps,std::function<void(QImage)> frame,std::function<void(QString)> error){
    stop();
    if(index<0||index>=int(items.size()))return false;
    auto target=items[index];
    if(!target.screen){
        DWORD pid=0;GetWindowThreadProcessId(static_cast<HWND>(target.id),&pid);
        if(!pid||pid!=target.pid)return false;
    }
    worker=std::jthread([=](std::stop_token cancel){
        HRESULT init=RoInitialize(RO_INIT_MULTITHREADED);
        if(FAILED(init)){error("Не удалось запустить захват");return;}
        try{
            auto factory=get_activation_factory<GraphicsCaptureItem,IGraphicsCaptureItemInterop>();
            GraphicsCaptureItem item{nullptr};
            if(target.screen){
                MONITORINFO info{sizeof(MONITORINFO)};
                if(!GetMonitorInfoW(static_cast<HMONITOR>(target.id),&info))throw hresult_error(E_HANDLE);
                check_hresult(factory->CreateForMonitor(static_cast<HMONITOR>(target.id),guid_of<GraphicsCaptureItem>(),put_abi(item)));
            }else{
                auto hwnd=static_cast<HWND>(target.id);DWORD pid=0;
                GetWindowThreadProcessId(hwnd,&pid);
                if(pid!=target.pid)throw hresult_error(E_HANDLE);
                check_hresult(factory->CreateForWindow(hwnd,guid_of<GraphicsCaptureItem>(),put_abi(item)));
            }
            com_ptr<ID3D11Device> device;
            com_ptr<ID3D11DeviceContext> context;
            check_hresult(D3D11CreateDevice(nullptr,D3D_DRIVER_TYPE_HARDWARE,nullptr,D3D11_CREATE_DEVICE_BGRA_SUPPORT,nullptr,0,D3D11_SDK_VERSION,device.put(),nullptr,context.put()));
            com_ptr<IInspectable> rt;
            check_hresult(CreateDirect3D11DeviceFromDXGIDevice(device.as<IDXGIDevice>().get(),rt.put()));
            auto d=rt.as<IDirect3DDevice>();
            auto size=item.Size();
            auto format=DirectXPixelFormat::B8G8R8A8UIntNormalized;
            auto pool=Direct3D11CaptureFramePool::CreateFreeThreaded(d,format,3,size);
            auto session=pool.CreateCaptureSession(item);
            if(auto border=session.try_as<IGraphicsCaptureSession3>()){
                try{border.IsBorderRequired(false);}catch(const hresult_error &){}
            }
            if(auto settings=session.try_as<IGraphicsCaptureSession5>()){
                try{settings.MinUpdateInterval(std::chrono::milliseconds(0));}
                catch(const hresult_error &){/* Use the system default on older drivers. */}
            }
            auto closed=std::make_shared<std::atomic_bool>(false);
            auto token=item.Closed([closed](auto&&,auto&&){*closed=true;});
            session.StartCapture();
            com_ptr<ID3D11Texture2D> staging;
            bool pending=false;
            QImage last;
            qint64 delivered=0;
            QElapsedTimer clock;clock.start();
            const auto period=1000000000LL/fps;
            winrt::handle timer{CreateWaitableTimerExW(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,TIMER_ALL_ACCESS)};
            auto pause=[&](qint64 duration){
                LARGE_INTEGER until{};until.QuadPart=-std::clamp<qint64>(duration/100,1000,100000);
                if(timer&&SetWaitableTimer(timer.get(),&until,0,nullptr,nullptr,FALSE))WaitForSingleObject(timer.get(),15);
                else Sleep(1);
            };
            qint64 due=0;
            while(!cancel.stop_requested()&&!*closed){
                auto now=clock.nsecsElapsed();
                if(pending){
                    D3D11_MAPPED_SUBRESOURCE mapped{};
                    auto result=context->Map(staging.get(),0,D3D11_MAP_READ,D3D11_MAP_FLAG_DO_NOT_WAIT,&mapped);
                    if(result==DXGI_ERROR_WAS_STILL_DRAWING){pause(600000);continue;}
                    check_hresult(result);
                    last=readBGRA(mapped,size.Width,size.Height);
                    context->Unmap(staging.get(),0);
                    pending=false;
                    if(last.isNull())throw hresult_error(E_FAIL);
                    frame(last);delivered=now;now=clock.nsecsElapsed();
                }
                if(now+200000<due){pause(due-now);continue;}
                auto current=pool.TryGetNextFrame();
                if(!current){
                    // Idle windows may stop producing frames. Keep the final RTP
                    // sample moving and allow a newly joined viewer to get an IDR.
                    if(!last.isNull()&&now-delivered>=250000000){frame(last);delivered=now;}
                    if(target.screen&&last.isNull()&&clock.elapsed()>1800)throw hresult_error(E_FAIL);
                    pause(1200000);continue;
                }
                for(int n=0;n<2;n++){
                    auto latest=pool.TryGetNextFrame();
                    if(!latest)break;
                    current.Close();current=std::move(latest);
                }
                auto dims=current.ContentSize();
                if(dims.Width<=0||dims.Height<=0){Sleep(12);continue;}
                if(dims.Width!=size.Width||dims.Height!=size.Height){
                    current.Close();size=dims;staging=nullptr;last={};clock.restart();due=delivered=0;
                    pool.Recreate(d,format,3,size);continue;
                }
                due=std::max<qint64>(due+period,now+period/3);
                auto access=current.Surface().as<::Windows::Graphics::DirectX::Direct3D11::IDirect3DDxgiInterfaceAccess>();
                com_ptr<ID3D11Texture2D> src;
                check_hresult(access->GetInterface(__uuidof(ID3D11Texture2D),src.put_void()));
                D3D11_TEXTURE2D_DESC desc{};src->GetDesc(&desc);
                if(desc.Format!=DXGI_FORMAT_B8G8R8A8_UNORM||desc.Width<UINT(size.Width)||desc.Height<UINT(size.Height))
                    throw hresult_error(E_UNEXPECTED);
                if(!staging){
                    desc.Width=size.Width;desc.Height=size.Height;
                    desc.Usage=D3D11_USAGE_STAGING;desc.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
                    desc.BindFlags=desc.MiscFlags=0;
                    check_hresult(device->CreateTexture2D(&desc,nullptr,staging.put()));
                }
                D3D11_BOX area{0,0,0,UINT(size.Width),UINT(size.Height),1};
                context->CopySubresourceRegion(staging.get(),0,0,0,0,src.get(),0,&area);
                context->Flush();
                pending=true;
                current.Close();
            }
            session.Close();pool.Close();item.Closed(token);
            if(*closed&&!cancel.stop_requested())error("Источник показа закрыт");
        }catch(const hresult_error &e){
            if(!cancel.stop_requested()&&(!target.screen||!desktopFrames(static_cast<HMONITOR>(target.id),fps,cancel,frame)))
                error("Не удалось захватить изображение. "+QString::fromWCharArray(e.message().c_str()));
        }
        RoUninitialize();
    });
    return true;
}
