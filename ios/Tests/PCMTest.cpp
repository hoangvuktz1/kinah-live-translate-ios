#include "../KinahLiveTranslate/Bridge.h"
#include <cassert>
#include <cmath>
#include <vector>
#include <iostream>
int main(){
    for(int hz:{8000,16000,44100,48000,96000}){
        void *r=pcm_open(hz);
        std::vector<float> x(hz/100,0.25f);
        float out[320];
        int total=0;
        for(int i=0;i<1200;++i){
            pcm_write(r,x.data(),x.size(),i*x.size());
            int n=pcm_read(r,out,320,0);
            if(i>1) for(int j=0;j<n;++j) assert(fabs(out[j]-.25)<.001);
            total+=n;
        }
        total+=pcm_read(r,out,320,1);
        assert(total==12*16000 && !pcm_problem(r));
        pcm_write(r,x.data(),x.size(),7);
        assert(pcm_problem(r)==1);
        pcm_close(r);
    }
    auto r=pcm_open(16000);
    std::vector<float> x(80001);
    pcm_write(r,x.data(),x.size(),0);
    assert(pcm_problem(r)==2);
    pcm_close(r);
    std::cout<<"PCM OK 5 rates, 12 s each, wrap, tail, discontinuity, overflow\n";
}
