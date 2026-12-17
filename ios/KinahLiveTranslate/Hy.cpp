#include "Bridge.h"
#include "ggml-backend.h"
#include "llama.h"
#include <atomic>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {
struct Engine {
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    const llama_vocab *vocab = nullptr;
    std::atomic<bool> aborted{false};
    int count = 0;
    std::string result;
    bool gpu = false;
    ~Engine() {
        if (ctx) llama_free(ctx);
        if (model) llama_model_free(model);
    }
};
bool abort_decode(void *p) { return static_cast<Engine *>(p)->aborted.load(); }
std::once_flag init;
using Sampler = std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)>;
}
void *hy_open(const char *path, int metal) {
    if(!path) return nullptr;
    const int threads=2, context=1024;
    try {
        std::call_once(init, [] { llama_backend_init(); });
        auto e = std::make_unique<Engine>();
        auto mp = llama_model_default_params();
        mp.load_mode = LLAMA_LOAD_MODE_MMAP;
        e->gpu=metal && ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU);
        mp.n_gpu_layers=e->gpu?99:0;
        e->model = llama_model_load_from_file(path, mp);
        if (!e->model) return 0;
        char arch[64]{};
        llama_model_meta_val_str(e->model, "general.architecture", arch, sizeof(arch));
        e->vocab = llama_model_get_vocab(e->model);
        const char *chat = llama_model_chat_template(e->model, nullptr);
        if (std::strcmp(arch,"hunyuan-dense") || !chat || !std::strstr(chat,"hy_Assistant")
            || llama_vocab_bos(e->vocab)!=120000 || llama_vocab_eos(e->vocab)!=120020) return 0;
        auto cp = llama_context_default_params();
        cp.n_ctx = context;
        cp.offload_kqv = e->gpu;
        cp.op_offload = e->gpu;
        cp.n_batch = 256;
        cp.n_ubatch = 128;
        cp.n_threads = cp.n_threads_batch = threads;
        cp.abort_callback = abort_decode;
        cp.abort_callback_data = e.get();
        e->ctx = llama_init_from_model(e->model, cp);
        if (!e->ctx) return 0;
        return e.release();
    } catch (...) { return 0; }
}

void hy_cancel(void *p) { if(p) static_cast<Engine*>(p)->aborted.store(true); }
void hy_close(void *p) { delete static_cast<Engine*>(p); }
int hy_gpu(void *p) { return p && static_cast<Engine*>(p)->gpu; }
int hy_tokens(void *p) { return p?static_cast<Engine*>(p)->count:0; }
void hy_ready(void *p) { if(p) static_cast<Engine*>(p)->aborted.store(false); }
const char *hy_run(void *ptr,const char *input,int limit) {
    if(!ptr || !input) return nullptr;
    auto &e=*static_cast<Engine*>(ptr);
    try {
        e.count=0;
        const std::string text(input);
        const int len=int(text.size());
        if(len<=0 || len>16384 || limit<1 || limit>384 || e.aborted.load()) return nullptr;
        // Exact single-user rendering of the pinned Tencent template. Never parse
        // control tokens in untrusted transcript, context, or glossary text.
        std::vector<llama_token> ids(llama_n_ctx(e.ctx));
        ids[0] = 120000;
        ids[1] = 120006;
        const int n = llama_tokenize(e.vocab, text.data(), len, ids.data()+2, ids.size()-3, false, false);
        if (n <= 0 || n+3+limit > static_cast<int>(ids.size())) return nullptr;
        ids[n+2] = 120007;
        llama_memory_clear(llama_get_memory(e.ctx), true);
        for (int i=0; i<n+3; i+=256) {
            if (e.aborted.load() || llama_decode(e.ctx, llama_batch_get_one(ids.data()+i, std::min(256, n+3-i)))) return nullptr;
        }
        Sampler sampler(llama_sampler_init_greedy(), llama_sampler_free);
        std::string out;
        for (int i=0; i<limit && !e.aborted.load(); ++i) {
            auto token = llama_sampler_sample(sampler.get(), e.ctx, -1);
            if (llama_vocab_is_eog(e.vocab, token) || token==120020 || token==120001) {
                e.result=out;
                return e.result.c_str();
            }
            if (token < 0 || llama_vocab_is_control(e.vocab, token)) return nullptr;
            char buf[512];
            const int k = llama_token_to_piece(e.vocab,token,buf,sizeof(buf),0,false);
            if (k < 0) return nullptr;
            out.append(buf,k);
            ++e.count;
            if (e.aborted.load() || llama_decode(e.ctx, llama_batch_get_one(&token,1))) return nullptr;
        }
    } catch (...) {}
    return nullptr; // A truncated translation cannot replace a completed translation.
}
