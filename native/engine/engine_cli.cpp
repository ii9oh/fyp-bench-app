// engine_cli: host-only driver for the fyp_* C API (parity and reload tests on the Mac).
//
//   engine_cli info
//   engine_cli template <model> <requests.jsonl> [engine args...]          -> stdout JSONL
//   engine_cli chat     <model> <requests.jsonl> <out.jsonl> [engine args...]
//   engine_cli reload   <model> <n> [engine args...]
//   engine_cli cancel   <model> [engine args...]
//   engine_cli badargs  <model>
//
// requests.jsonl rows are {"item_id", ..., "body": {...runner.py body...}}; a row without "body"
// is used as the body itself (item_id = line number). Engine args default to the Mac reference
// (HARNESS scripts/mac_server.sh): -c 4096 --jinja -ngl 99.
//
// chat writes one line per request:
//   {"item_id": ..., "status": 200, "wall_ms": 123.4, "response": <full response JSON, verbatim>}
// and <out.jsonl>.meta.json with engine info, props, args and load time.
//
// Only the C API in fyp_engine.h touches the engine; common_json is used for file I/O.

#include "fyp_engine.h"

#include "json.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <string>
#include <thread>
#include <vector>

using json = common_json;

namespace {

double now_ms() {
    using namespace std::chrono;
    return duration<double, std::milli>(steady_clock::now().time_since_epoch()).count();
}

std::string take(char * s) {
    std::string out = s != nullptr ? s : "";
    fyp_string_free(s);
    return out;
}

std::vector<std::string> engine_argv(const std::string & model, int argc, char ** argv, int first) {
    std::vector<std::string> a = {"llama-server", "-m", model};
    if (first < argc) {
        for (int i = first; i < argc; ++i) {
            a.emplace_back(argv[i]);
        }
    } else {
        for (const char * x : {"-c", "4096", "--jinja", "-ngl", "99"}) {
            a.emplace_back(x);
        }
    }
    return a;
}

fyp_engine * load(const std::vector<std::string> & args, double * load_ms) {
    std::vector<const char *> c;
    for (const auto & s : args) {
        c.push_back(s.c_str());
    }
    std::string joined;
    for (size_t i = 1; i < args.size(); ++i) {
        joined += (i > 1 ? " " : "") + args[i];
    }
    std::fprintf(stderr, "engine_cli: load %s\n", joined.c_str());
    char *     err = nullptr;
    const double t0 = now_ms();
    fyp_engine * e  = fyp_engine_load((int32_t) c.size(), c.data(), &err);
    if (load_ms != nullptr) {
        *load_ms = now_ms() - t0;
    }
    if (e == nullptr) {
        std::fprintf(stderr, "engine_cli: load failed: %s\n", err != nullptr ? err : "(no message)");
    }
    fyp_string_free(err);
    return e;
}

struct request_row {
    json        item_id;
    std::string body;
};

bool read_requests(const std::string & path, std::vector<request_row> & rows) {
    std::ifstream in(path);
    if (!in) {
        std::fprintf(stderr, "engine_cli: cannot open %s\n", path.c_str());
        return false;
    }
    std::string line;
    size_t      n = 0;
    while (std::getline(in, line)) {
        ++n;
        if (line.find_first_not_of(" \t\r\n") == std::string::npos) {
            continue;
        }
        try {
            json row = json::parse(line);
            request_row r;
            if (row.contains("body")) {
                r.item_id = row.contains("item_id") ? row["item_id"] : json((int64_t) n);
                r.body    = row["body"].dump();
            } else {
                r.item_id = json((int64_t) n);
                r.body    = line;
            }
            rows.push_back(std::move(r));
        } catch (const std::exception & ex) {
            std::fprintf(stderr, "engine_cli: %s:%zu: bad JSON: %s\n", path.c_str(), n, ex.what());
            return false;
        }
    }
    return true;
}

std::string short_summary(const std::string & response) {
    try {
        json r = json::parse(response);
        if (r.contains("error")) {
            return "error: " + r["error"].dump();
        }
        const json & ch    = r["choices"][0];
        std::string  text  = ch["message"].value("content", std::string());
        std::string  fin   = ch.value("finish_reason", std::string());
        const json & t     = r["timings"];
        char         buf[256];
        std::snprintf(buf, sizeof(buf), "finish=%s prompt_n=%lld predicted_n=%lld prompt_ms=%.1f predicted_ms=%.1f",
                      fin.c_str(), (long long) t.value("prompt_n", (int64_t) -1),
                      (long long) t.value("predicted_n", (int64_t) -1), t.value("prompt_ms", -1.0),
                      t.value("predicted_ms", -1.0));
        if (text.size() > 60) {
            text = text.substr(0, 60) + "...";
        }
        for (auto & c : text) {
            if (c == '\n') {
                c = ' ';
            }
        }
        return std::string(buf) + " text=\"" + text + "\"";
    } catch (const std::exception & ex) {
        return std::string("unparseable response: ") + ex.what();
    }
}

int cmd_info() {
    std::printf("%s\n", take(fyp_engine_info()).c_str());
    return 0;
}

int cmd_template(int argc, char ** argv) {
    if (argc < 4) {
        std::fprintf(stderr, "usage: engine_cli template <model> <requests.jsonl> [engine args...]\n");
        return 2;
    }
    std::vector<request_row> rows;
    if (!read_requests(argv[3], rows)) {
        return 1;
    }
    fyp_engine * e = load(engine_argv(argv[2], argc, argv, 4), nullptr);
    if (e == nullptr) {
        return 1;
    }
    for (const auto & r : rows) {
        const std::string out = take(fyp_engine_apply_template(e, r.body.c_str()));
        std::printf("{\"item_id\":%s,\"response\":%s}\n", r.item_id.dump().c_str(), out.c_str());
    }
    fyp_engine_free(e);
    return 0;
}

int cmd_chat(int argc, char ** argv) {
    if (argc < 5) {
        std::fprintf(stderr, "usage: engine_cli chat <model> <requests.jsonl> <out.jsonl> [engine args...]\n");
        return 2;
    }
    const std::string model = argv[2];
    const std::string out_path = argv[4];
    std::vector<request_row> rows;
    if (!read_requests(argv[3], rows)) {
        return 1;
    }
    const auto args    = engine_argv(model, argc, argv, 5);
    double     load_ms = 0;
    fyp_engine * e     = load(args, &load_ms);
    if (e == nullptr) {
        return 1;
    }

    {
        json meta = json::object();
        meta["engine_info"] = json::parse(take(fyp_engine_info()));
        const std::string props = take(fyp_engine_props(e));
        meta["props"]       = props.empty() ? json() : json::parse(props);
        meta["argv"]        = args;
        meta["load_ms"]     = load_ms;
        meta["model_sha256"] = take(fyp_sha256_file(model.c_str()));
        std::ofstream m(out_path + ".meta.json");
        m << meta.dump(2) << "\n";
    }

    std::ofstream out(out_path, std::ios::trunc);
    if (!out) {
        std::fprintf(stderr, "engine_cli: cannot write %s\n", out_path.c_str());
        fyp_engine_free(e);
        return 1;
    }
    int n_fail = 0;
    for (size_t i = 0; i < rows.size(); ++i) {
        const auto & r      = rows[i];
        int32_t      status = 0;
        const double t0     = now_ms();
        const std::string resp = take(fyp_engine_chat(e, r.body.c_str(), &status));
        const double wall   = now_ms() - t0;
        if (status != 200) {
            ++n_fail;
        }
        char wall_buf[64];
        std::snprintf(wall_buf, sizeof(wall_buf), "%.3f", wall);
        out << "{\"item_id\":" << r.item_id.dump() << ",\"status\":" << status << ",\"wall_ms\":" << wall_buf
            << ",\"response\":" << (resp.empty() ? "null" : resp) << "}\n";
        out.flush();
        std::fprintf(stderr, "engine_cli: [%zu/%zu] %s status=%d wall_ms=%.0f %s\n", i + 1, rows.size(),
                     r.item_id.dump().c_str(), status, wall, short_summary(resp).c_str());
    }
    fyp_engine_free(e);
    std::fprintf(stderr, "engine_cli: chat done, %zu requests, %d non-200\n", rows.size(), n_fail);
    return n_fail == 0 ? 0 : 1;
}

const char * k_short_body =
    "{\"messages\":[{\"role\":\"user\",\"content\":\"Reply with one word: hello.\"}],"
    "\"max_tokens\":8,\"temperature\":0.0,\"seed\":0,\"cache_prompt\":false,"
    "\"chat_template_kwargs\":{\"date_string\":\"26 Jul 2024\"}}";

int cmd_reload(int argc, char ** argv) {
    if (argc < 4) {
        std::fprintf(stderr, "usage: engine_cli reload <model> <n> [engine args...]\n");
        return 2;
    }
    const int  n    = std::atoi(argv[3]);
    const auto args = engine_argv(argv[2], argc, argv, 4);
    int        n_pass = 0;
    std::string first_content;
    bool       all_same = true;
    for (int i = 0; i < n; ++i) {
        double       load_ms = 0;
        fyp_engine * e       = load(args, &load_ms);
        if (e == nullptr) {
            std::printf("reload %d/%d: FAIL (load)\n", i + 1, n);
            continue;
        }
        int32_t      status = 0;
        const double t0     = now_ms();
        const std::string resp = take(fyp_engine_chat(e, k_short_body, &status));
        const double chat_ms = now_ms() - t0;
        const double t1      = now_ms();
        fyp_engine_free(e);
        const double free_ms = now_ms() - t1;

        std::string content;
        bool        ok = status == 200;
        try {
            json r  = json::parse(resp);
            content = r["choices"][0]["message"].value("content", std::string());
            ok      = ok && r.contains("timings");
        } catch (...) {
            ok = false;
        }
        ok = ok && !content.empty();
        if (i == 0) {
            first_content = content;
        } else if (content != first_content) {
            all_same = false;
        }
        n_pass += ok ? 1 : 0;
        std::printf("reload %d/%d: %s load_ms=%.0f chat_ms=%.0f free_ms=%.0f status=%d content=%s\n", i + 1, n,
                    ok ? "PASS" : "FAIL", load_ms, chat_ms, free_ms, status, json(content).dump().c_str());
        std::fflush(stdout);
    }
    const bool pass = n_pass == n && all_same;
    std::printf("reload: %s (%d/%d passed, outputs %s)\n", pass ? "PASS" : "FAIL", n_pass, n,
                all_same ? "identical" : "DIFFER");
    return pass ? 0 : 1;
}

int cmd_cancel(int argc, char ** argv) {
    if (argc < 3) {
        std::fprintf(stderr, "usage: engine_cli cancel <model> [engine args...]\n");
        return 2;
    }
    fyp_engine * e = load(engine_argv(argv[2], argc, argv, 3), nullptr);
    if (e == nullptr) {
        return 1;
    }
    const char * long_body =
        "{\"messages\":[{\"role\":\"user\",\"content\":\"Count from 1 to 2000, one number per line.\"}],"
        "\"max_tokens\":4000,\"temperature\":0.0,\"seed\":0,\"cache_prompt\":false,"
        "\"chat_template_kwargs\":{\"date_string\":\"26 Jul 2024\"}}";
    std::atomic<bool> done{false};
    std::thread canceller([&]() {
        std::this_thread::sleep_for(std::chrono::seconds(2));
        if (!done.load()) {
            std::fprintf(stderr, "engine_cli: cancelling\n");
            fyp_engine_cancel(e);
        }
    });
    int32_t      status = 0;
    const double t0     = now_ms();
    const std::string resp = take(fyp_engine_chat(e, long_body, &status));
    const double wall   = now_ms() - t0;
    done.store(true);
    canceller.join();
    // the engine must still serve a normal request after a cancel
    int32_t           status2 = 0;
    const std::string resp2   = take(fyp_engine_chat(e, k_short_body, &status2));
    // a cancel issued while no request runs applies to the next request (it must not be lost),
    // and only to that one
    fyp_engine_cancel(e);
    int32_t           status3 = 0;
    const double      t3      = now_ms();
    const std::string resp3   = take(fyp_engine_chat(e, k_short_body, &status3));
    const double      wall3   = now_ms() - t3;
    int32_t           status4 = 0;
    const std::string resp4   = take(fyp_engine_chat(e, k_short_body, &status4));
    fyp_engine_free(e);
    const bool pass = status == 499 && status2 == 200 && status3 == 499 && wall3 < 100 && status4 == 200;
    std::printf("cancel: status=%d wall_ms=%.0f body=%s\n", status, wall, resp.c_str());
    std::printf("after cancel: status=%d %s\n", status2, short_summary(resp2).c_str());
    std::printf("early cancel: status=%d wall_ms=%.1f body=%s\n", status3, wall3, resp3.c_str());
    std::printf("after early cancel: status=%d %s\n", status4, short_summary(resp4).c_str());
    std::printf("cancel: %s\n", pass ? "PASS" : "FAIL");
    return pass ? 0 : 1;
}

// Arguments that would make llama.cpp's parser exit() the process must come back as a load error.
// If any of them exits, the final "badargs: PASS" line is never printed.
int cmd_badargs(int argc, char ** argv) {
    if (argc < 3) {
        std::fprintf(stderr, "usage: engine_cli badargs <model>\n");
        return 2;
    }
    const std::string model = argv[2];
    struct bad_case {
        std::vector<std::string> extra;
        const char *             env;     // set to "bad" for this case
        const char *             expect;  // substring of the error
    };
    const std::vector<bad_case> cases = {
        {{"--help"}, nullptr, "not allowed"},
        {{"--list-devices"}, nullptr, "not allowed"},
        {{"--list_devices"}, nullptr, "not allowed"},
        {{"--cache_list"}, nullptr, "not allowed"},
        {{"--completion_bash"}, nullptr, "not allowed"},
        {{"--chat-template", "{% if %}"}, nullptr, "chat template is not supported"},
        {{"--chat_template", "{% if %}"}, nullptr, "chat template is not supported"},
        {{}, "LLAMA_ARG_CHAT_TEMPLATE", "LLAMA_ARG_CHAT_TEMPLATE"},
        {{"--no-such-flag"}, nullptr, "invalid argument: --no-such-flag"},
    };
    int n_pass = 0;
    for (const auto & c : cases) {
        std::vector<std::string> args = {"llama-server", "-m", model, "-c", "4096", "--jinja"};
        args.insert(args.end(), c.extra.begin(), c.extra.end());
        if (c.env != nullptr) {
            setenv(c.env, "bad", 1);
        }
        std::vector<const char *> cargs;
        std::string               joined;
        for (const auto & a : args) {
            cargs.push_back(a.c_str());
        }
        for (size_t i = 3; i < args.size(); ++i) {
            joined += (i > 3 ? " " : "") + args[i];
        }
        char *       err = nullptr;
        fyp_engine * e   = fyp_engine_load((int32_t) cargs.size(), cargs.data(), &err);
        if (c.env != nullptr) {
            unsetenv(c.env);
        }
        const std::string msg = err != nullptr ? err : "";
        fyp_string_free(err);
        const bool ok = e == nullptr && msg.find(c.expect) != std::string::npos;
        if (e != nullptr) {
            fyp_engine_free(e);
        }
        n_pass += ok ? 1 : 0;
        std::printf("badargs [%s%s%s]: %s err=%s\n", c.env != nullptr ? c.env : "", c.env != nullptr ? "=bad " : "",
                    joined.c_str(), ok ? "PASS" : "FAIL", json(msg).dump().c_str());
        std::fflush(stdout);
    }
    const bool pass = n_pass == (int) cases.size();
    std::printf("badargs: %s (%d/%zu)\n", pass ? "PASS" : "FAIL", n_pass, cases.size());
    return pass ? 0 : 1;
}

}  // namespace

int main(int argc, char ** argv) {
    const std::string mode = argc > 1 ? argv[1] : "";
    try {
        if (mode == "info") {
            return cmd_info();
        }
        if (mode == "template") {
            return cmd_template(argc, argv);
        }
        if (mode == "chat") {
            return cmd_chat(argc, argv);
        }
        if (mode == "reload") {
            return cmd_reload(argc, argv);
        }
        if (mode == "cancel") {
            return cmd_cancel(argc, argv);
        }
        if (mode == "badargs") {
            return cmd_badargs(argc, argv);
        }
    } catch (const std::exception & ex) {
        std::fprintf(stderr, "engine_cli: %s\n", ex.what());
        return 1;
    }
    std::fprintf(stderr,
                 "usage: engine_cli info\n"
                 "       engine_cli template <model> <requests.jsonl> [engine args...]\n"
                 "       engine_cli chat <model> <requests.jsonl> <out.jsonl> [engine args...]\n"
                 "       engine_cli reload <model> <n> [engine args...]\n"
                 "       engine_cli cancel <model> [engine args...]\n"
                 "       engine_cli badargs <model>\n"
                 "default engine args: -c 4096 --jinja -ngl 99\n");
    return 2;
}
