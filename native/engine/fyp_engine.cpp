// fyp_engine: llama.cpp server_context + server_routes in-process (DESIGN.md §5, ADR 0002).
//
// The load path replicates llama_server() in tools/server/server.cpp at commit 5e03bdd, minus the
// HTTP listener, signal handling, MCP and router mode (none of which touch inference):
//   llama_server(argc, argv):   setlocale, common_init, common_params_parse(SERVER),
//                               llama_backend_init, llama_numa_init
//   llama_server(params, ...):  embedding batch clamp, n_parallel<0 -> 4 + kv_unified,
//                               kv_unified_per_slot ctx sizing, model_alias, server_routes
//                               constructed before load_model, models handler apply,
//                               load_model, routes.update_meta, start_loop.
// Requests go through the same route handlers that llama-server registers, wrapped in a copy of
// server.cpp's ex_wrapper so the error bodies and status codes match too.

#include "fyp_engine.h"

#include "fyp_build_config.h"

#include "server-common.h"
#include "server-context.h"
#include "server-http.h"

#include "arg.h"
#include "build-info.h"
#include "chat.h"
#include "common.h"
#include "llama.h"
#include "log.h"

extern "C" {
#include "hash/sha256/sha256.h"
}

#include <algorithm>
#include <atomic>
#include <chrono>
#include <clocale>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <fstream>
#include <functional>
#include <memory>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

#include <cerrno>

#include <fcntl.h>
#include <pthread.h>
#include <sys/stat.h>
#include <unistd.h>

#if defined(__ANDROID__)
#    include <android/log.h>
#    define FYP_PLATFORM_LOG 1
#elif defined(__APPLE__)
#    include <TargetConditionals.h>
#    if TARGET_OS_IPHONE
#        include <os/log.h>
#        define FYP_PLATFORM_LOG 1
#    endif
#endif

#define FYP_ENGINE_VERSION "1"

// The server loop runs on its own thread with the stack llama-server's start_loop() gets in every
// reference run: the process main thread (8 MiB rlimit) on Mac/Android, and an 8 MiB Thread in the
// HARNESS iOS ServerController. A default secondary thread would get 512 KiB (Darwin) / ~1 MiB
// (bionic).
constexpr size_t k_loop_stack_bytes = 8u << 20;

struct fyp_engine {
    // declaration order is destruction order in reverse: routes go first, then the server
    // context (which frees the model and llama_context), then the params routes refer to
    common_params            params;
    std::vector<std::string> args;   // argv[1..], echoed in props
    server_context           ctx_server;
    std::unique_ptr<server_routes> routes;

    pthread_t         loop{};
    bool              loop_started = false;
    std::atomic<bool> loop_done{false};   // the loop thread returned (terminate() or an exception)

    std::mutex        mu;                 // one request at a time; free waits for the in-flight one
    // Sticky: set by fyp_engine_cancel, consumed (cleared) when the next request that holds `mu`
    // returns. A cancel that lands before the request reaches the engine is therefore not lost.
    std::atomic<bool> cancel{false};
    std::atomic<bool> closing{false};     // set first by fyp_engine_free
    std::function<bool()> should_stop = [this]() {
        return cancel.load() || closing.load() || loop_done.load();
    };
};

namespace {

char * dup_cstr(const std::string & s) {
    char * out = static_cast<char *>(std::malloc(s.size() + 1));
    if (out != nullptr) {
        std::memcpy(out, s.data(), s.size());
        out[s.size()] = '\0';
    }
    return out;
}

void set_err(char ** err_out, const std::string & msg) {
    LOG_ERR("fyp_engine: %s\n", msg.c_str());
    if (err_out != nullptr) {
        *err_out = dup_cstr(msg);
    }
}

// error body in the exact shape server.cpp's ex_wrapper produces
std::string error_body(const std::string & message, error_type type, int32_t & status) {
    try {
        json error_data = format_error_response(message, type);
        status = json_value(error_data, "code", 500);
        return safe_json_to_str({{"error", error_data}});
    } catch (...) {
        status = 500;
        return "{\"error\":{\"code\":500,\"message\":\"internal error\",\"type\":\"server_error\"}}";
    }
}

std::string cancelled_body(int32_t & status) {
    status = 499;
    return "{\"error\":{\"code\":499,\"message\":\"request cancelled\",\"type\":\"cancelled\"}}";
}

std::string loop_stopped_body(int32_t & status) {
    return error_body("server loop stopped", ERROR_TYPE_SERVER, status);
}

#if defined(FYP_PLATFORM_LOG)
// In an Android app process stdout/stderr are /dev/null, and on iOS they only reach an attached
// Xcode console, so common_log output (which only ever goes to stdout/stderr) would be lost. The
// reference runs keep it (android_deploy.sh: `> server.log 2>&1`; iOS: --log-file). Route both
// streams through a pipe into logcat / os_log, line by line.
void platform_log_line(const std::string & line) {
    if (line.empty()) {
        return;
    }
#    if defined(__ANDROID__)
    __android_log_write(ANDROID_LOG_INFO, "fyp_engine", line.c_str());
#    else
    static os_log_t log = os_log_create("com.sohaibalamodi.fypbench", "fyp_engine");
    os_log_with_type(log, OS_LOG_TYPE_DEFAULT, "%{public}s", line.c_str());
#    endif
}

void * platform_log_pump(void * arg) {
    const int   fd = static_cast<int>(reinterpret_cast<intptr_t>(arg));
    std::string pending;
    char        buf[1024];
    while (true) {
        const ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0 && errno == EINTR) {
            continue;
        }
        if (n <= 0) {
            break;
        }
        pending.append(buf, static_cast<size_t>(n));
        size_t pos;
        while ((pos = pending.find('\n')) != std::string::npos) {
            platform_log_line(pending.substr(0, pos));
            pending.erase(0, pos + 1);
        }
        if (pending.size() > 3000) {  // logcat entries are capped at ~4 KiB
            platform_log_line(pending);
            pending.clear();
        }
    }
    platform_log_line(pending);
    close(fd);
    return nullptr;
}

void install_platform_log_sink() {
#    if !defined(__ANDROID__)
    if (isatty(STDERR_FILENO)) {
        return;  // launched from Xcode: stderr already reaches the console
    }
#    endif
    int fds[2];
    if (pipe(fds) != 0) {
        return;
    }
    std::fflush(stdout);
    std::fflush(stderr);
    if (dup2(fds[1], STDOUT_FILENO) < 0 || dup2(fds[1], STDERR_FILENO) < 0) {
        close(fds[0]);
        close(fds[1]);
        return;
    }
    close(fds[1]);
    std::setvbuf(stdout, nullptr, _IOLBF, 0);
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    pthread_t t;
    if (pthread_create(&t, &attr, platform_log_pump, reinterpret_cast<void *>(static_cast<intptr_t>(fds[0]))) != 0) {
        close(fds[0]);
    }
    pthread_attr_destroy(&attr);
}
#endif

// Points fd 2 at a non-blocking pipe while `fn` runs and returns what was written to it, then
// writes the same text to the real stderr. common_params_parse reports why it rejected the
// arguments only with fprintf(stderr, ...); this puts that reason into err_out.
template <typename F> std::string capture_stderr(F && fn) {
    int fds[2];
    if (pipe(fds) != 0) {
        fn();
        return "";
    }
    std::fflush(stderr);
    const int saved = dup(STDERR_FILENO);
    if (saved < 0) {
        close(fds[0]);
        close(fds[1]);
        fn();
        return "";
    }
    // non-blocking both ways: a full pipe drops text instead of blocking the parser
    fcntl(fds[0], F_SETFL, fcntl(fds[0], F_GETFL) | O_NONBLOCK);
    fcntl(fds[1], F_SETFL, fcntl(fds[1], F_GETFL) | O_NONBLOCK);
    dup2(fds[1], STDERR_FILENO);
    close(fds[1]);

    std::string text;
    auto finish = [&]() {
        std::fflush(stderr);
        dup2(saved, STDERR_FILENO);
        close(saved);
        std::clearerr(stderr);
        char buf[1024];
        while (true) {
            const ssize_t n = read(fds[0], buf, sizeof(buf));
            if (n <= 0) {
                break;
            }
            text.append(buf, static_cast<size_t>(n));
        }
        close(fds[0]);
        if (!text.empty()) {
            std::fwrite(text.data(), 1, text.size(), stderr);
            std::fflush(stderr);
        }
    };
    try {
        fn();
    } catch (...) {
        finish();
        throw;
    }
    finish();
    return text;
}

std::string trim(const std::string & s) {
    const size_t b = s.find_first_not_of(" \t\r\n");
    if (b == std::string::npos) {
        return "";
    }
    const size_t e = s.find_last_not_of(" \t\r\n");
    return s.substr(b, e - b + 1);
}

void global_init() {
    static std::once_flag once;
    std::call_once(once, []() {
#if defined(FYP_PLATFORM_LOG)
        install_platform_log_sink();
#endif
        // server.cpp sets LC_NUMERIC only; LC_ALL "C" also pins strtof for GGUF floats and %b in
        // template dates on hosts (Flutter) that may have changed the process locale.
        std::setlocale(LC_ALL, "C");
        common_init();
        // server_stream_session_manager_start() is not needed: stream sessions are only created
        // for requests carrying an X-Conversation-Id header, which this engine never sends.
        llama_backend_init();
    });
}

bool is_readable_gguf(const std::string & path, std::string & why) {
    struct stat st {};
    if (stat(path.c_str(), &st) != 0) {
        why = "model file not found: " + path;
        return false;
    }
    if (!S_ISREG(st.st_mode)) {
        why = "model path is not a regular file: " + path;
        return false;
    }
    FILE * f = std::fopen(path.c_str(), "rb");
    if (f == nullptr) {
        why = "model file is not readable: " + path;
        return false;
    }
    char magic[4] = {0, 0, 0, 0};
    const size_t n = std::fread(magic, 1, 4, f);
    std::fclose(f);
    if (n != 4 || std::memcmp(magic, "GGUF", 4) != 0) {
        why = "model file is not GGUF: " + path;
        return false;
    }
    return true;
}

// Rejects anything that would make common_params_parse() call exit() or download from the
// network. Must run before common_params_parse.
bool validate_args(int32_t argc, const char ** argv, std::string & why) {
    if (argc < 3 || argv == nullptr) {
        why = "expected argv = {\"llama-server\", \"-m\", <model.gguf>, ...}";
        return false;
    }
    // A chat template from the environment reaches the same exit(1) as --chat-template, and these
    // are not part of any reference run's configuration.
    for (const char * env : {"LLAMA_ARG_CHAT_TEMPLATE", "LLAMA_ARG_CHAT_TEMPLATE_FILE"}) {
        if (std::getenv(env) != nullptr) {
            why = std::string("environment variable not allowed in the engine: ") + env +
                  " (pass --chat-template / --chat-template-file instead)";
            return false;
        }
    }
    // LLAMA_ARG_JINJA / LLAMA_ARG_NO_JINJA set the starting use_jinja; rather than re-implement
    // the env parsing, a supplied template must then verify under both settings
    const bool jinja_from_env = std::getenv("LLAMA_ARG_JINJA") != nullptr ||
                                std::getenv("LLAMA_ARG_NO_JINJA") != nullptr;
    // flags whose handlers call exit(0) (arg.cpp: usage, --version, --cache-list,
    // --completion-bash, --list-devices)
    static const char * exiting[] = {"-h", "--help", "--usage", "--version", "-cl", "--cache-list",
                                     "--completion-bash", "--list-devices"};
    bool        has_model = false;
    bool        use_jinja = true;  // common_params default
    std::string chat_template;
    bool        has_chat_template = false;

    for (int32_t i = 1; i < argc; ++i) {
        if (argv[i] == nullptr) {
            why = "argv[" + std::to_string(i) + "] is NULL";
            return false;
        }
        // normalise exactly as arg.cpp parse_cli_args does: '_' -> '-' in every "--" argument
        std::string a = argv[i];
        if (a.compare(0, 2, "--") == 0) {
            std::replace(a.begin(), a.end(), '_', '-');
        }
        for (const char * x : exiting) {
            if (a == x) {
                why = "argument not allowed in the engine (it exits the process): " + a;
                return false;
            }
        }
        if (a == "--no-jinja") {
            use_jinja = false;
        } else if (a == "--jinja") {
            use_jinja = true;
        }
        const bool takes_value = (a == "-m" || a == "--model" || a == "--chat-template" ||
                                  a == "--chat-template-file");
        if (takes_value) {
            if (i + 1 >= argc || argv[i + 1] == nullptr) {
                why = "missing value for " + a;
                return false;
            }
            const std::string v = argv[i + 1];
            if (a == "-m" || a == "--model") {
                if (!is_readable_gguf(v, why)) {
                    return false;
                }
                has_model = true;
            } else if (a == "--chat-template") {
                chat_template     = v;
                has_chat_template = true;
            } else {
                std::ifstream in(v, std::ios::binary);
                if (!in) {
                    why = "chat template file not readable: " + v;
                    return false;
                }
                std::stringstream ss;
                ss << in.rdbuf();
                chat_template     = ss.str();
                has_chat_template = true;
            }
            ++i;
        }
    }
    if (!has_model) {
        why = "a local model is required: -m <model.gguf>";
        return false;
    }
    // an unsupported --chat-template makes common_params_parse throw runtime_error -> exit(1)
    if (has_chat_template) {
        bool ok = false;
        try {
            ok = common_chat_verify_template(chat_template, use_jinja) &&
                 (!jinja_from_env || common_chat_verify_template(chat_template, !use_jinja));
        } catch (...) {
            ok = false;
        }
        if (!ok) {
            why = "the supplied chat template is not supported";
            return false;
        }
    }
    return true;
}

// Mirrors server.cpp ex_wrapper + process_handler_response for one in-process request.
std::string run_handler(fyp_engine * e, const server_http_context::handler_t & handler, const char * path,
                        const char * body, int32_t & status) {
    std::string message;
    error_type  type = ERROR_TYPE_SERVER;
    try {
        server_http_req req{{}, {}, path, "", body != nullptr ? body : "", {}, e->should_stop};
        server_http_res_ptr res = handler(req);
        std::string out;
        if (res->is_stream()) {
            // not used by runner.py; drain the SSE stream so stream:true still returns something
            std::string chunk;
            bool        has_next = true;
            out = res->data;
            while (has_next) {
                chunk.clear();
                has_next = res->next(chunk);
                out += chunk;
            }
        } else {
            out = std::move(res->data);
        }
        status = res->status;
        res->on_complete();
        res.reset();
        if (out.empty() && e->loop_done.load()) {
            // the server loop thread died: no result can ever arrive, this is not a user cancel
            return loop_stopped_body(status);
        }
        if (out.empty() && (e->cancel.load() || e->closing.load())) {
            // wait_for_all() returned is_terminated: the request was cancelled
            return cancelled_body(status);
        }
        return out;
    } catch (const std::invalid_argument & ex) {
        type    = ERROR_TYPE_INVALID_REQUEST;
        message = ex.what();
    } catch (const common_json_error & ex) {
        type    = ERROR_TYPE_INVALID_REQUEST;
        message = ex.what();
    } catch (const std::exception & ex) {
        type    = ERROR_TYPE_SERVER;
        message = ex.what();
    } catch (...) {
        type    = ERROR_TYPE_SERVER;
        message = "unknown error";
    }
    return error_body(message, type, status);
}

std::string call_locked(fyp_engine * e, const server_http_context::handler_t & handler, const char * path,
                        const char * body, int32_t & status) {
    std::lock_guard<std::mutex> lock(e->mu);
    std::string out;
    if (e->closing.load()) {
        out = cancelled_body(status);
    } else if (e->loop_done.load()) {
        out = loop_stopped_body(status);
    } else if (e->cancel.load()) {
        // the cancel arrived before this request reached the engine (e.g. still queued in the
        // worker isolate): honour it instead of clearing it
        out = cancelled_body(status);
    } else {
        out = run_handler(e, handler, path, body, status);
    }
    // a cancel applies to one request; it is consumed when that request returns, never on entry
    e->cancel.store(false);
    return out;
}

void * loop_main(void * arg) {
    auto * e = static_cast<fyp_engine *>(arg);
    try {
        e->ctx_server.start_loop();
    } catch (const std::exception & ex) {
        LOG_ERR("fyp_engine: server loop exception: %s\n", ex.what());
    } catch (...) {
        LOG_ERR("%s", "fyp_engine: server loop unknown exception\n");
    }
    // should_stop() reads this, so a waiting request returns 500 instead of hanging
    e->loop_done.store(true);
    return nullptr;
}

bool start_loop_thread(fyp_engine * e) {
    pthread_attr_t attr;
    if (pthread_attr_init(&attr) != 0) {
        return false;
    }
    pthread_attr_setstacksize(&attr, k_loop_stack_bytes);
    const int rc = pthread_create(&e->loop, &attr, loop_main, e);
    pthread_attr_destroy(&attr);
    e->loop_started = rc == 0;
    return e->loop_started;
}

void stop_loop(fyp_engine * e) {
    if (!e->loop_started) {
        return;
    }
    // start_loop() sets running = true on entry, so a terminate() that lands before the loop
    // starts would be lost; repeat it until the loop thread reports that it has returned.
    while (!e->loop_done.load()) {
        e->ctx_server.terminate();
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
    }
    pthread_join(e->loop, nullptr);
    e->loop_started = false;
}

}  // namespace

extern "C" {

FYP_API fyp_engine * fyp_engine_load(int32_t argc, const char ** argv, char ** err_out) {
    if (err_out != nullptr) {
        *err_out = nullptr;
    }
    std::unique_ptr<fyp_engine> e;
    try {
        global_init();

        std::string why;
        if (!validate_args(argc, argv, why)) {
            set_err(err_out, why);
            return nullptr;
        }

        e = std::make_unique<fyp_engine>();

        // common_params_parse takes char **; give it private copies
        std::vector<std::string> storage(argv, argv + argc);
        std::vector<char *>      cargv;
        cargv.reserve(storage.size() + 1);
        for (auto & s : storage) {
            cargv.push_back(s.data());
        }
        cargv.push_back(nullptr);
        e->args.assign(storage.begin() + 1, storage.end());

        bool parsed = false;
        const std::string parse_log = capture_stderr(
            [&]() { parsed = common_params_parse(argc, cargv.data(), e->params, LLAMA_EXAMPLE_SERVER); });
        if (!parsed) {
            std::string reason = trim(parse_log);
            if (reason.size() > 1000) {
                reason = reason.substr(0, 1000) + "...";
            }
            set_err(err_out, "invalid engine arguments" + (reason.empty() ? std::string() : ": " + reason));
            return nullptr;
        }

        common_params & params = e->params;

        // never download: only a local GGUF given with -m is allowed
        if (!params.model.url.empty() || !params.model.hf_repo.empty() || !params.model.docker_repo.empty() ||
            !params.mmproj.url.empty() || !params.speculative.draft.mparams.url.empty() ||
            !params.speculative.draft.mparams.hf_repo.empty()) {
            set_err(err_out, "remote models are not supported; pass a local -m <model.gguf>");
            return nullptr;
        }

        // --- llama_server(int argc, char ** argv) ---
        llama_numa_init(params.numa);

        // --- llama_server(common_params &, argc, argv, child) ---
        common_params_print_info(params, true);

        if (params.embedding && params.n_batch > params.n_ubatch) {
            SRV_WRN("embeddings enabled with n_batch (%d) > n_ubatch (%d)\n", params.n_batch, params.n_ubatch);
            SRV_WRN("setting n_batch = n_ubatch = %d to avoid assertion failure\n", params.n_ubatch);
            params.n_batch = params.n_ubatch;
        }

        if (params.n_parallel < 0) {
            SRV_TRC("%s", "n_parallel is set to auto, using n_parallel = 4 and kv_unified = true\n");
            params.n_parallel = 4;
            params.kv_unified = true;
        }

        const bool ctx_pool_auto_sized = params.kv_unified_per_slot > 0 && params.n_ctx == 0 &&
                                         (uint32_t) params.fit_params_min_ctx != UINT32_MAX;
        if (ctx_pool_auto_sized) {
            params.n_ctx = params.n_parallel * params.kv_unified_per_slot;
            SRV_INF("--kv-unified-per-slot: sizing KV pool to n_parallel * kv_unified_per_slot = %d * %d = %d\n",
                    params.n_parallel, params.kv_unified_per_slot, params.n_ctx);
        }

        auto model_name = params.model.get_name();
        if (params.model_alias.empty() && !model_name.empty()) {
            params.model_alias.insert(model_name);
        }

        // routes are registered before load_model(), as in server.cpp (sleep callback order)
        e->routes = std::make_unique<server_routes>(params, e->ctx_server);

        // single-model mode, not run by CLI: server.cpp applies the (empty) models handler here.
        // With a local -m and no remote flags this resolves nothing and downloads nothing.
        {
            common_models_handler models_handler;
            common_models_handler_apply(models_handler, params);
        }

        if (!e->ctx_server.load_model(params)) {
            set_err(err_out, "failed to load model: " + params.model.path);
            e->routes.reset();
            return nullptr;
        }

        e->routes->update_meta(e->ctx_server);
        SRV_INF("%s", "model loaded\n");

        if (!start_loop_thread(e.get())) {
            set_err(err_out, "failed to start the server loop thread");
            e->routes.reset();
            return nullptr;
        }

        return e.release();
    } catch (const std::exception & ex) {
        set_err(err_out, std::string("load failed: ") + ex.what());
    } catch (...) {
        set_err(err_out, "load failed: unknown exception");
    }
    if (e) {
        try {
            stop_loop(e.get());
            e->routes.reset();
            e.reset();
        } catch (...) {
            // swallow: nothing may cross the C boundary
        }
    }
    return nullptr;
}

FYP_API char * fyp_engine_chat(fyp_engine * e, const char * request_json, int32_t * status_out) {
    int32_t     status = 500;
    std::string out;
    try {
        if (e == nullptr || request_json == nullptr) {
            out = error_body("engine or request is NULL", ERROR_TYPE_INVALID_REQUEST, status);
        } else {
            out = call_locked(e, e->routes->post_chat_completions, "/v1/chat/completions", request_json, status);
        }
    } catch (...) {
        status = 500;
        out    = "{\"error\":{\"code\":500,\"message\":\"unknown error\",\"type\":\"server_error\"}}";
    }
    if (status_out != nullptr) {
        *status_out = status;
    }
    return dup_cstr(out);
}

FYP_API char * fyp_engine_apply_template(fyp_engine * e, const char * request_json) {
    int32_t     status = 500;
    std::string out;
    try {
        if (e == nullptr || request_json == nullptr) {
            out = error_body("engine or request is NULL", ERROR_TYPE_INVALID_REQUEST, status);
        } else {
            out = call_locked(e, e->routes->post_apply_template, "/apply-template", request_json, status);
        }
    } catch (...) {
        out = "{\"error\":{\"code\":500,\"message\":\"unknown error\",\"type\":\"server_error\"}}";
    }
    return dup_cstr(out);
}

FYP_API char * fyp_engine_props(fyp_engine * e) {
    if (e == nullptr) {
        return nullptr;
    }
    try {
        int32_t     status = 500;
        std::string body;
        {
            std::lock_guard<std::mutex> lock(e->mu);
            body = run_handler(e, e->routes->get_props, "/props", "", status);
        }
        json props = json::parse(body);
        if (status == 200 && props.is_object()) {
            if (props.contains("default_generation_settings") &&
                props["default_generation_settings"].contains("n_ctx")) {
                props["n_ctx"] = props["default_generation_settings"]["n_ctx"];
            }
            props["engine_args"] = e->args;
        }
        return dup_cstr(props.dump());
    } catch (...) {
        return nullptr;
    }
}

FYP_API char * fyp_engine_info(void) {
    try {
        json info = json::object();
        info["engine_version"]     = FYP_ENGINE_VERSION;
        info["llama_commit"]       = llama_commit();
        info["llama_build_number"] = llama_build_number();
        info["build_info"]         = llama_build_info();
        info["build_flags"]        = FYP_BUILD_FLAGS;
        info["compiler"]           = llama_compiler();
        info["build_target"]       = llama_build_target();
        info["system_info"]        = llama_print_system_info();
        return dup_cstr(info.dump());
    } catch (...) {
        return nullptr;
    }
}

FYP_API char * fyp_sha256_file(const char * path) {
    if (path == nullptr) {
        return nullptr;
    }
    FILE * f = nullptr;
    try {
        // allocated before fopen, so a bad_alloc cannot leak the FILE *
        std::vector<unsigned char> buf(1 << 20);
        f = std::fopen(path, "rb");
        if (f == nullptr) {
            return nullptr;
        }
        sha256_t ctx;
        sha256_init(&ctx);
        bool ok = true;
        while (true) {
            const size_t n = std::fread(buf.data(), 1, buf.size(), f);
            if (n > 0) {
                sha256_update(&ctx, buf.data(), n);
            }
            if (n < buf.size()) {
                ok = std::ferror(f) == 0;
                break;
            }
        }
        std::fclose(f);
        f = nullptr;
        if (!ok) {
            return nullptr;
        }
        unsigned char digest[SHA256_DIGEST_SIZE];
        sha256_final(&ctx, digest);
        static const char * hex = "0123456789abcdef";
        char out[SHA256_DIGEST_SIZE * 2 + 1];
        for (int i = 0; i < SHA256_DIGEST_SIZE; ++i) {
            out[2 * i]     = hex[digest[i] >> 4];
            out[2 * i + 1] = hex[digest[i] & 0x0f];
        }
        out[SHA256_DIGEST_SIZE * 2] = '\0';
        return dup_cstr(out);
    } catch (...) {
        if (f != nullptr) {
            std::fclose(f);
        }
        return nullptr;
    }
}

FYP_API void fyp_engine_cancel(fyp_engine * e) {
    if (e != nullptr) {
        e->cancel.store(true);
    }
}

FYP_API void fyp_engine_free(fyp_engine * e) {
    if (e == nullptr) {
        return;
    }
    try {
        // closing first: a request that wins `mu` ahead of free returns 499 without running
        e->closing.store(true);
        e->cancel.store(true);
        {
            // waits for an in-flight request to observe the cancel flag and return
            std::lock_guard<std::mutex> lock(e->mu);
            stop_loop(e);
            e->routes.reset();
        }
        delete e;  // ~server_context frees the model and the llama_context
    } catch (const std::exception & ex) {
        LOG_ERR("fyp_engine_free: %s\n", ex.what());
    } catch (...) {
        LOG_ERR("%s", "fyp_engine_free: unknown exception\n");
    }
}

FYP_API void fyp_string_free(char * s) {
    std::free(s);
}

}  // extern "C"
