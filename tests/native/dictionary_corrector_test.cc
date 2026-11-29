#include "dictionary_corrector.h"

#include <algorithm>
#include <cassert>
#include <iostream>
#include <iterator>
#include <map>
#include <string>
#include <string_view>
#include <utility>

namespace {

constexpr kanon::TypingModel::Entry kQwertyTypingModel[] = {
#include "typing_model_qwerty_mobile.inc"
};

class FakeDictionary : public kanon::ReadingDictionary {
 public:
  explicit FakeDictionary(std::map<std::string_view, int> words) : words_(std::move(words)) {}

  bool HasPredictive(std::string_view reading) const override {
    return BestPredictiveCost(reading) != kNoWord;
  }

  int BestPredictiveCost(std::string_view reading) const override {
    int best = kNoWord;
    for (auto it = words_.lower_bound(reading);
         it != words_.end() && it->first.substr(0, reading.size()) == reading; ++it) {
      best = std::min(best, it->second);
    }
    return best;
  }

 private:
  const std::map<std::string_view, int> words_;
};

std::string ToReading(std::string_view romaji) {
  // Longer spellings go first. A trailing n is a complete ん.
  static constexpr std::pair<std::string_view, std::string_view> kKana[] = {
      {"shi", u8"し"}, {"su", u8"す"}, {"mi", u8"み"}, {"ma", u8"ま"}, {"se", u8"せ"},
      {"ri", u8"り"}, {"ga", u8"が"}, {"to", u8"と"}, {"yo", u8"よ"}, {"wa", u8"わ"},
      {"ta", u8"た"}, {"ha", u8"は"}, {"ki", u8"き"}, {"no", u8"の"}, {"ka", u8"か"},
      {"ko", u8"こ"}, {"mo", u8"も"}, {"a", u8"あ"}, {"e", u8"え"}, {"u", u8"う"},
      {"n", u8"ん"},
  };
  std::string reading;
  while (!romaji.empty()) {
    const auto entry = std::find_if(std::begin(kKana), std::end(kKana), [&](const auto& kana) {
      return romaji.substr(0, kana.first.size()) == kana.first;
    });
    if (entry == std::end(kKana)) return {};
    reading += entry->second;
    romaji.remove_prefix(entry->first.size());
  }
  return reading;
}

void ExpectTop(const kanon::TypingModel& model, const FakeDictionary& dict, std::string_view raw,
               std::string_view romaji, std::string_view reading, int word_cost) {
  const auto results = kanon::CorrectByDictionary(model, dict, ToReading, raw);
  assert(!results.empty());
  assert(results.front().romaji == romaji);
  assert(results.front().reading == reading);
  assert(results.front().word_cost == word_cost);
  assert(results.front().gain == model.Cost(raw) - model.Cost(romaji));
}

}  // namespace

int main() {
  using kanon::CorrectByDictionary;

  const kanon::TypingModel model(kQwertyTypingModel);
  const FakeDictionary dict({
      {u8"すみません", 3000}, {u8"ありがとう", 2500}, {u8"わたし", 2000}, {u8"は", 500},
      {u8"きのう", 3000}, {u8"かみ", 3500}, {u8"かも", 3500}, {u8"こんにちは", 3000},
      {u8"きん", 4000}, {u8"まあ", 4500}, {u8"あり", 4000},
  });
  ExpectTop(model, dict, "sumimaaen", "sumimasen", u8"すみません", 3000);
  ExpectTop(model, dict, "arigayou", "arigatou", u8"ありがとう", 2500);
  ExpectTop(model, dict, "watashihasumimaaen", "watashihasumimasen", u8"わたしはすみません", 3000);
  ExpectTop(model, dict, "sumimaae", "sumimase", u8"すみませ", 3000);

  for (std::string_view raw : {"sumimasen", "arigatou", "kinou", "kami", "watashiha"}) {
    assert(CorrectByDictionary(model, dict, ToReading, raw).empty());
  }
  for (std::string_view raw : {"", "su", "Sumimaaen", "sumimaaen1", "sumimaaensumimaaensumimaaen"}) {
    assert(CorrectByDictionary(model, dict, ToReading, raw).empty());
  }

  const FakeDictionary expensive({{u8"すみません", kanon::kMaxWordCost + 1}});
  assert(CorrectByDictionary(model, expensive, ToReading, "sumimaaen").empty());
  const FakeDictionary alternatives({{u8"かもう", 2500}, {u8"かこう", 3000}});
  const auto all = CorrectByDictionary(model, alternatives, ToReading, "kanou");
  assert(all.size() == 2);
  assert(all[0].romaji == "kamou" && all[1].romaji == "kakou");
  assert(all[0].gain < all[1].gain && all[1].gain < 0);
  const auto limited = CorrectByDictionary(model, alternatives, ToReading, "kanou", 1);
  assert(limited.size() == 1 && limited[0].romaji == all[0].romaji);
  assert(CorrectByDictionary(model, alternatives, ToReading, "kanou", 0).empty());

  ExpectTop(model, alternatives, "watashihakanou", "watashihakamou", u8"わたしはかもう", 2500);
  // An in-progress whole reading protects the original even if a suffix could be corrected.
  const FakeDictionary whole_prefix({{u8"わたしはかのうせい", 9000}, {u8"かもう", 2500}});
  assert(CorrectByDictionary(model, whole_prefix, ToReading, "watashihakanou").empty());
  const FakeDictionary suffix_prefix({{u8"かのうせい", 9000}, {u8"かもう", 2500}});
  assert(CorrectByDictionary(model, suffix_prefix, ToReading, "watashihakanou").empty());

  std::cout << "Dictionary corrector tests passed\n";
  return 0;
}
