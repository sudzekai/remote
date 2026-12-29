#pragma once
#include <windows.h>
#include <wrl.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <QByteArray>
#include <QMetaObject>
#include <QObject>
#include <functional>
#include <thread>
#include <atomic>

namespace loopback {
using namespace Microsoft::WRL;

struct Handle {
    HANDLE value=CreateEventW(nullptr,FALSE,FALSE,nullptr);
    ~Handle(){if(value)CloseHandle(value);}
};

class Activation final : public RuntimeClass<RuntimeClassFlags<ClassicCom>,IActivateAudioInterfaceCompletionHandler,FtmBase> {
public:
    Handle done;
    HRESULT status=E_FAIL;
    ComPtr<IAudioClient> client;
    HRESULT STDMETHODCALLTYPE ActivateCompleted(IActivateAudioInterfaceAsyncOperation *op) override {
        ComPtr<IUnknown> obj;
        HRESULT hr=E_FAIL;
        status=op->GetActivateResult(&hr,&obj);
        if(SUCCEEDED(status))status=FAILED(hr)?hr:(obj?obj.As(&client):E_FAIL);
        SetEvent(done.value);
        return S_OK;
    }
};

inline HRESULT record(std::stop_token stop,DWORD processId,bool onlyTarget,const std::function<void(QByteArray)> &deliver){
    AUDIOCLIENT_ACTIVATION_PARAMS args{};
    args.ActivationType=AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
    args.ProcessLoopbackParams.TargetProcessId=processId;
    args.ProcessLoopbackParams.ProcessLoopbackMode=onlyTarget
        ? PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE
        : PROCESS_LOOPBACK_MODE_EXCLUDE_TARGET_PROCESS_TREE;
    PROPVARIANT params{};
    params.vt=VT_BLOB;
    params.blob={sizeof(args),reinterpret_cast<BYTE*>(&args)};
    auto activation=Make<Activation>();
    if(!activation||!activation->done.value||!processId)return E_FAIL;
    ComPtr<IActivateAudioInterfaceAsyncOperation> op;
    HRESULT hr=ActivateAudioInterfaceAsync(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK,__uuidof(IAudioClient),&params,activation.Get(),&op);
    if(FAILED(hr))return hr;
    for(int i=0;;++i){
        if(stop.stop_requested())return S_OK;
        DWORD result=WaitForSingleObject(activation->done.value,20);
        if(result==WAIT_OBJECT_0)break;
        if(result!=WAIT_TIMEOUT||i>250)return E_FAIL;
    }
    if(FAILED(activation->status))return activation->status;
    auto client=activation->client;
    WAVEFORMATEX fmt{WAVE_FORMAT_PCM,2,48000,192000,4,16,0};
    hr=client->Initialize(AUDCLNT_SHAREMODE_SHARED,AUDCLNT_STREAMFLAGS_LOOPBACK|
         AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM|AUDCLNT_STREAMFLAGS_EVENTCALLBACK,200000,0,&fmt,nullptr);
    if(FAILED(hr))return hr;
    Handle event;
    if(FAILED(hr=client->SetEventHandle(event.value)))return hr;
    ComPtr<IAudioCaptureClient> capture;
    if(FAILED(hr=client->GetService(IID_PPV_ARGS(&capture))))return hr;
    if(FAILED(hr=client->Start()))return hr;
    QByteArray packet;
    packet.reserve(1920);
    while(!stop.stop_requested()){
        const auto result=WaitForSingleObject(event.value,30);
        if(result==WAIT_TIMEOUT)continue;
        if(result!=WAIT_OBJECT_0)return E_FAIL;
        while(!stop.stop_requested()){
            BYTE *raw=nullptr;UINT32 frames=0;DWORD flags=0;
            hr=capture->GetBuffer(&raw,&frames,&flags,nullptr,nullptr);
            if(hr==AUDCLNT_S_BUFFER_EMPTY)break;
            if(FAILED(hr))return hr;
            auto samples=reinterpret_cast<const short*>(raw);
            for(UINT32 i=0;i<frames;i++){
                short mono=(flags&AUDCLNT_BUFFERFLAGS_SILENT)||!samples?0:(samples[i*2]+samples[i*2+1])/2;
                packet.append(reinterpret_cast<const char*>(&mono),2);
                if(packet.size()==1920){deliver(packet);packet.clear();}
            }
            if(FAILED(hr=capture->ReleaseBuffer(frames)))return hr;
        }
    }
    client->Stop();
    return S_OK;
}

class Source {
    std::jthread thread;
    unsigned revision=0;
public:
    void stop(){
        ++revision;
        if(thread.joinable()){thread.request_stop();thread.join();}
    }
    void start(QObject *owner,DWORD processId,bool onlyTarget,std::function<void(QByteArray)> callback){
        stop();
        const auto revisionSnapshot=revision;
        thread=std::jthread([=,this](std::stop_token token){
            auto publish=[=,this](QByteArray data){
                QMetaObject::invokeMethod(owner,[this,seq=revisionSnapshot,callback,data]{
                    if(revision==seq)callback(data);
                },Qt::QueuedConnection);
            };
            HRESULT hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
            if(SUCCEEDED(hr)){
                hr=record(token,processId,onlyTarget,publish);
                CoUninitialize();
            }
            if(FAILED(hr))publish({});
        });
    }
};
}
