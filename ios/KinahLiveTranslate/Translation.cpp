#include "Bridge.h"
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

namespace {
using namespace std;
struct TaiwanPass {
    unordered_map<string,string> terms;
    size_t longest=0;
    void read(const string &path) {
        ifstream in(path);
        if(!in) throw runtime_error("Missing OpenCC dictionary");
        string line;
        while(getline(in,line)) {
            auto t=line.find('\t');
            if(t==string::npos || !t || line[0]=='#') continue;
            terms[line.substr(0,t)]=line.substr(t+1,line.find_first_of(" \r",t+1)-t-1);
            longest=max(longest,t);
        }
    }
    string apply(const string &input) const {
        string out;
        for(size_t i=0;i<input.size();) {
            size_t n=min(longest,input.size()-i);
            for(;n>0;--n) {
                if(i+n<input.size() && (input[i+n]&0xc0)==0x80) continue;
                auto it=terms.find(input.substr(i,n));
                if(it!=terms.end()){ out+=it->second; i+=n; break; }
            }
            if(!n) out+=input[i++];
        }
        return out;
    }
};

struct Vocab {
    vector<string> words;
    vector<float> score;
    unordered_map<string,int> ids;
    size_t longest=0;
    explicit Vocab(const string &path) {
        ifstream in(path,ios::binary);
        in.exceptions(ios::badbit|ios::failbit);
        auto number=[&](int n) {
            uint32_t v=0;
            while(n--) v=(v<<8)|uint8_t(in.get());
            return v;
        };
        if(number(4)!=65001) throw runtime_error("Vocabulary");
        for(int i=0;i<65001;++i) {
            auto bits=number(4);
            float s;
            memcpy(&s,&bits,4);
            string w(number(2),'\0');
            in.read(w.data(),w.size());
            score.push_back(s);
            words.push_back(w);
            if(s<0) { ids[w]=i; longest=max(longest,w.size()); }
        }
        if(words[0]!="</s>" || words[65000]!="<pad>") throw runtime_error("Token IDs");
    }
    vector<int64_t> encode(const string &input) const {
        istringstream parts(input);
        string part,s;
        while(parts>>part) s+="▁"+part;
        vector<float> best(s.size()+1,-1e30f);
        vector<int> id(s.size()+1), parent(s.size()+1);
        best[0]=0;
        for(size_t i=0;i<s.size();++i) {
            if(best[i]<-1e29f) continue;
            size_t unit=1;
            while(i+unit<s.size() && (s[i+unit]&0xc0)==0x80) ++unit;
            for(size_t n=unit;n<=min(longest,s.size()-i);++n) {
                auto f=ids.find(s.substr(i,n));
                if(f==ids.end() && n!=unit) continue;
                int token=f==ids.end()?1:f->second;
                float cost=best[i]+(token==1?-100:score[token]);
                if(cost>best[i+n]) {best[i+n]=cost;parent[i+n]=int(i);id[i+n]=token;}
            }
        }
        vector<int64_t> out{0};
        for(int i=int(s.size());i>0;i=parent[i]) if(id[i]!=1 || out.back()!=1) out.push_back(id[i]);
        reverse(out.begin(),out.end());
        return out;
    }
};

struct Network {
    Ort::Session session{nullptr};
    vector<string> inputs, outputs;
    vector<const char*> names;
    void open(Ort::Env &env,const string &file,Ort::SessionOptions &opt) {
        session=Ort::Session(env,file.c_str(),opt);
        Ort::AllocatorWithDefaultOptions allocator;
        for(size_t i=0;i<session.GetInputCount();++i) inputs.emplace_back(session.GetInputNameAllocated(i,allocator).get());
        for(size_t i=0;i<session.GetOutputCount();++i) outputs.emplace_back(session.GetOutputNameAllocated(i,allocator).get());
        for(auto &name:outputs) names.push_back(name.c_str());
    }
    using Values=vector<Ort::Value>;
    const OrtValue *get(const Values &values,const string &key) {
        return values.at(find(outputs.begin(),outputs.end(),key)-outputs.begin());
    }
    Values run(const unordered_map<string,const OrtValue*> &args) {
        vector<const char*> keys;
        vector<const OrtValue*> data;
        for(auto &arg:args) { keys.push_back(arg.first.c_str()); data.push_back(arg.second); }
        vector<OrtValue*> raw(names.size(),nullptr);
        auto err=Ort::GetApi().Run(session,nullptr,keys.data(),data.data(),data.size(),names.data(),names.size(),raw.data());
        Values result;
        for(auto v:raw) result.emplace_back(v);
        Ort::ThrowOnError(err);
        return result;
    }
};
struct Marian {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR,"Kinah"};
    Ort::MemoryInfo cpu=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
    Network encoder,decoder,past;
    Vocab vocab;
    array<TaiwanPass,3> passes;
    string output;
    Marian(const string &root,const string &assets):vocab(assets+"/marian.bin") {
        string dir=assets+"/opencc/";
        for(auto name:{"STCharacters","STPhrases"}) passes[0].read(dir+name+".txt");
        for(auto name:{"TWPhrasesIT","TWPhrasesOther","TWPhrasesName"}) passes[1].read(dir+name+".txt");
        passes[2].read(dir+"TWVariants.txt");
        Ort::SessionOptions opt;
        opt.SetIntraOpNumThreads(2).SetInterOpNumThreads(1).DisableMemPattern().SetGraphOptimizationLevel(ORT_ENABLE_BASIC);
        opt.AddConfigEntry("session.intra_op.allow_spinning","0");
        const auto base=root+"/models/";
        encoder.open(env,base+"encoder_model_quantized.onnx",opt);
        decoder.open(env,base+"decoder_model_quantized.onnx",opt);
        past.open(env,base+"decoder_with_past_model_quantized.onnx",opt);
    }
    Ort::Value tensor(int64_t *v,size_t n) {
        const int64_t shape[]={1,int64_t(n)};
        return Ort::Value::CreateTensor(cpu,v,n,shape,2);
    }
    const char *translate(const char *text) {
        auto words=vocab.encode(text);
        if(words.size()<2 || words.size()>512) return nullptr;
        vector<int64_t> ones(words.size(),1);
        auto input=tensor(words.data(),words.size()),mask=tensor(ones.data(),ones.size());
        auto enc=encoder.run({{"input_ids",input},{"attention_mask",mask}});
        int64_t token=65000;
        auto next=tensor(&token,1);
        auto first=decoder.run({{"input_ids",next},{"encoder_attention_mask",mask},{"encoder_hidden_states",enc[0]}});
        Network::Values state;
        output.clear();
        for(size_t step=0;step<min<size_t>(160,words.size()*3+8);++step) {
            auto &scores=(step?state:first).at(0);
            if(scores.GetTensorTypeAndShapeInfo().GetElementCount()!=65001) return nullptr;
            const float *data=scores.GetTensorData<float>();
            token=max_element(data,data+65000)-data;
            if(!token) {
                for(size_t i=0;(i=output.find("▁",i))!=string::npos;) output.replace(i,3," ");
                return output.c_str();
            }
            output+=vocab.words.at(token);
            unordered_map<string,const OrtValue*> args{{"input_ids",next},{"encoder_attention_mask",mask}};
            for(const auto &key:past.inputs) {
                if(key.find("past_key_values.")!=0) continue;
                auto present="present."+key.substr(strlen("past_key_values."));
                args[key]=(step==0 || key.find(".encoder.")!=string::npos)?decoder.get(first,present):past.get(state,present);
            }
            state=past.run(args);
        }
        return nullptr;
    }
};
}
void *mt_open(const char *base,const char *assets) {
    try {return new Marian(base,assets);} catch(...) {return nullptr;}
}
void mt_close(void *m) {delete static_cast<Marian*>(m);}
const char *mt_translate(void *m,const char *src) {
    try {return static_cast<Marian*>(m)->translate(src);} catch(...) {return nullptr;}
}
const char *tw_text(void *m,const char *src) {
    try {
        auto &v=*static_cast<Marian*>(m);
        thread_local std::string converted;
        converted=src;
        for(const auto &stage:v.passes) converted=stage.apply(converted);
        return converted.c_str();
    } catch(...) {return nullptr;}
}
