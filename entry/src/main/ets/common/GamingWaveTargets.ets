import { GamingPoint, GamingWaveFrame, GamingWaveSample, gamingWaveSample } from './GamingEffectModel';
import { gamingLightingColors } from './GamingLightingModel';

export interface GamingWaveLook {
  readonly alpha: number;
  readonly tintAlpha: number;
  readonly lightRgb: number;
  readonly darkRgb: number;
  readonly effectRgb: number;
}

export const NO_GAMING_WAVE: GamingWaveLook = { alpha: 0, tintAlpha: 0, lightRgb: 0, darkRgb: 0, effectRgb: 0 };

export type GamingWaveListener = (look: GamingWaveLook) => void;

interface GamingWaveTarget {
  center: GamingPoint;
  look: GamingWaveLook;
}

export class GamingWaveTargets {
  private targets: Map<GamingWaveListener, GamingWaveTarget> = new Map<GamingWaveListener, GamingWaveTarget>();
  private frame: GamingWaveFrame | undefined = undefined;
  private dark: boolean = false;

  setTheme(dark: boolean): void { this.dark = dark; }

  register(center: GamingPoint, listener: GamingWaveListener): void {
    const target: GamingWaveTarget = this.targets.get(listener) ?? { center: center, look: NO_GAMING_WAVE };
    target.center = center;
    this.targets.set(listener, target);
    this.update(target, listener);
  }

  unregister(listener: GamingWaveListener): void { this.targets.delete(listener); }

  publish(frame: GamingWaveFrame | undefined): void {
    this.frame = frame;
    this.targets.forEach((target: GamingWaveTarget, listener: GamingWaveListener) => this.update(target, listener));
  }

  private update(target: GamingWaveTarget, listener: GamingWaveListener): void {
    const look: GamingWaveLook = this.sample(target.center);
    const previous: GamingWaveLook = target.look;
    if (look.alpha === previous.alpha && look.tintAlpha === previous.tintAlpha &&
      look.lightRgb === previous.lightRgb && look.darkRgb === previous.darkRgb &&
      look.effectRgb === previous.effectRgb) { return; }
    target.look = look;
    listener(look);
  }

  private sample(center: GamingPoint): GamingWaveLook {
    const frame: GamingWaveFrame | undefined = this.frame;
    if (frame === undefined) { return NO_GAMING_WAVE; }
    const sample: GamingWaveSample = gamingWaveSample(center, frame);
    // Compare hue at the palette's actual RGB precision. Use the outline's
    // 8-bit alpha for the text blend, and round the weaker tint independently.
    const alpha: number = Math.round(sample.intensity * 255);
    if (alpha === 0) { return NO_GAMING_WAVE; }
    const darkRgb: number = gamingLightingColors.phaseRgb(sample.hue, true);
    const lightRgb: number = gamingLightingColors.phaseRgb(sample.hue, false);
    return {
      alpha: alpha,
      tintAlpha: Math.round(sample.intensity * 54),
      lightRgb: lightRgb,
      darkRgb: darkRgb,
      effectRgb: this.dark || gamingLightingColors.usesRainbow() ? darkRgb : lightRgb
    };
  }
}
