#include "classplus_ai.h"
#include <llama.h>
#include <algorithm>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {
std::atomic<bool> cancelled{false};
std::mutex generation;
std::once_flag backend;
char *ret(const std::string &text, int *success, bool ok) {
    if (success) *success = ok ? 1 : 0;
    auto *buf = static_cast<char *>(std::malloc(text.size() + 1));
    if (buf) std::memcpy(buf, text.c_str(), text.size()+1);
    return buf;
}
}
extern "C" void cp_reset() { cancelled.store(false); }
extern "C" void cp_cancel() { cancelled.store(true); }
extern "C" void cp_free(char *p) { std::free(p); }
extern "C" char *cp_generate(const char *path, const char *prompt, int threads, int *success) {
    std::lock_guard<std::mutex> guard(generation);
    auto error = [&](const char *s) { return ret(s, success, false); };
    if (!path || !prompt) return error("Неверные данные.");
    try {
        if (cancelled.load()) return error("Остановлено.");
        std::call_once(backend, [] { llama_backend_init(); });
        auto mp = llama_model_default_params();
        mp.n_gpu_layers = 0;
        mp.use_mmap = true;
        std::unique_ptr<llama_model, decltype(&llama_model_free)> model(
            llama_model_load_from_file(path, mp), llama_model_free);
        if (!model) return error("Не удалось открыть модель.");
        if (cancelled.load()) return error("Остановлено.");
        auto *vocab = llama_model_get_vocab(model.get());
        auto params = llama_context_default_params();
        const bool strong = std::string(prompt).find("<think>\n\n</think>") != std::string::npos;
        params.n_ctx = strong ? 3072 : 2048;
        const int max_input = static_cast<int>(params.n_ctx) - 520;
        params.n_batch = 128;
        params.n_ubatch = 64;
        params.n_threads = std::clamp(threads, 1, 3);
        params.n_threads_batch = params.n_threads;
        std::unique_ptr<llama_context, decltype(&llama_free)> ctx(
            llama_init_from_model(model.get(), params), llama_free);
        if (!ctx) return error("Недостаточно памяти.");
        std::string conversation(prompt);
        auto count = [&]() {return -llama_tokenize(vocab, conversation.c_str(), conversation.size(), nullptr, 0, true, true);};
        int n = count();
        const std::string user_marker = "<|im_start|>user\n";
        while (n > max_input) {
            auto first = conversation.find(user_marker);
            if (first == std::string::npos) break;
            auto next = conversation.find(user_marker, first + user_marker.size());
            if (next == std::string::npos) break;
            conversation.erase(first, next-first);
            n = count();
        }
        if (n <= 0 || n > max_input) return error("Сократите запрос.");
        std::vector<llama_token> ids(n);
        n = llama_tokenize(vocab, conversation.c_str(), conversation.size(), ids.data(), ids.size(), true, true);
        if (n <= 0) return error("Ошибка токенизации.");
        for (int i = 0; i < n; i += 128) {
            if (cancelled.load()) return error("Остановлено.");
            if (llama_decode(ctx.get(), llama_batch_get_one(ids.data()+i, std::min(n-i, 128))) != 0)
                return error("Ошибка вычисления модели.");
        }
        std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler(
            llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
        if (!sampler) return error("Не удалось подготовить генерацию.");
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_top_k(30));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_top_p(0.9f, 1));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_temp(0.65f));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
        std::string result;
        for (int i = 0; i < std::min(strong ? 640 : 480, static_cast<int>(params.n_ctx)-2-n); ++i) {
            if (cancelled.load()) return error("Остановлено.");
            auto token = llama_sampler_sample(sampler.get(), ctx.get(), -1);
            if (llama_vocab_is_eog(vocab, token)) break;
            char piece[256];
            int len = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, false);
            if (len < 0) {
                std::vector<char> big(-len);
                len = llama_token_to_piece(vocab, token, big.data(), big.size(), 0, false);
                if (len > 0) result.append(big.data(), len);
            } else if (len > 0) result.append(piece, len);
            auto end = result.find("<|im_end|>");
            if (end != std::string::npos) { result.resize(end); break; }
            if (llama_decode(ctx.get(), llama_batch_get_one(&token, 1)) != 0)
                return error("Ошибка генерации.");
        }
        // Remove an incomplete final UTF-8 code point.
        if (!result.empty()) {
            size_t start = result.size()-1;
            while (start && (static_cast<unsigned char>(result[start]) & 192) == 128) --start;
            unsigned char c = result[start];
            size_t expected = c < 128 ? 1 : (c & 224) == 192 ? 2 : (c & 240) == 224 ? 3 : (c & 248) == 240 ? 4 : 1;
            if (result.size()-start < expected) result.resize(start);
        }
        if (result.empty()) return error("Модель не сформировала ответ.");
        return ret(result, success, true);
    } catch (...) { return error("Ошибка локальной нейросети."); }
}
