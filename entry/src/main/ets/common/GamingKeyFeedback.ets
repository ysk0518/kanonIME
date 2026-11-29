import { ColorMetrics } from '@ohos.arkui.node';
import { pachinkoKeyNotifications } from './PachinkoModel';
import { GAMING_GOLD_PHASE, GamingPoint, GamingWaveFrame } from './GamingEffectModel';
import { gamingLightingColors, mixGamingChannel } from './GamingLightingModel';
import { GamingWaveLook, GamingWaveTargets } from './GamingWaveTargets';

const NO_TINT: LinearGradientOptions = { colors: [[Color.Transparent, 0], [Color.Transparent, 1]] };
export const gamingWaveTargets: GamingWaveTargets = new GamingWaveTargets();

export function gamingKeyCenter(area: Area): GamingPoint {
  const x: number = Number(area.globalPosition.x) + Number(area.width) / 2;
  const y: number = Number(area.globalPosition.y) + Number(area.height) / 2;
  return { x: Number.isFinite(x) ? x : 0, y: Number.isFinite(y) ? y : 0 };
}

export function publishGamingWave(frame: GamingWaveFrame | undefined): void {
  gamingWaveTargets.publish(frame);
}

export function setGamingWaveTheme(dark: boolean): void { gamingWaveTargets.setTheme(dark); }

export function gamingKeyColor(phase: number, wave: GamingWaveLook, center: GamingPoint | undefined,
  fallback: ResourceColor, pressed: boolean = false): ResourceColor {
  if (phase === GAMING_GOLD_PHASE) {
    try {
      const base: ColorMetrics = ColorMetrics.resourceColor(fallback);
      return base.red + base.green + base.blue > 384 ? '#ffe078' : '#885400';
    } catch (error) { return fallback; }
  }
  if (wave.alpha > 0) {
    try {
      const base: ColorMetrics = ColorMetrics.resourceColor(fallback);
      const color: number = base.red + base.green + base.blue > 384 ? wave.darkRgb : wave.lightRgb;
      const mix: number = wave.alpha / 255;
      return 0xff000000 + (mixGamingChannel(base.red, color >> 16, mix) << 16) +
        (mixGamingChannel(base.green, color >> 8, mix) << 8) + mixGamingChannel(base.blue, color, mix);
    } catch (error) { return fallback; }
  }
  return flowColor(phase, center?.x ?? 0, fallback, pressed);
}

function flowColor(phase: number, x: number, fallback: ResourceColor, pressed: boolean,
  outline: boolean = false): ResourceColor {
  if (phase < 0) { return fallback; }
  return 0xff000000 + gamingLightingColors.flowRgb(phase, x, pressed, outline);
}

export function gamingKeyOutline(phase: number, wave: GamingWaveLook, center: GamingPoint | undefined,
  radius: number, pressed: boolean = false): OutlineOptions {
  if (phase === GAMING_GOLD_PHASE) { return { width: 2, color: '#e7ab29', radius: radius }; }
  if (wave.alpha > 0) {
    return { width: 2, color: wave.alpha * 0x1000000 + wave.effectRgb, radius: radius };
  }
  return {
    width: phase < 0 ? 0 : pressed ? 2 : 1,
    color: flowColor(phase, center?.x ?? 0, Color.Transparent, pressed, true),
    radius: radius
  };
}

export function gamingKeyTint(wave: GamingWaveLook): LinearGradientOptions {
  if (wave.tintAlpha === 0) { return NO_TINT; }
  // A flat translucent layer follows the key surface, including its pressed background.
  const tint: number = wave.tintAlpha * 0x1000000 + wave.effectRgb;
  return { colors: [[tint, 0], [tint, 1]] };
}

type GamingPressListener = (x: number, y: number, area: Area) => void;

class GamingPresses {
  private listener: GamingPressListener | undefined = undefined;

  listen(listener: GamingPressListener): void { this.listener = listener; }

  unlisten(listener: GamingPressListener): void {
    if (this.listener === listener) { this.listener = undefined; }
  }

  down(event: TouchEvent): void {
    if (event.type !== TouchType.Down) { return; }
    pachinkoKeyNotifications.emit();
    if (this.listener === undefined) { return; }
    const point: TouchObject | undefined = event.changedTouches[0];
    // Use the pressed key's layout position plus the touch inside it: the same
    // coordinate space as the overlay's globalPosition. Window coordinates do
    // not match it because the keyboard root is anchored to the window bottom.
    if (point !== undefined) {
      const area: Area = event.target.area;
      const origin: Position = area.globalPosition;
      this.listener(Number(origin.x ?? 0) + point.x, Number(origin.y ?? 0) + point.y, area);
    }
  }
}

export const gamingPresses: GamingPresses = new GamingPresses();

export function gamingControlPressed(event: TouchEvent, phase: number, pressed: boolean): boolean {
  gamingPresses.down(event);
  if (phase < 0 || event.type === TouchType.Up || event.type === TouchType.Cancel) { return false; }
  return event.type === TouchType.Down || pressed;
}
