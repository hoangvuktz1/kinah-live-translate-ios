#include "Bridge.h"
#include <sherpa-onnx/c-api/c-api.h>
#include <algorithm>
#include <memory>
#include <string>

namespace {
struct Stream {
    const SherpaOnnxOnlineRecognizer *asr=nullptr;
    const SherpaOnnxOnlineStream *stream=nullptr;
    const SherpaOnnxVoiceActivityDetector *vad=nullptr;
    int elapsed=0, voiced=0, lastSpeech=0;
    std::string text;
    ~Stream() {
        if (vad) SherpaOnnxDestroyVoiceActivityDetector(vad);
        if (stream) SherpaOnnxDestroyOnlineStream(stream);
        if (asr) SherpaOnnxDestroyOnlineRecognizer(asr);
    }
};
}
void *asr_open(const char *base, const char *assets, int multi) {
    try {
        auto s=std::make_unique<Stream>();
        std::string path=std::string(base)+(multi?"/zhong/":"/models/");
        auto file=[&](std::string name) {
            return path+name+"-epoch-"+(multi?"20-avg-1-chunk-16-left-128.int8":
                        name=="decoder"?"99-avg-1":"99-avg-1.int8")+".onnx";
        };
        auto enc=file("encoder"), dec=file("decoder"), join=file("joiner"), tokens=path+"tokens.txt";
        SherpaOnnxOnlineRecognizerConfig c{};
        c.feat_config={16000,80};
        c.model_config.transducer={enc.c_str(),dec.c_str(),join.c_str()};
        c.model_config.tokens=tokens.c_str();
        c.model_config.num_threads=1;
        c.model_config.provider="cpu";
        c.model_config.model_type=multi?"zipformer2":"zipformer";
        c.model_config.modeling_unit="cjkchar";
        c.decoding_method="greedy_search";
        c.max_active_paths=4;
        c.enable_endpoint=1;
        c.rule1_min_trailing_silence=2.4f;
        c.rule2_min_trailing_silence=.72f;
        c.rule3_min_utterance_length=12;
        s->asr=SherpaOnnxCreateOnlineRecognizer(&c);
        if(!s->asr) return nullptr;
        s->stream=SherpaOnnxCreateOnlineStream(s->asr);
        std::string vad=std::string(assets)+"/silero.onnx";
        SherpaOnnxVadModelConfig v{};
        v.silero_vad.model=vad.c_str();
        v.silero_vad.threshold=.5f;
        v.silero_vad.min_silence_duration=.15f;
        v.silero_vad.min_speech_duration=.16f;
        v.silero_vad.window_size=512;
        v.silero_vad.max_speech_duration=15;
        v.sample_rate=16000;
        v.num_threads=1;
        v.provider="cpu";
        s->vad=SherpaOnnxCreateVoiceActivityDetector(&v,20);
        if(!s->stream || !s->vad) return nullptr;
        return s.release();
    } catch(...) {return nullptr;}
}
void asr_close(void *s) {delete static_cast<Stream*>(s);}
const char *asr_step(void *handle, const float *x,int n,int finish,int *boundary,int *voice) {
    auto &s=*static_cast<Stream*>(handle);
    try {
        *boundary=*voice=0;
        if(n>0) {
            s.elapsed+=n;
            SherpaOnnxVoiceActivityDetectorAcceptWaveform(s.vad,x,n);
            while(!SherpaOnnxVoiceActivityDetectorEmpty(s.vad)) SherpaOnnxVoiceActivityDetectorPop(s.vad);
            if(SherpaOnnxVoiceActivityDetectorDetected(s.vad)) {
                s.voiced+=n;
                s.lastSpeech=s.elapsed;
                *voice=1;
            }
            SherpaOnnxOnlineStreamAcceptWaveform(s.stream,16000,x,n);
        }
        if(finish) {
            static const float tail[12800]={};
            SherpaOnnxOnlineStreamAcceptWaveform(s.stream,16000,tail,12800);
            SherpaOnnxOnlineStreamInputFinished(s.stream);
        }
        while(SherpaOnnxIsOnlineStreamReady(s.asr,s.stream)) SherpaOnnxDecodeOnlineStream(s.asr,s.stream);
        const auto *result=SherpaOnnxGetOnlineStreamResult(s.asr,s.stream);
        if(!result) return nullptr;
        s.text=result->text?result->text:"";
        SherpaOnnxDestroyOnlineRecognizerResult(result);
        int silence=s.elapsed-s.lastSpeech;
        if(finish || s.elapsed>=192000 ||
           (silence>=5120 && SherpaOnnxOnlineStreamIsEndpoint(s.asr,s.stream)) ||
           (s.lastSpeech>0 && s.elapsed>=48000 && silence>=8800 && !s.text.empty())) {
            *boundary=s.voiced>=3200?2:1;
            if(!finish) SherpaOnnxOnlineStreamReset(s.asr,s.stream);
            s.elapsed=s.voiced=s.lastSpeech=0;
        }
        return s.text.c_str();
    } catch(...) {return nullptr;}
}

void *sense_open(const char *root) {
    try {
        std::string folder=std::string(root)+"/sense/";
        auto model=folder+"model.int8.onnx", tokens=folder+"tokens.txt";
        SherpaOnnxOfflineRecognizerConfig c{};
        c.feat_config={16000,80};
        c.model_config.sense_voice={model.c_str(),"auto",1};
        c.model_config.tokens=tokens.c_str();
        c.model_config.num_threads=1;
        c.model_config.provider="cpu";
        c.decoding_method="greedy_search";
        return const_cast<SherpaOnnxOfflineRecognizer*>(SherpaOnnxCreateOfflineRecognizer(&c));
    } catch(...) {return nullptr;}
}
void sense_close(void *s) {
    if(s) SherpaOnnxDestroyOfflineRecognizer(static_cast<SherpaOnnxOfflineRecognizer*>(s));
}
const char *sense_run(void *s,const float *data,int n) {
    if(!s || !data || n<1) return nullptr;
    try {
        auto asr=static_cast<SherpaOnnxOfflineRecognizer*>(s);
        auto stream=SherpaOnnxCreateOfflineStream(asr);
        if(!stream) return nullptr;
        std::unique_ptr<const SherpaOnnxOfflineStream,decltype(&SherpaOnnxDestroyOfflineStream)>
            owner(stream,SherpaOnnxDestroyOfflineStream);
        SherpaOnnxAcceptWaveformOffline(stream,16000,data,n);
        SherpaOnnxDecodeOfflineStream(asr,stream);
        auto result=SherpaOnnxGetOfflineStreamResult(stream);
        if(!result) return nullptr;
        thread_local std::string text;
        text=result->text?result->text:"";
        SherpaOnnxDestroyOfflineRecognizerResult(result);
        return text.c_str();
    } catch(...) {return nullptr;}
}
