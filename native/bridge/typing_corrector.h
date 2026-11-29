// QWERTY romaji typing correction for Kanon (issue #77).
//
// Mozc's open-source build leaves SupplementalModel::CorrectComposition empty.
// This header holds the part that does not need Mozc: it scores romaji with
// Mozc's typing model (cost of each letter after the two before it) and
// proposes strings where one or two keys are replaced by a neighbouring key.
// A replacement is proposed only when it makes the romaji much more likely,
// which catches slips that do not form romaji ("arigatpu", "tpkyo") and never
// rewrites ordinary input. kanon_bridge.cc turns the results into readings.
#ifndef KANON_TYPING_CORRECTOR_H_
#define KANON_TYPING_CORRECTOR_H_

#include <algorithm>
#include <cstddef>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace kanon {

class TypingModel {
 public:
  // A three-letter sequence missing from the model never occurs in romaji.
  // Above the model's largest cost (7615) so such a sequence always loses.
  static constexpr int kMissingCost = 8000;

  struct Entry {
    const char* key;  // one letter, or three letters
    int cost;
  };

  template <size_t N>
  explicit TypingModel(const Entry (&entries)[N]) {
    costs_.reserve(N);
    for (const Entry& entry : entries) costs_.emplace(entry.key, entry.cost);
  }

  size_t size() const { return costs_.size(); }

  // Smaller is more likely. The first two letters have no two-letter context,
  // so they use the single-letter cost.
  int Cost(std::string_view romaji) const {
    int total = 0;
    for (size_t i = 0; i < romaji.size(); ++i) {
      total += i < 2 ? Lookup(romaji.substr(i, 1)) : Lookup(romaji.substr(i - 2, 3));
    }
    return total;
  }

 private:
  int Lookup(std::string_view key) const {
    const auto it = costs_.find(std::string(key));
    return it == costs_.end() ? kMissingCost : it->second;
  }

  std::unordered_map<std::string, int> costs_;
};

// Keys touching `key` on Kanon's QWERTY layout: the keys beside it and the
// keys above and below whose centres are within one key width. Rows start at
// offsets 0, 0.5 and 1.5 keys, as in KeyEdgeCorrection.ets.
inline std::string QwertyNeighbors(char key) {
  static constexpr std::string_view kRows[] = {"qwertyuiop", "asdfghjkl", "zxcvbnm"};
  static constexpr double kOffsets[] = {0, 0.5, 1.5};
  int row = -1;
  double x = 0;
  for (int r = 0; r < 3; ++r) {
    const size_t at = kRows[r].find(key);
    if (at != std::string_view::npos) {
      row = r;
      x = static_cast<double>(at) + kOffsets[r];
    }
  }
  std::string neighbors;
  if (row < 0) return neighbors;
  for (int r = std::max(0, row - 1); r <= std::min(2, row + 1); ++r) {
    for (size_t i = 0; i < kRows[r].size(); ++i) {
      const double distance = static_cast<double>(i) + kOffsets[r] - x;
      if (kRows[r][i] != key && distance <= 1.0 && distance >= -1.0) neighbors += kRows[r][i];
    }
  }
  return neighbors;
}

struct RomajiCorrection {
  std::string romaji;
  // How much more likely than the typed romaji, in model cost (> 0).
  int gain = 0;
  int replaced_keys = 0;
};

// Each replaced key must make the romaji at least this much more likely.
// Typos that still form romaji gain under ~1100 ("kinnichiha" for
// "konnichiha"); slips that break romaji gain 3000 or more.
inline constexpr int kMinCorrectionGain = 2000;
inline constexpr size_t kMaxCorrectionInput = 24;

// Up to `limit` corrections of `raw`, most likely first. Empty when `raw` is
// not plain lowercase romaji or nothing beats it clearly.
inline std::vector<RomajiCorrection> CorrectRomaji(const TypingModel& model, std::string_view raw,
                                                   size_t limit = 3) {
  std::vector<RomajiCorrection> results;
  if (raw.size() < 2 || raw.size() > kMaxCorrectionInput || model.size() == 0) return results;
  for (char c : raw) {
    if ((c < 'a' || c > 'z') && c != '-') return results;
  }

  const int typed = model.Cost(raw);
  const auto replace_each = [&](const std::string& base, int base_cost, size_t skip,
                                int replaced, std::vector<RomajiCorrection>* out) {
    for (size_t i = 0; i < base.size(); ++i) {
      if (i == skip) continue;
      for (char neighbor : QwertyNeighbors(base[i])) {
        std::string candidate = base;
        candidate[i] = neighbor;
        const int cost = model.Cost(candidate);
        if (base_cost - cost >= kMinCorrectionGain) {
          out->push_back({std::move(candidate), typed - cost, replaced});
        }
      }
    }
  };
  const auto by_likelihood = [](const RomajiCorrection& a, const RomajiCorrection& b) {
    if (a.gain != b.gain) return a.gain > b.gain;
    if (a.replaced_keys != b.replaced_keys) return a.replaced_keys < b.replaced_keys;
    return a.romaji < b.romaji;
  };

  std::vector<RomajiCorrection> single;
  replace_each(std::string(raw), typed, std::string::npos, 1, &single);
  std::sort(single.begin(), single.end(), by_likelihood);
  // A second key is tried only on the best single replacements.
  constexpr size_t kSecondKeyBeam = 4;
  std::vector<RomajiCorrection> twice;
  for (size_t s = 0; s < single.size() && s < kSecondKeyBeam; ++s) {
    size_t first = 0;
    while (first < raw.size() && single[s].romaji[first] == raw[first]) ++first;
    replace_each(single[s].romaji, typed - single[s].gain, first, 2, &twice);
  }
  results = std::move(single);
  results.insert(results.end(), twice.begin(), twice.end());
  std::sort(results.begin(), results.end(), by_likelihood);
  std::vector<RomajiCorrection> unique;
  for (auto& result : results) {
    if (unique.size() >= limit) break;
    const bool seen = std::any_of(unique.begin(), unique.end(), [&](const RomajiCorrection& u) {
      return u.romaji == result.romaji;
    });
    if (!seen) unique.push_back(std::move(result));
  }
  return unique;
}

}  // namespace kanon

#endif  // KANON_TYPING_CORRECTOR_H_
