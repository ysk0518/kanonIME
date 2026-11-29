import { continuesRomaji, trailingRomaji } from './RomajiContinuation';
import { autoCapitalField } from './SentenceInput';

export const KEY_EDGE_X: number = 0.25;
export const KEY_EDGE_Y: number = 0.20;

const ROWS: string[] = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
const ROW_OFFSETS: number[] = [0, 0.5, 1.5];

export interface KeyPressPosition {
  x: number;
  y: number;
}

export function isKeyEdge(position: KeyPressPosition): boolean {
  const x: number = position.x;
  const y: number = position.y;
  return x >= 0 && x <= 1 && y >= 0 && y <= 1 &&
    (x <= KEY_EDGE_X || x >= 1 - KEY_EDGE_X || y <= KEY_EDGE_Y || y >= 1 - KEY_EDGE_Y);
}

/**
 * Mozc's typing correction (issue #77) proposes QWERTY neighbours, so it is on
 * only where QWERTY romaji is typed into ordinary text. Flick keys also reach
 * Mozc as romaji and must not use it.
 */
export function typingCorrectionActive(mode: string, layout: string, inputPattern: number,
  enabled: boolean): boolean {
  return enabled && mode === 'JP' && layout === 'jp_qwerty' && autoCapitalField(inputPattern);
}

export function correctKeyEdge(letter: string, position: KeyPressPosition, preedit: string,
  mode: string, layout: string, inputPattern: number, enabled: boolean): string {
  if (!typingCorrectionActive(mode, layout, inputPattern, enabled) ||
    letter.length !== 1 || !isKeyEdge(position)) { return letter; }
  const suffix: string = trailingRomaji(preedit);
  if (continuesRomaji(suffix, letter)) { return letter; }

  let row: number = 0;
  while (row < ROWS.length && !ROWS[row].includes(letter)) { row++; }
  if (row === ROWS.length) { return letter; }
  const col: number = ROWS[row].indexOf(letter);
  const center: number = col + ROW_OFFSETS[row];
  const pressX: number = center + position.x - 0.5;
  const pressY: number = row + position.y - 0.5;
  const side: number = position.x <= KEY_EDGE_X ? -1 : position.x >= 1 - KEY_EDGE_X ? 1 : 0;
  const vertical: number = position.y <= KEY_EDGE_Y ? -1 : position.y >= 1 - KEY_EDGE_Y ? 1 : 0;
  let result: string = letter;
  let bestDistance: number = Infinity;

  for (let neighborRow: number = Math.max(0, row - 1); neighborRow <= Math.min(row + 1, ROWS.length - 1);
    neighborRow++) {
    if (neighborRow !== row && (vertical === 0 || neighborRow !== row + vertical)) { continue; }
    const offset: number = ROW_OFFSETS[neighborRow];
    const first: number = neighborRow === row ? (side === 0 ? -1 : col + side) : Math.ceil(center - offset - 1);
    const last: number = neighborRow === row ? first : Math.floor(center - offset + 1);
    for (let neighborCol: number = Math.max(0, first);
      neighborCol <= Math.min(last, ROWS[neighborRow].length - 1); neighborCol++) {
      const candidate: string = ROWS[neighborRow].charAt(neighborCol);
      if (!continuesRomaji(suffix, candidate)) { continue; }
      const dx: number = neighborCol + offset - pressX;
      const dy: number = neighborRow - pressY;
      const distance: number = dx * dx + dy * dy;
      if (distance < bestDistance) {
        result = candidate;
        bestDistance = distance;
      }
    }
  }
  return result;
}
