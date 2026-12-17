// fyp_engine: llama.cpp's own server (server_context + server_routes) run in-process, no HTTP.
//
// The engine feeds the exact /v1/chat/completions request body to the same route handler that
// llama-server uses, so the response matches llama-server by construction (docs/DESIGN.md D1,
// ADR 0002). Pinned llama.cpp commit: 5e03bdd.
//
// Contract for every function:
//   - No C++ exception and no exit() crosses this boundary. Failures come back as NULL or as
//     an error JSON body with a non-2xx status.
//   - Every returned char * is malloc'd by the engine and must be released with fyp_string_free.
//   - fyp_engine_load / fyp_engine_chat / fyp_engine_apply_template block; call them from a
//     background thread (a worker isolate in Dart). fyp_engine_cancel may be called from any
//     thread at any time before fyp_engine_free is entered.
//   - fyp_engine_free must not run concurrently with any other fyp_engine_* call on the same
//     engine except fyp_engine_cancel, and no call on the engine may start once free has been
//     entered. (A request already running when free is entered is cancelled and waited for.)
//   - On Android and iOS (no debugger attached) the engine routes the process's stdout/stderr,
//     where llama.cpp writes all of its logs, to logcat / os_log (tag/category "fyp_engine").
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FYP_API __attribute__((visibility("default"))) __attribute__((used))

typedef struct fyp_engine fyp_engine;

// argv[0] is ignored ("llama-server"); the rest is the reference CLI, e.g.
//   {"llama-server", "-m", "/abs/model.gguf", "-c", "4096", "-t", "8", "--jinja"}   (Android)
//   {"llama-server", "-m", "/abs/model.gguf", "-c", "4096", "-ngl", "99", "--jinja"} (iOS, Mac)
// Returns NULL on failure; then *err_out (if err_out is not NULL) receives a malloc'd message,
// including llama.cpp's own reason when its argument parser rejects argv.
FYP_API fyp_engine * fyp_engine_load(int32_t argc, const char ** argv, char ** err_out);

// request_json: the exact runner.py body. Returns the /v1/chat/completions response JSON
// (or {"error": {...}}), with the HTTP-equivalent status in *status_out (200 on success,
// 400 bad request, 499 cancelled, 500 server error, including "server loop stopped" if the
// engine's server loop thread has died; the engine must then be freed).
FYP_API char * fyp_engine_chat(fyp_engine * e, const char * request_json, int32_t * status_out);

// Same body as fyp_engine_chat; returns {"prompt": "..."} exactly like POST /apply-template,
// or {"error": {...}}. Used for prompt parity checks.
FYP_API char * fyp_engine_apply_template(fyp_engine * e, const char * request_json);

// GET /props of the loaded model, plus "n_ctx" (slot context) and "engine_args" at top level.
FYP_API char * fyp_engine_props(fyp_engine * e);

// {"engine_version", "llama_commit", "build_info", "build_flags", "compiler", "build_target",
//  "system_info"}. Does not need a loaded model.
FYP_API char * fyp_engine_info(void);

// SHA-256 of a file as lowercase hex (llama.cpp vendor/hash), or NULL if it cannot be read.
FYP_API char * fyp_sha256_file(const char * path);

// Cancels one request: the one running now (the server polls about once per second), or, if
// none is running, the next fyp_engine_chat / fyp_engine_apply_template, which then returns 499
// at once. The cancel is consumed when that request returns, so the request after it runs
// normally. Calling it twice before a request still cancels only one request.
FYP_API void fyp_engine_cancel(fyp_engine * e);

// Cancels any in-flight request, stops the server loop and frees the model and context.
FYP_API void fyp_engine_free(fyp_engine * e);

FYP_API void fyp_string_free(char * s);

#ifdef __cplusplus
}
#endif
