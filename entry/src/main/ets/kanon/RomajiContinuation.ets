// Input column of Mozc's default romanji-hiragana.tsv, grouped by first character.
// Mozc revision b9c3fcbd6d76b19649ef572324fa9da2559bc18e.
// Copyright 2010-2018, Google Inc. All rights reserved.
// Distributed under the BSD-3-Clause license in third_party/licenses/Mozc-LICENSE.
const MOZC_ROMAJI_INPUTS: string[] = [
  ', - . [ ] ~',
  'a',
  'ba bb be bi bo bu bya bye byi byo byu',
  'ca cc ce cha che chi cho chu ci co cu cya cye cyi cyo cyu',
  'd\'i d\'u d\'yu da dd de dha dhe dhi dho dhu di do du dwa dwe dwi dwo dwu dya dye dyi dyo dyu',
  'e',
  'fa fe ff fi fo fu fya fyo fyu',
  'ga ge gg gi go gu gwa gwe gwi gwo gwu gya gye gyi gyo gyu',
  'ha he hh hi ho hu hwa hwe hwi hwo hwyu hya hye hyi hyo hyu',
  'i',
  'ja je ji jj jo ju jya jye jyi jyo jyu',
  'ka ke ki kk ko ku kwa kwe kwi kwo kwu kya kye kyi kyo kyu',
  'la le li lka lke ll lo ltsu ltu lu lwa lya lye lyi lyo lyu',
  'ma me mi mm mo mu mya mye myi myo myu',
  'n n\' na ne ni nn no nu nya nye nyi nyo nyu',
  'o',
  'pa pe pi po pp pu pya pye pyi pyo pyu',
  'qa qe qi qo qq qu',
  'ra re ri ro rr ru rya rye ryi ryo ryu',
  'sa se sha she shi sho shu si so ss su swa swe swi swo swu sya sye syi syo syu',
  't\'i t\'u t\'yu ta tch te tha the thi tho thu ti to tsa tse tsi tso tsu tt tu twa twe twi two twu tya tye tyi tyo tyu',
  'u',
  'va ve vi vo vu vv vya vye vyi vyo vyu',
  'wa we wha whe whi who whu wi wo wu ww www wye wyi',
  'xa xe xi xka xke xn xo xtsu xtu xu xwa xx xya xye xyi xyo xyu',
  'ya ye yo yu yy',
  'z, z- z. z/ z[ z] za ze zh zi zj zk zl zo zu zwa zwe zwi zwo zwu zya zye zyi zyo zyu zz',
];

function buildRomajiPrefixes(): Set<string> {
  const prefixes: Set<string> = new Set<string>();
  for (const group of MOZC_ROMAJI_INPUTS) {
    for (const input of group.split(' ')) {
      for (let length: number = 1; length <= input.length; length++) {
        prefixes.add(input.slice(0, length));
      }
    }
  }
  return prefixes;
}

const MOZC_ROMAJI_PREFIXES: Set<string> = buildRomajiPrefixes();

/** Mozc's HIRAGANA preedit displays pending ASCII letters at full width. */
export function trailingRomaji(preedit: string): string {
  const tail: RegExpMatchArray | null = preedit.match(/[A-Za-zＡ-Ｚａ-ｚ]+$/);
  return tail === null ? '' : tail[0].replace(/[Ａ-Ｚａ-ｚ]/g, toHalfWidth);
}

function toHalfWidth(letter: string): string {
  return String.fromCharCode(letter.charCodeAt(0) - 0xFEE0);
}

export function continuesRomaji(pending: string, letter: string): boolean {
  // Mozc's standalone n resolves to ん before a new consonant starts.
  return MOZC_ROMAJI_PREFIXES.has(pending + letter) || (pending === 'n' && /^[a-z]$/.test(letter));
}
