#include "typing_corrector.h"

#include <algorithm>
#include <cassert>
#include <iostream>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace {

constexpr kanon::TypingModel::Entry kQwertyTypingModel[] = {
#include "typing_model_qwerty_mobile.inc"
};

void ExpectTop(const kanon::TypingModel& model, std::string_view raw, std::string_view expected) {
  const auto results = kanon::CorrectRomaji(model, raw);
  assert(!results.empty());
  assert(results.front().romaji == expected);
}

bool HasCorrection(const std::vector<kanon::RomajiCorrection>& results, std::string_view expected) {
  return std::any_of(results.begin(), results.end(), [&](const auto& result) {
    return result.romaji == expected;
  });
}

}  // namespace

int main() {
  using kanon::CorrectRomaji;
  using kanon::QwertyNeighbors;

  assert(QwertyNeighbors('a') == "qwsz");
  assert(QwertyNeighbors('g') == "tyfhcvb");
  assert(QwertyNeighbors('p') == "ol");
  assert(QwertyNeighbors('m') == "jkln");
  assert(QwertyNeighbors('1').empty());

  const kanon::TypingModel model(kQwertyTypingModel);
  ExpectTop(model, "arigatpu", "arigatou");
  ExpectTop(model, "tpkyo", "tokyo");
  ExpectTop(model, "wataahiha", "watashiha");
  assert(HasCorrection(CorrectRomaji(model, "dwsu"), "desu"));

  const auto kyou = CorrectRomaji(model, "kyiuha");
  assert(HasCorrection(kyou, "kyouha"));
  assert(HasCorrection(kyou, "kyuuha"));
  assert(kyou.front().romaji == "kyouha" || kyou.front().romaji == "kyuuha");

  for (std::string_view raw : {"konnichiha", "arigatou", "watashiha", "sumimasen", "tokyo", "desu",
                               "ohayou"}) {
    assert(CorrectRomaji(model, raw).empty());
  }
  // This typo still forms romaji and falls below the correction threshold.
  assert(CorrectRomaji(model, "kinnichiha").empty());

  for (std::string_view raw : {"", "a", "arigatpuarigatpuarigatpua", "Arigatpu", u8"\u3042\u308a",
                               "arigatpu1"}) {
    assert(CorrectRomaji(model, raw).empty());
  }

  assert(CorrectRomaji(model, "kyiuha", 0).empty());
  const auto limited = CorrectRomaji(model, "kyiuha", 1);
  assert(limited.size() == 1);
  assert(limited.front().romaji == kyou.front().romaji);
  const auto all = CorrectRomaji(model, "arigatpudwsu", 100);
  assert(!all.empty());
  std::set<std::string> seen;
  bool used_two_keys = false;
  for (const auto& result : all) {
    assert(seen.insert(result.romaji).second);
    assert(result.gain > 0);
    assert(result.replaced_keys == 1 || result.replaced_keys == 2);
    if (result.replaced_keys == 2) used_two_keys = true;
  }
  assert(used_two_keys);
  assert(all.size() > 3);
  assert(CorrectRomaji(model, "arigatpudwsu").size() == 3);

  std::cout << "Typing corrector tests passed\n";
  return 0;
}
