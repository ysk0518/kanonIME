#ifndef KANON_DICTIONARY_CORRECTOR_H_
#define KANON_DICTIONARY_CORRECTOR_H_

#include <algorithm>
#include <climits>
#include <cstddef>
#include <functional>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "typing_corrector.h"

namespace kanon {

class ReadingDictionary {
 public:
  virtual ~ReadingDictionary() = default;
  // True if any word's reading starts with or equals reading.
  virtual bool HasPredictive(std::string_view reading) const = 0;
  // Lowest cost of a word whose reading starts with or equals reading.
  virtual int BestPredictiveCost(std::string_view reading) const = 0;
  static constexpr int kNoWord = INT_MAX;
};

struct DictionaryCorrection {
  std::string romaji;
  std::string reading;
  int word_cost;
  int gain;
};

// A dictionary match can compensate for a small loss in romaji likelihood.
inline constexpr int kMinDictionaryGain = -1500;
// Only suggest common words and require enough of the reading to identify one.
inline constexpr int kMaxWordCost = 6000;
inline constexpr size_t kMinWordKana = 3;
// Search for the start of the final word up to this far before the first change.
inline constexpr size_t kMaxLookback = 8;

namespace dictionary_corrector_internal {

// The composer supplies valid UTF-8. Offsets include the end of the reading.
inline std::vector<size_t> CodePointOffsets(std::string_view reading) {
  std::vector<size_t> offsets;
  offsets.reserve(reading.size() / 3 + 1);
  for (size_t i = 0; i < reading.size(); ++i) {
    if ((static_cast<unsigned char>(reading[i]) & 0xC0) != 0x80) offsets.push_back(i);
  }
  offsets.push_back(reading.size());
  return offsets;
}

}  // namespace dictionary_corrector_internal

// to_reading converts romaji into the full hiragana reading.
inline std::vector<DictionaryCorrection> CorrectByDictionary(
    const TypingModel& model, const ReadingDictionary& dict,
    const std::function<std::string(std::string_view)>& to_reading,
    std::string_view raw, size_t limit = 2) {
  if (limit == 0 || raw.size() < 3 || raw.size() > kMaxCorrectionInput) return {};
  for (char c : raw) {
    if ((c < 'a' || c > 'z') && c != '-') return {};
  }

  using dictionary_corrector_internal::CodePointOffsets;
  const std::string typed = to_reading(raw);
  const std::string_view typed_view = typed;
  const auto typed_offsets = CodePointOffsets(typed);
  const size_t typed_length = typed_offsets.size() - 1;
  size_t kana_count = 0;
  for (size_t i = 0; i < typed_length && kana_count < kMinWordKana; ++i) {
    const auto cp = typed_view.substr(typed_offsets[i], typed_offsets[i + 1] - typed_offsets[i]);
    // The composer may leave pending romaji or punctuation in the reading.
    if ((cp >= "\u3041" && cp <= "\u3096") || cp == "\u30fc") ++kana_count;
  }
  if (kana_count < kMinWordKana || dict.HasPredictive(typed)) return {};

  std::vector<std::optional<bool>> typed_has_word(typed_offsets.size());
  typed_has_word[0] = false;  // The whole reading was checked above.
  const int typed_cost = model.Cost(raw);
  std::vector<DictionaryCorrection> candidates;
  std::string romaji(raw);
  for (size_t i = 0; i < raw.size(); ++i) {
    for (char neighbor : QwertyNeighbors(raw[i])) {
      romaji[i] = neighbor;
      const int gain = typed_cost - model.Cost(romaji);
      if (gain < kMinDictionaryGain) continue;
      std::string reading = to_reading(romaji);
      if (reading.empty() || reading == typed) continue;

      const std::string_view reading_view = reading;
      const auto offsets = CodePointOffsets(reading);
      const size_t length = offsets.size() - 1;
      size_t p = 0;
      while (p < typed_length && p < length &&
             typed_view.substr(typed_offsets[p], typed_offsets[p + 1] - typed_offsets[p]) ==
                 reading_view.substr(offsets[p], offsets[p + 1] - offsets[p])) {
        ++p;
      }
      const size_t start = p > kMaxLookback ? p - kMaxLookback : 0;
      for (size_t j = start; j <= p && j + kMinWordKana <= length; ++j) {
        auto& has_word = typed_has_word[j];
        if (!has_word.has_value()) has_word = dict.HasPredictive(typed_view.substr(typed_offsets[j]));
        if (*has_word) continue;
        const int cost = dict.BestPredictiveCost(reading_view.substr(offsets[j]));
        if (cost > kMaxWordCost) continue;
        candidates.push_back({romaji, std::move(reading), cost, gain});
        break;
      }
    }
    romaji[i] = raw[i];
  }

  std::sort(candidates.begin(), candidates.end(), [](const auto& a, const auto& b) {
    if (a.word_cost != b.word_cost) return a.word_cost < b.word_cost;
    if (a.gain != b.gain) return a.gain > b.gain;
    return a.romaji < b.romaji;
  });
  std::vector<DictionaryCorrection> results;
  for (auto& candidate : candidates) {
    if (results.size() == limit) break;
    const bool seen = std::any_of(results.begin(), results.end(), [&](const auto& result) {
      return result.reading == candidate.reading;
    });
    if (!seen) results.push_back(std::move(candidate));
  }
  return results;
}

}  // namespace kanon

#endif  // KANON_DICTIONARY_CORRECTOR_H_
