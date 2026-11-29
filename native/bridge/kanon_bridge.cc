// KanonIME Node-API bridge (embedded Mozc, no IPC).
// Mozc pinned at b9c3fcbd6d76b19649ef572324fa9da2559bc18e.
// Logs op/status/lengths, never text content.
#include <node_api.h>

#include <algorithm>
#include <atomic>
#include <cassert>
#include <chrono>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "absl/strings/string_view.h"
#include "base/system_util.h"
#include "composer/composer.h"
#include "composer/key_parser.h"
#include "composer/query.h"
#include "composer/table.h"
#include "data_manager/oss/oss_data_manager.h"
#include "dictionary/dictionary_interface.h"
#include "dictionary/dictionary_token.h"
#include "dictionary_corrector.h"
#include "engine/engine.h"
#include "engine/modules.h"
#include "engine/supplemental_model_interface.h"
#include "protocol/commands.pb.h"
#include "request/conversion_request.h"
#include "session/session_handler.h"
#include "transliteration/transliteration.h"
#include "typing_corrector.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#include <hilog/log.h>

namespace {

constexpr unsigned int kLogDomain = 0xFF00;

std::unique_ptr<mozc::SessionHandler> g_handler;
uint64_t g_session_id = 0;
std::mutex g_session_mutex;

// Set by the app for each key: on only for Japanese QWERTY in a sentence field
// with the 押し間違いの補正 setting on. Flick input also reaches Mozc as romaji,
// so QWERTY neighbours must not be applied to it.
std::atomic<bool> g_typing_correction{false};

constexpr kanon::TypingModel::Entry kQwertyTypingModel[] = {
#include "typing_model_qwerty_mobile.inc"
};

class MozcReadingDictionary : public kanon::ReadingDictionary {
 public:
  explicit MozcReadingDictionary(const mozc::dictionary::DictionaryInterface& dict)
      : dict_(dict) {}

  bool HasPredictive(std::string_view reading) const override {
    FirstKey callback;
    dict_.LookupPredictive(absl::string_view(reading.data(), reading.size()), &callback);
    return callback.found;
  }

  int BestPredictiveCost(std::string_view reading) const override {
    BestCost callback;
    dict_.LookupPredictive(absl::string_view(reading.data(), reading.size()), &callback);
    return callback.cost;
  }

 private:
  using Callback = mozc::dictionary::DictionaryInterface::Callback;

  class FirstKey : public Callback {
   public:
    ResultType OnKey(absl::string_view) override {
      found = true;
      return TRAVERSE_DONE;
    }

    bool found = false;
  };

  class BestCost : public Callback {
   public:
    ResultType OnKey(absl::string_view) override {
      // DictionaryImpl can continue with another dictionary after TRAVERSE_DONE.
      return tokens_ >= kMaxPredictiveTokens ? TRAVERSE_DONE : TRAVERSE_CONTINUE;
    }

    ResultType OnToken(absl::string_view, absl::string_view,
                       mozc::dictionary::Token token) override {
      cost = std::min(cost, token.cost);
      return ++tokens_ >= kMaxPredictiveTokens ? TRAVERSE_DONE : TRAVERSE_CONTINUE;
    }

    int cost = kNoWord;

   private:
    // Bound token decoding for very common prefixes.
    static constexpr int kMaxPredictiveTokens = 64;
    int tokens_ = 0;
  };

  const mozc::dictionary::DictionaryInterface& dict_;
};

// Mozc asks this model for corrected readings during prediction
// (DictionaryPredictor::AggregateTypingCorrectedResultsForMixedConversion),
// looks each one up in the dictionary and adds the words as candidates.
class KanonSupplementalModel : public mozc::engine::SupplementalModelInterface {
 public:
  KanonSupplementalModel() : model_(kQwertyTypingModel) {}

  void SetDictionary(const mozc::dictionary::DictionaryInterface* dict) { dict_ = dict; }

  std::optional<std::vector<mozc::composer::TypeCorrectedQuery>> CorrectComposition(
      const mozc::ConversionRequest& request) const override {
    if (!g_typing_correction.load()) return std::nullopt;
    std::vector<mozc::composer::TypeCorrectedQuery> queries;
    const std::string raw = request.composer().GetRawString();
    const std::vector<kanon::RomajiCorrection> corrections = kanon::CorrectRomaji(model_, raw);
    const bool check_dictionary = dict_ && raw.size() >= 3 &&
                                  raw.size() <= kanon::kMaxCorrectionInput;
    if (corrections.empty() && !check_dictionary) return queries;

    std::lock_guard<std::mutex> lock(mutex_);
    const auto table = tables_.GetTable(request.request(), request.config());
    if (!table) return queries;
    // Only when the whole composition is this romaji, typed at its end; a
    // reading from kana keys, pasted text or a moved cursor is left alone.
    const auto to_reading = [&](std::string_view romaji) {
      return ToReading(table, request, romaji);
    };
    if (to_reading(raw) != request.key()) return queries;
    const auto add_query = [&](std::string reading, int replaced_keys, int gain) {
      mozc::composer::TypeCorrectedQuery query;
      query.correction = std::move(reading);
      query.type = mozc::composer::TypeCorrectedQuery::CORRECTION;
      // Mozc scores in log10 and adds -1150 * bias to the word cost. A
      // correction is never ranked above what was typed for its own sake:
      // replacing a key costs kKeyCost, and only part of it is refunded by
      // how much more likely the corrected romaji is.
      constexpr int kKeyCost = 2300;  // about 1 slip in 100 keys
      const int penalty = std::max(0, kKeyCost * replaced_keys - gain);
      query.score = static_cast<float>(gain) / 1150.0f;
      query.bias = -static_cast<float>(penalty) / 1150.0f;
      queries.push_back(std::move(query));
    };
    for (const auto& correction : corrections) {
      std::string reading = to_reading(correction.romaji);
      if (reading.empty() || reading == request.key()) continue;
      add_query(std::move(reading), correction.replaced_keys, correction.gain);
    }
    if (check_dictionary) {
      auto dictionary_corrections =
          kanon::CorrectByDictionary(model_, MozcReadingDictionary(*dict_), to_reading, raw);
      for (auto& correction : dictionary_corrections) {
        const bool queued = std::any_of(queries.begin(), queries.end(), [&](const auto& query) {
          return query.correction == correction.reading;
        });
        if (!queued) add_query(std::move(correction.reading), 1, correction.gain);
      }
    }
    return queries;
  }

 private:
  static std::string ToReading(std::shared_ptr<const mozc::composer::Table> table,
                               const mozc::ConversionRequest& request, std::string_view romaji) {
    mozc::composer::Composer composer(std::move(table), request.request(), request.config());
    composer.SetInputMode(mozc::transliteration::HIRAGANA);
    for (char c : romaji) composer.InsertCharacter(std::string(1, c));
    return composer.GetQueryForPrediction();
  }

  const kanon::TypingModel model_;
  const mozc::dictionary::DictionaryInterface* dict_ = nullptr;
  mutable std::mutex mutex_;
  mutable mozc::composer::TableManager tables_;
};

std::string EscapeJson(const std::string& s) {
  std::string out;
  out.reserve(s.size());
  for (char c : s) {
    switch (c) {
      case '\\': out += "\\\\"; break;
      case '"': out += "\\\""; break;
      case '\n': out += "\\n"; break;
      default:
        if (static_cast<unsigned char>(c) < 0x20) {
          constexpr char hex[] = "0123456789abcdef";
          out += "\\u00";
          out += hex[(static_cast<unsigned char>(c) >> 4) & 0xf];
          out += hex[static_cast<unsigned char>(c) & 0xf];
        } else {
          out += c;
        }
    }
  }
  return out;
}

bool Call(mozc::commands::Input& input, mozc::commands::Output* output) {
  input.set_id(g_session_id);
  input.mutable_config()->set_use_cascading_window(false);
  mozc::commands::Command command;
  *command.mutable_input() = input;
  if (!g_handler->EvalCommand(&command)) return false;
  if (output != nullptr) *output = command.output();
  return true;
}

bool ConfigureKeyboardRequest() {
  mozc::commands::Input input;
  input.set_type(mozc::commands::Input::SET_REQUEST);
  // Mix conversion and prediction for a touch keyboard. Desktop suggestions
  // restrict realtime conversion to one result, even for an ambiguous kana.
  auto* request = input.mutable_request();
  request->set_mixed_conversion(true);
  // Predict the next word after a commit (Mozc computes it inside the commit).
  request->set_zero_query_suggestion(true);
  request->set_candidate_page_size(20);
  request->set_is_a11y_talkback_enabled(true);
  request->set_crossing_edge_behavior(mozc::commands::Request::DO_NOTHING);
  return Call(input, nullptr);
}

// Mozc reads use_typing_correction from the stored config, not from each key,
// so it stays on; g_typing_correction decides per key.
bool EnableTypingCorrectionConfig() {
  mozc::commands::Input get;
  get.set_type(mozc::commands::Input::GET_CONFIG);
  mozc::commands::Output current;
  if (!Call(get, &current) || !current.has_config()) return false;
  if (current.config().use_typing_correction()) return true;
  mozc::commands::Input set;
  set.set_type(mozc::commands::Input::SET_CONFIG);
  *set.mutable_config() = current.config();
  set.mutable_config()->set_use_typing_correction(true);
  return Call(set, nullptr);
}

bool EnsureSession() {
  if (g_handler && g_session_id != 0) {
    // Session watchdog is disabled for the embedded engine. Do not run a global
    // cleanup command on every keystroke.
    return true;
  }
  // Startup timing, logged once per process: the cold start shows the keyboard
  // before this finishes, so each step is measured separately.
  using Clock = std::chrono::steady_clock;
  const auto elapsed_ms = [](Clock::time_point from) {
    return static_cast<long long>(
        std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - from).count());
  };
  auto step = Clock::now();
  auto data_manager = std::make_unique<mozc::oss::OssDataManager>();
  const long long data_ms = elapsed_ms(step);
  step = Clock::now();
  auto supplemental_model = std::make_unique<KanonSupplementalModel>();
  auto* model = supplemental_model.get();
  auto modules = mozc::engine::ModulesPresetBuilder()
                     .PresetSupplementalModel(std::move(supplemental_model))
                     .Build(std::move(data_manager));
  if (!modules.ok()) {
    OH_LOG_Print(LOG_APP, LOG_ERROR, kLogDomain, "KanonBridge", "Modules failed");
    return false;
  }
  model->SetDictionary(&(*modules)->GetDictionary());
  auto engine = mozc::Engine::CreateEngine(std::move(*modules));
  const long long engine_ms = elapsed_ms(step);
  if (!engine.ok()) {
    OH_LOG_Print(LOG_APP, LOG_ERROR, kLogDomain, "KanonBridge",
                 "CreateEngine failed");
    return false;
  }
  step = Clock::now();
  g_handler = std::make_unique<mozc::SessionHandler>(std::move(*engine));
  const long long handler_ms = elapsed_ms(step);
  step = Clock::now();
  mozc::commands::Input input;
  input.set_type(mozc::commands::Input::CREATE_SESSION);
  input.mutable_capability()->set_text_deletion(
      mozc::commands::Capability::DELETE_PRECEDING_TEXT);
  mozc::commands::Command command;
  *command.mutable_input() = input;
  g_handler->EvalCommand(&command);
  if (command.output().error_code() != mozc::commands::Output::SESSION_SUCCESS) {
    OH_LOG_Print(LOG_APP, LOG_ERROR, kLogDomain, "KanonBridge",
                 "CreateSession failed");
    g_handler.reset();
    return false;
  }
  g_session_id = command.output().id();
  const long long session_ms = elapsed_ms(step);
  step = Clock::now();
  if (!ConfigureKeyboardRequest()) {
    g_session_id = 0;
    g_handler.reset();
    return false;
  }
  if (!EnableTypingCorrectionConfig()) {
    OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, "KanonBridge", "typing correction config failed");
  }
  const long long request_ms = elapsed_ms(step);
  step = Clock::now();
  // Kanon feeds both kana flicks and QWERTY through a hiragana composition.
  mozc::commands::Input mode;
  mode.set_type(mozc::commands::Input::SEND_COMMAND);
  mode.mutable_command()->set_type(
      mozc::commands::SessionCommand::SWITCH_COMPOSITION_MODE);
  mode.mutable_command()->set_composition_mode(mozc::commands::HIRAGANA);
  Call(mode, nullptr);
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge",
               "init timing data=%{public}d engine=%{public}d handler=%{public}d "
               "session=%{public}d request=%{public}d mode=%{public}d",
               static_cast<int>(data_ms), static_cast<int>(engine_ms), static_cast<int>(handler_ms),
               static_cast<int>(session_ms), static_cast<int>(request_ms),
               static_cast<int>(elapsed_ms(step)));
  return true;
}

bool IsDeletable(const mozc::commands::CandidateWord& candidate) {
  const auto& attributes = candidate.attributes();
  return std::find(attributes.begin(), attributes.end(),
                   mozc::commands::DELETABLE) != attributes.end();
}

std::string OutputToJson(bool ok, const mozc::commands::Output& output) {
  std::string json = std::string("{\"ok\":") + (ok ? "true" : "false");
  std::string preedit;
  std::string focused_reading;
  for (const auto& seg : output.preedit().segment()) {
    preedit += seg.value();
    if (seg.annotation() == mozc::commands::Preedit::Segment::HIGHLIGHT) {
      focused_reading = seg.has_key() ? seg.key() : seg.value();
    }
  }
  json += ",\"focused_reading\":\"" + EscapeJson(focused_reading) + "\"";
  json += ",\"preedit_len\":" + std::to_string(preedit.size());
  json += ",\"preedit\":\"" + EscapeJson(preedit) + "\"";
  // Mozc reports a Unicode-character offset; ArkTS strings use UTF-16 units.
  size_t caret_utf16 = 0;
  size_t characters = 0;
  for (unsigned char byte : preedit) {
    if ((byte & 0xc0) == 0x80) continue;
    if (characters >= output.preedit().cursor()) break;
    caret_utf16 += byte >= 0xf0 ? 2 : 1;
    ++characters;
  }
  json += ",\"caret_utf16\":" + std::to_string(caret_utf16);
  json += ",\"segcount\":" +
          std::to_string(output.preedit().segment_size());
  const auto& all_candidates = output.all_candidate_words();
  if (all_candidates.has_focused_index() &&
      all_candidates.focused_index() < all_candidates.candidates_size()) {
    json += ",\"focused_id\":" + std::to_string(
        all_candidates.candidates(all_candidates.focused_index()).id());
  }
  json += ",\"ncand\":" + std::to_string(all_candidates.candidates_size() > 0 ?
      all_candidates.candidates_size() : output.candidate_window().candidate_size());
  json += ",\"candidates\":[";
  bool first = true;
  std::string candlens = ",\"candlens\":[";
  bool firstlen = true;
  // Send every candidate Mozc holds, not only the 20-candidate window page,
  // so the full list can show them all. Fall back to the window when Mozc
  // gives no full list.
  const auto& words = all_candidates.candidates();
  std::vector<const mozc::commands::CandidateWord*> listed;
  if (words.size() > 0) {
    for (const auto& word : words) listed.push_back(&word);
  }
  for (const auto& cand : output.candidate_window().candidate()) {
    if (words.size() > 0) break;
    if (!first) json += ",";
    first = false;
    const bool deletable = false;
    json += "{\"id\":" + std::to_string(cand.id()) + ",\"value\":\"" +
            EscapeJson(cand.value()) + "\",\"deletable\":" + (deletable ? "true" : "false") + "}";
    // REQ-07: 値ではなく長さ（バイト）のみを診断用に付ける。
    if (!firstlen) candlens += ",";
    firstlen = false;
    candlens += std::to_string(cand.value().size());
  }
  for (const auto* word : listed) {
    if (!first) json += ",";
    first = false;
    json += "{\"id\":" + std::to_string(word->id()) + ",\"value\":\"" +
            EscapeJson(word->value()) + "\",\"deletable\":" + (IsDeletable(*word) ? "true" : "false") + "}";
    if (!firstlen) candlens += ",";
    firstlen = false;
    candlens += std::to_string(word->value().size());
  }
  json += "]";
  json += candlens + "]";
  if (output.has_result()) {
    json += ",\"result\":\"" + EscapeJson(output.result().value()) + "\"";
  }
  if (output.has_deletion_range()) {
    json += ",\"deletion_offset\":" + std::to_string(output.deletion_range().offset());
    json += ",\"deletion_length\":" + std::to_string(output.deletion_range().length());
  }
  json += "}";
  return json;
}

std::string GetStringArg(napi_env env, napi_callback_info info, int index) {
  size_t argc = 2;
  napi_value argv[2];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  if ((int)argc <= index) return "";
  size_t len = 0;
  napi_get_value_string_utf8(env, argv[index], nullptr, 0, &len);
  std::string s(len, '\0');
  napi_get_value_string_utf8(env, argv[index], s.data(), len + 1, nullptr);
  return s;
}

napi_value ReturnString(napi_env env, const std::string& s) {
  napi_value v;
  napi_create_string_utf8(env, s.c_str(), s.size(), &v);
  return v;
}

napi_value BridgeInit(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  std::string profile = GetStringArg(env, info, 0);
  if (!profile.empty()) {
    mozc::SystemUtil::SetUserProfileDirectory(profile);
  }
  bool ok = EnsureSession();
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge", "init ok=%d",
               (int)ok);
  napi_value v;
  napi_get_boolean(env, ok, &v);
  return v;
}

napi_value BridgeConvert(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  std::string keys = GetStringArg(env, info, 0);
  mozc::commands::Output output;
  bool ok = false;
  if (EnsureSession()) {
    ok = true;
    for (size_t i = 0; i < keys.size() && ok; ++i) {
      mozc::commands::Input input;
      input.set_type(mozc::commands::Input::SEND_KEY);
      input.mutable_key()->set_key_code(keys[i]);
      input.set_request_suggestion(i + 1 == keys.size());
      ok = Call(input, &output);
    }
  }
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge",
               "convert ok=%d nkeys=%d ncand=%d", (int)ok, (int)keys.size(),
               ok ? output.candidate_window().candidate_size() : -1);
  return ReturnString(env, OutputToJson(ok, output));
}

napi_value BridgeSelect(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  size_t argc = 1;
  napi_value argv[1];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  int32_t id = 0;
  napi_get_value_int32(env, argv[0], &id);
  mozc::commands::Output output;
  mozc::commands::Input input;
  input.set_type(mozc::commands::Input::SEND_COMMAND);
  input.mutable_command()->set_type(
      mozc::commands::SessionCommand::SELECT_CANDIDATE);
  input.mutable_command()->set_id((uint32_t)id);
  bool ok = Call(input, &output);
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge", "select ok=%d",
               (int)ok);
  return ReturnString(env, OutputToJson(ok, output));
}

napi_value BridgeSubmit(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  mozc::commands::KeyEvent key;
  bool ok = false;
  mozc::commands::Output output;
  if (mozc::KeyParser::ParseKey("Enter", &key)) {
    mozc::commands::Input input;
    input.set_type(mozc::commands::Input::SEND_KEY);
    *input.mutable_key() = key;
    ok = Call(input, &output);
  }
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge", "submit ok=%d",
               (int)ok);
  return ReturnString(env, OutputToJson(ok, output));
}

napi_value BridgeSpace(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  (void)info;
  // 変換開始はSpaceキー＋request.is_a11y_talkback_enabled=trueで送る。
  // 素のSPACEキーではcandidate_list_visible_=falseのままcandidate_windowが
  // 埋まらない（session.cc IsPureSpaceKey / engine_converter.cc:178）。
  // 当方の候補バーは常時表示のため可視扱いが正当。副作用は候補への音声説明
  // 付与のみでJSON出力には使わない。
  mozc::commands::KeyEvent key;
  bool ok = false;
  mozc::commands::Output output;
  if (mozc::KeyParser::ParseKey("Space", &key)) {
    // 可視フラグはセッション単位のrequest_で保持されるため、先にSET_REQUESTを送る。
    // SET_REQUEST replaces the request; retain mixed prediction and page size.
    if (!ConfigureKeyboardRequest()) {
      return ReturnString(env, OutputToJson(false, output));
    }
    mozc::commands::Input input;
    input.set_type(mozc::commands::Input::SEND_KEY);
    *input.mutable_key() = key;
    ok = Call(input, &output);
  }
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge", "space ok=%d",
               (int)ok);
  return ReturnString(env, OutputToJson(ok, output));
}

// 先頭文節のみ確定し、残りは未確定のまま続ける（SUBMIT_CANDIDATE）。
// divergence注記：mobile向け部分確定。候補が無い状態では何も起きない。
napi_value BridgeSubmitCandidate(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  size_t argc = 1;
  napi_value argv[1];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  int32_t id = 0;
  napi_get_value_int32(env, argv[0], &id);
  mozc::commands::Output output;
  mozc::commands::Input input;
  input.set_type(mozc::commands::Input::SEND_COMMAND);
  input.mutable_command()->set_type(
      mozc::commands::SessionCommand::SUBMIT_CANDIDATE);
  input.mutable_command()->set_id((uint32_t)id);
  bool ok = Call(input, &output);
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge",
               "submitCandidate ok=%d",
               (int)ok);
  return ReturnString(env, OutputToJson(ok, output));
}

// セッション内Backspace（部分確定後の残り読みの削除用。reset＋再送しない）。
napi_value BridgeBackspace(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  (void)info;
  mozc::commands::KeyEvent key;
  bool ok = false;
  mozc::commands::Output output;
  if (mozc::KeyParser::ParseKey("Backspace", &key)) {
    mozc::commands::Input input;
    input.set_type(mozc::commands::Input::SEND_KEY);
    *input.mutable_key() = key;
    ok = Call(input, &output);
  }
  OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge",
               "backspace ok=%d",
               (int)ok);
  return ReturnString(env, OutputToJson(ok, output));
}

napi_value BridgeReset(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  (void)info;
  mozc::commands::Input input;
  input.set_type(mozc::commands::Input::SEND_COMMAND);
  input.mutable_command()->set_type(
      mozc::commands::SessionCommand::RESET_CONTEXT);
  bool ok = Call(input, nullptr);
  napi_value v;
  napi_get_boolean(env, ok, &v);
  return v;
}

bool Undo(mozc::commands::Output* output) {
  mozc::commands::Input input;
  input.set_type(mozc::commands::Input::SEND_COMMAND);
  input.mutable_command()->set_type(mozc::commands::SessionCommand::UNDO_OR_REWIND);
  return Call(input, output);
}

napi_value BridgeUndo(napi_env env, napi_callback_info info) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  (void)info;
  mozc::commands::Output output;
  const bool ok = g_handler && g_session_id != 0 && Undo(&output);
  return ReturnString(env, OutputToJson(ok, output));
}

// Normal typing uses this worker API. The synchronous exports remain for the
// diagnostic probe. Both paths share the same session lock.
struct AsyncOperation {
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  std::string operation;
  std::string text;
  int32_t candidate_id = 0;
  std::string json = "{\"ok\":false}";
};

std::string ExecuteOperation(const AsyncOperation& task) {
  std::lock_guard<std::mutex> lock(g_session_mutex);
  if (task.operation == "init") {
    if (!task.text.empty()) {
      mozc::SystemUtil::SetUserProfileDirectory(task.text);
    }
    return EnsureSession() ? "{\"ok\":true}" : "{\"ok\":false}";
  }
  mozc::commands::Output output;
  bool ok = false;
  if (!g_handler || g_session_id == 0) return OutputToJson(false, output);
  if (task.operation == "undo") {
    const bool undone = Undo(&output);
    return OutputToJson(undone, output);
  }
  if (task.operation == "deleteCandidate") {
    mozc::commands::Input input;
    input.set_type(mozc::commands::Input::SEND_COMMAND);
    input.mutable_command()->set_type(
        mozc::commands::SessionCommand::DELETE_CANDIDATE_FROM_HISTORY);
    input.mutable_command()->set_id(task.candidate_id);
    ok = Call(input, &output) && output.consumed();
    // DoNothing consumes the command without preedit. ConvertCancel returns
    // the reading and refreshed candidates, which may still include the word.
    if (ok && !output.has_preedit()) {
      return "{\"ok\":false,\"candidate_not_learned\":true}";
    }
    return OutputToJson(ok && output.has_preedit(), output);
  }
  if (task.operation == "convert") {
    ok = true;
    // candidate_id 1 defers all suggestions: the caller shows the preedit at
    // once and asks for candidates with "suggest" when no newer key is queued.
    const bool deferSuggestion = task.candidate_id == 1;
    for (size_t i = 0; i < task.text.size() && ok; ++i) {
      mozc::commands::Input input;
      input.set_type(mozc::commands::Input::SEND_KEY);
      input.mutable_key()->set_key_code(task.text[i]);
      // A flick/replay can contain several roman characters. Only compute
      // candidates after the last character; intermediate output is not shown.
      input.set_request_suggestion(!deferSuggestion && i + 1 == task.text.size());
      ok = Call(input, &output);
    }
  } else if (task.operation == "suggest" && task.text.size() == 1) {
    // A pending roman letter: moving the cursor would split it from the next
    // key, so delete it without suggestions and type it again with them.
    mozc::commands::KeyEvent key;
    if (!mozc::KeyParser::ParseKey("Backspace", &key)) return OutputToJson(false, output);
    mozc::commands::Input erase;
    erase.set_type(mozc::commands::Input::SEND_KEY);
    *erase.mutable_key() = key;
    erase.set_request_suggestion(false);
    ok = Call(erase, &output) && output.consumed();
    if (ok) {
      mozc::commands::Input retype;
      retype.set_type(mozc::commands::Input::SEND_KEY);
      retype.mutable_key()->set_key_code(task.text[0]);
      retype.set_request_suggestion(true);
      ok = Call(retype, &output);
    }
  } else if (task.operation == "suggest") {
    // Recompute candidates for the current composition without a key. Moving
    // the cursor to where it already is runs Mozc's suggestion for the
    // composition. It also starts a new composer chunk, so the caller sends it
    // only when the text before the cursor is complete kana, never a pending
    // roman consonant. candidate_id is the cursor in Unicode characters.
    mozc::commands::Input input;
    input.set_type(mozc::commands::Input::SEND_COMMAND);
    input.mutable_command()->set_type(mozc::commands::SessionCommand::MOVE_CURSOR);
    input.mutable_command()->set_cursor_position(static_cast<uint32_t>(task.candidate_id));
    ok = Call(input, &output) && output.consumed();
  } else if (task.operation == "literal") {
    // Whole UTF-8 text, not one SEND_KEY per byte. AS_IS retains punctuation
    // and other literal characters in the composition instead of committing.
    mozc::commands::Input input;
    input.set_type(mozc::commands::Input::SEND_KEY);
    auto* key = input.mutable_key();
    key->set_special_key(mozc::commands::KeyEvent::TEXT_INPUT);
    key->set_key_string(task.text);
    key->set_input_style(mozc::commands::KeyEvent::AS_IS);
    input.set_request_suggestion(true);
    ok = Call(input, &output) && output.consumed();
  } else {
    mozc::commands::Input input;
    if (task.operation == "arrowLeft" || task.operation == "arrowRight") {
      // Software arrows move the composing cursor or resize a conversion
      // segment, according to Mozc's current state in the same session.
      input.set_type(mozc::commands::Input::SEND_KEY);
      input.mutable_key()->set_special_key(task.operation == "arrowLeft" ?
          mozc::commands::KeyEvent::VIRTUAL_LEFT :
          mozc::commands::KeyEvent::VIRTUAL_RIGHT);
    } else if (task.operation == "space" || task.operation == "submit" ||
        task.operation == "backspace") {
      if (task.operation == "space" && !ConfigureKeyboardRequest()) {
        return OutputToJson(false, output);
      }
      mozc::commands::KeyEvent key;
      const char* name = task.operation == "space" ? "Space" :
                         task.operation == "submit" ? "Enter" : "Backspace";
      if (!mozc::KeyParser::ParseKey(name, &key)) return OutputToJson(false, output);
      input.set_type(mozc::commands::Input::SEND_KEY);
      *input.mutable_key() = key;
    } else {
      input.set_type(mozc::commands::Input::SEND_COMMAND);
      if (task.operation == "selectCandidate" || task.operation == "submitCandidate" ||
          task.operation == "highlightCandidate") {
        const auto type = task.operation == "highlightCandidate" ?
            mozc::commands::SessionCommand::HIGHLIGHT_CANDIDATE :
            task.operation == "selectCandidate" ?
            mozc::commands::SessionCommand::SELECT_CANDIDATE :
            mozc::commands::SessionCommand::SUBMIT_CANDIDATE;
        input.mutable_command()->set_type(type);
        input.mutable_command()->set_id(static_cast<uint32_t>(task.candidate_id));
      } else if (task.operation == "reset") {
        input.mutable_command()->set_type(mozc::commands::SessionCommand::RESET_CONTEXT);
      } else if (task.operation == "submitReading") {
        // Keep an undo context for raw preedit without using the Enter key path.
        input.mutable_command()->set_type(mozc::commands::SessionCommand::SUBMIT);
      } else {
        return OutputToJson(false, output);
      }
    }
    ok = Call(input, &output);
  }
  if (ok && (task.operation == "arrowLeft" || task.operation == "arrowRight")) {
    // Width adjustment intentionally hides Mozc's desktop candidate window.
    // Re-highlight its current candidate to show the resized segment's list
    // without cycling candidates, committing text or changing the boundary.
    const auto& candidates = output.all_candidate_words();
    if (candidates.has_focused_index() &&
        candidates.focused_index() < candidates.candidates_size()) {
      mozc::commands::Input show;
      show.set_type(mozc::commands::Input::SEND_COMMAND);
      show.mutable_command()->set_type(
          mozc::commands::SessionCommand::HIGHLIGHT_CANDIDATE);
      show.mutable_command()->set_id(
          candidates.candidates(candidates.focused_index()).id());
      ok = Call(show, &output);
    }
  }
  return OutputToJson(ok, output);
}

void ExecuteAsync(napi_env env, void* data) {
  auto* task = static_cast<AsyncOperation*>(data);
  const auto start = std::chrono::steady_clock::now();
  try {
    task->json = ExecuteOperation(*task);
  } catch (...) {
    task->json = "{\"ok\":false}";
  }
  const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
      std::chrono::steady_clock::now() - start).count();
  if (elapsed >= 16) {
    OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, "KanonBridge",
                 "worker op=%{public}s duration_ms=%{public}lld",
                 task->operation.c_str(), static_cast<long long>(elapsed));
  }
}

void CompleteAsync(napi_env env, napi_status status, void* data) {
  std::unique_ptr<AsyncOperation> task(static_cast<AsyncOperation*>(data));
  if (status == napi_ok) {
    napi_resolve_deferred(env, task->deferred, ReturnString(env, task->json));
  } else {
    napi_value message;
    napi_value error;
    napi_create_string_utf8(env, "Native operation cancelled", NAPI_AUTO_LENGTH, &message);
    napi_create_error(env, nullptr, message, &error);
    napi_reject_deferred(env, task->deferred, error);
  }
  napi_delete_async_work(env, task->work);
}

napi_value BridgeExecuteAsync(napi_env env, napi_callback_info info) {
  auto task = std::make_unique<AsyncOperation>();
  task->operation = GetStringArg(env, info, 0);
  task->text = GetStringArg(env, info, 1);
  const auto& operation = task->operation;
  size_t argc = 3;
  napi_value argv[3];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  if (argc > 2) napi_get_value_int32(env, argv[2], &task->candidate_id);
  if (operation == "typingCorrection") {
    // Applied at once, not on a worker: queued workers may run out of order,
    // and every key sent after this call must see the new value.
    g_typing_correction.store(task->candidate_id != 0);
    napi_deferred deferred;
    napi_value promise;
    if (napi_create_promise(env, &deferred, &promise) != napi_ok) return nullptr;
    napi_resolve_deferred(env, deferred, ReturnString(env, "{\"ok\":true}"));
    return promise;
  }
  if (operation != "init" && operation != "convert" && operation != "literal" && operation != "space" &&
      operation != "submit" && operation != "submitReading" && operation != "backspace" &&
      operation != "reset" && operation != "undo" &&
      operation != "selectCandidate" && operation != "submitCandidate" &&
      operation != "deleteCandidate" &&
      operation != "highlightCandidate" && operation != "arrowLeft" &&
      operation != "arrowRight" && operation != "suggest") {
    napi_throw_range_error(env, nullptr, "Unknown native operation");
    return nullptr;
  }
  napi_value promise;
  napi_value name;
  if (napi_create_promise(env, &task->deferred, &promise) != napi_ok ||
      napi_create_string_utf8(env, "kanonEngine", NAPI_AUTO_LENGTH, &name) != napi_ok ||
      napi_create_async_work(env, nullptr, name, ExecuteAsync, CompleteAsync,
                             task.get(), &task->work) != napi_ok ||
      napi_queue_async_work(env, task->work) != napi_ok) {
    if (task->work != nullptr) napi_delete_async_work(env, task->work);
    napi_throw_error(env, nullptr, "Could not queue native operation");
    return nullptr;
  }
  task.release();
  return promise;
}

#define DECL_FN(name, fn) \
  { name, nullptr, fn, nullptr, nullptr, nullptr, napi_default, nullptr }

napi_value InitModule(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      DECL_FN("init", BridgeInit),
      DECL_FN("convert", BridgeConvert),
      DECL_FN("selectCandidate", BridgeSelect),
      DECL_FN("submit", BridgeSubmit),
      DECL_FN("submitCandidate", BridgeSubmitCandidate),
      DECL_FN("backspace", BridgeBackspace),
      DECL_FN("space", BridgeSpace),
      DECL_FN("reset", BridgeReset),
      DECL_FN("undo", BridgeUndo),
      DECL_FN("executeAsync", BridgeExecuteAsync),
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}

}  // namespace

static napi_module kBridgeModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = InitModule,
    .nm_modname = "kanon_bridge",
    .nm_priv = nullptr,
    .reserved = {nullptr},
};

extern "C" __attribute__((constructor)) void RegisterKanonBridge() {
  napi_module_register(&kBridgeModule);
}
