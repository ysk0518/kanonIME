"""Embed Mozc's QWERTY typing model in the native bridge (issue #77).

Usage: python tools/generate-typing-model.py [path to Mozc src]
Writes native/bridge/typing_model_qwerty_mobile.inc.
"""
import pathlib
import sys

MOZC_REVISION = 'b9c3fcbd6d76b19649ef572324fa9da2559bc18e'
mozc_src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else 'D:/kanon-mozc/src')
source = mozc_src / 'data/typing/typing_model_qwerty_mobile-hiragana.tsv'
target = pathlib.Path(__file__).resolve().parent.parent / 'native/bridge/typing_model_qwerty_mobile.inc'

lines = [
    '// Generated from Mozc data/typing/typing_model_qwerty_mobile-hiragana.tsv',
    f'// (Mozc {MOZC_REVISION}). Copyright 2010-2021 Google',
    "// Inc., BSD 3-Clause License; see Mozc's LICENSE. Regenerate with",
    '// tools/generate-typing-model.py when Mozc is updated.',
    '// Each entry: a letter, or three letters, and the cost of the last letter.',
]
for row in source.read_text(encoding='utf-8').splitlines():
    if not row:
        continue
    key, cost = row.split('\t')
    escaped = key.replace('\\', '\\\\').replace('"', '\\"')
    lines.append(f'{{"{escaped}", {int(cost)}}},')
target.write_bytes(('\n'.join(lines) + '\n').encode('utf-8'))
print(f'{len(lines) - 5} entries -> {target}')
