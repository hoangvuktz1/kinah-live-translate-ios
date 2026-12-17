#include "Bridge.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <vector>

// One producer (AVAudioEngine tap) and one consumer. No locks, I/O or allocation
// on the tap. A discontinuity freezes intake until the UI acknowledges it.
namespace {
constexpr int taps=48, phases=256;
struct Ring {
    int rate;
    std::vector<float> data;
    float filter[phases][taps]{};
    std::atomic<int64_t> head{0}, floor{0};
    std::atomic<int> error{0};
    int64_t next=0, expected=-1;
    explicit Ring(int hz):rate(hz),data(hz*5) {
        constexpr double pi=3.141592653589793;
        const double cutoff=0.94*std::min(1.,16000./rate);
        for(int p=0;p<phases;++p) {
            double sum=0;
            for(int i=0;i<taps;++i) {
                const double x=i-(taps/2-1)-double(p)/phases;
                const double sinc=x==0?cutoff:sin(pi*cutoff*x)/(pi*x);
                filter[p][i]=sinc*(0.5+0.5*cos(pi*x/(taps/2)));
                sum+=filter[p][i];
            }
            for(auto &v:filter[p]) v/=sum;
        }
    }
};
}
void *pcm_open(int hz) {
    if(hz<8000 || hz>192000) return nullptr;
    try {return new Ring(hz);} catch(...) {return nullptr;}
}
void pcm_close(void *r) {delete static_cast<Ring*>(r);}
void pcm_write(void *r,const float *x,int n,int64_t pos) {
    auto &a=*static_cast<Ring*>(r);
    if(a.error.load()) return;
    if(!x || n<=0 || (pos>=0 && a.expected>=0 && a.expected!=pos)) {a.error=1;return;}
    auto h=a.head.load();
    if(h+n-a.floor.load()>int64_t(a.data.size())) {a.error=2;return;}
    const int at=int(h%a.data.size()), first=std::min(n,int(a.data.size())-at);
    std::copy_n(x,first,a.data.data()+at);
    std::copy_n(x+first,n-first,a.data.data());
    a.expected=pos<0?-1:pos+n;
    a.head.store(h+n);
}
int pcm_problem(void *r){return static_cast<Ring*>(r)->error.load();}
int pcm_pending(void *r) {
    auto &a=*static_cast<Ring*>(r);
    return int((a.head.load()-a.floor.load())*1000/a.rate);
}
int pcm_read(void *r,float *out,int max,int finish) {
    auto &a=*static_cast<Ring*>(r);
    const int64_t end=a.head.load();
    int n=0;
    for(;n<max;++n) {
        const auto at=a.next/16000;
        if(at>=end || (!finish && at+taps/2>=end)) break;
        const auto &w=a.filter[(a.next%16000)*phases/16000];
        float sample=0;
        for(int k=0;k<taps;++k) {
            const auto j=at+k-taps/2+1;
            if(j>=0 && j<end) sample+=w[k]*a.data[j%a.data.size()];
        }
        out[n]=sample;
        a.next+=a.rate;
    }
    a.floor.store(std::max<int64_t>(0,a.next/16000-taps/2));
    return n;
}
