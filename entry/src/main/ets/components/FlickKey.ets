import { photoKeyColor } from '../common/KeyboardKeyPalette';
import { gamingKeyColor, gamingKeyOutline, gamingKeyCenter, gamingKeyTint, gamingPresses, gamingWaveTargets } from '../common/GamingKeyFeedback';
import { GamingPoint } from '../common/GamingEffectModel';
import { GamingWaveLook, NO_GAMING_WAVE } from '../common/GamingWaveTargets';
import { backgroundKeyColor } from '../common/KeyboardBackground';
import { kanonIme } from '../kanon/KanonIme';
import { DEFAULT_FLICK_DISTANCE } from '../common/KeyboardConfig';
import { showKeyPreview, hideKeyPreview } from '../common/KeyPreviewState';
import { editorAdapter } from '../kanon/EditorAdapter';
import { KANA_MODIFIER_FLICKS } from '../kanon/KanaInput';
import { KanaModifier } from '../kanon/InputEventTypes';
import { KeyStyle, StyleConfiguration } from '../common/StyleConfiguration';
import { keyVisualScale, keyPreviewSize } from '../common/KeyboardLayout';
import { keyboardHaptics } from '../common/KeyboardHaptics';

@Component
export struct FlickKey {
  @StorageProp('kanonBackgroundHasPhoto') hasBackgroundPhoto: boolean = false;
  @StorageProp('kanonGamingPhase') gamingPhase: number = -1;
  @State private gamingWave: GamingWaveLook = NO_GAMING_WAVE;
  @State private gamingCenter: GamingPoint | undefined = undefined;
  private onGamingWave: (look: GamingWaveLook) => void = (look: GamingWaveLook): void => {
    this.gamingWave = look;
  };
  @StorageLink('kanonBackgroundKeyOpacity') backgroundKeyOpacity: number = 100;
  @StorageLink('kanonBackgroundThemeVersion') backgroundThemeVersion: number = 0;
  @StorageLink('inputStyle') inputStyle: KeyStyle = StyleConfiguration.getSavedInputStyle();
  @StorageLink('kanonFlickDistance') flickDistance: number = DEFAULT_FLICK_DISTANCE;
  @StorageLink('kanonFlickPreviewEnabled') previewEnabled: boolean = true;
  @Prop values: string[] = [];
  @Prop modifier: boolean = false;
  @Prop english: boolean = false;
  @Prop textInput: boolean = false;
  @Prop keyId: string = '';
  @Prop uppercase: boolean = false;
  @Prop displayLabel: string = '';
  @Prop digitHint: string = '';
  @Prop symbolHint: string = '';
  onLetter: () => void = () => {};
  @State private active: boolean = false;
  @State private flickDirection: number = 0;
  private finger: number = -1;
  private startEpoch: number = -1;
  private startX: number = 0;
  private startY: number = 0;
  private keyWidth: number = 0;
  private previewX: number = 0;
  private previewY: number = 0;

  private showPreview(): void {
    if (!this.previewEnabled || this.modifier) { this.hidePreview(); return; }
    const value: string = this.values[this.flickDirection] ?? '';
    showKeyPreview(this.values[0], value === ' ' ? 'space' : this.english && this.uppercase ? value.toUpperCase() : value,
      this.previewX, this.previewY, 'flick');
  }

  private hidePreview(): void {
    hideKeyPreview(this.values[0]);
  }

  aboutToDisappear(): void {
    gamingWaveTargets.unregister(this.onGamingWave);
    this.hidePreview();
  }

  private updateDirection(touch: TouchObject): void {
    const dx: number = touch.windowX - this.startX;
    const dy: number = touch.windowY - this.startY;
    this.flickDirection = Math.max(Math.abs(dx), Math.abs(dy)) < this.flickDistance ? 0 :
      (Math.abs(dx) > Math.abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4));
  }

  private touch(event: TouchEvent): void {
    if (event.type === TouchType.Cancel) {
      this.active = false; this.finger = -1; this.hidePreview(); return;
    }
    if (event.type === TouchType.Down && !this.active && event.changedTouches.length > 0) {
      const finger: TouchObject = event.changedTouches[0];
      this.finger = finger.id;
      this.startEpoch = editorAdapter.getEpoch();
      this.startX = finger.windowX;
      this.startY = finger.windowY;
      // タッチ開始位置からキーの中央と上端を求め、移動中も固定する。
      this.previewX = finger.windowX - finger.x + this.keyWidth / 2;
      this.previewY = finger.windowY - finger.y - keyPreviewSize(this.inputStyle.basicButtonHeight) - 8;
      this.flickDirection = 0;
      this.active = true;
      keyboardHaptics.press();
      gamingPresses.down(event);
      this.showPreview();
    } else if (this.active) {
      for (const finger of event.changedTouches) {
        if (finger.id !== this.finger) { continue; }
        const previousDirection: number = this.flickDirection;
        this.updateDirection(finger);
        if (event.type === TouchType.Up) {
          const value: string = this.values[this.flickDirection] ?? '';
          this.active = false;
          this.finger = -1;
          this.hidePreview();
          if (this.startEpoch !== editorAdapter.getEpoch()) { return; }
          if (this.modifier) {
            const modifier: KanaModifier | undefined = KANA_MODIFIER_FLICKS[this.flickDirection];
            if (modifier !== undefined) { kanonIme.modifyKana(modifier); }
            else { kanonIme.endToggleInput(); }
          }
          else if (!this.textInput && this.flickDirection === 0 && value.length > 0 && kanonIme.toggleInputEnabled()) {
            kanonIme.keyToggleTap(value, this.english && this.uppercase);
            if (this.english && /^[a-z]$/.test(value)) { this.onLetter(); }
          }
          else if (value.length > 0 && (this.english || this.textInput)) {
            const letter: boolean = /^[a-z]$/.test(value);
            if (value === ' ') { kanonIme.keySpace(); }
            else { kanonIme.keyText(letter && this.uppercase ? value.toUpperCase() : value); }
            if (letter) { this.onLetter(); }
          } else if (value.length > 0) { kanonIme.keyKana(value); }
          else { kanonIme.endToggleInput(); }
        } else if (this.flickDirection !== previousDirection) { this.showPreview(); }
      }
    }
  }

  private label(): string {
    const value: string = this.active && !this.modifier ? (this.values[this.flickDirection] ?? '') :
      this.displayLabel.length > 0 ? this.displayLabel : (this.values[0] ?? '');
    if (value === ' ' || value === 'space') { return 'space'; }
    return this.english && this.uppercase ? value.toUpperCase() : value;
  }

  private labelFontSize(): number {
    return (this.modifier ? 18 : this.label().length > 1 ? 17 : 20) * keyVisualScale(this.inputStyle.basicButtonHeight);
  }

  build() {
    Column() {
      if (this.digitHint.length > 0) {
        Text(this.digitHint)
          .fontSize(9).maxFontScale(1).maxLines(1)
          .minFontSize(6).maxFontSize(9)
          .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
          .width('90%').height('25%').textAlign(TextAlign.End)
          .fontColor(gamingKeyColor(this.gamingPhase, this.gamingWave, this.gamingCenter, photoKeyColor($r('app.color.key_text'), this.hasBackgroundPhoto), this.active))
      }
      Text(this.label())
        .fontSize(this.labelFontSize())
        .maxFontScale(1.3).maxLines(1)
        .minFontSize(10).maxFontSize(this.labelFontSize())
        .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
        .width('90%').height(this.symbolHint.length > 0 ? '62%' : this.digitHint.length > 0 ? '65%' : '70%')
        .textAlign(TextAlign.Center)
        .fontWeight(this.active ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(gamingKeyColor(this.gamingPhase, this.gamingWave, this.gamingCenter,
          photoKeyColor(this.active ? $r('app.color.candidate_accent') : $r('app.color.key_text'),
            this.hasBackgroundPhoto), this.active))
      if (this.symbolHint.length > 0) {
        Text(this.symbolHint)
          .fontSize(10).maxFontScale(1).maxLines(1)
          .minFontSize(6).maxFontSize(10)
          .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
          .width('90%').height('28%').textAlign(TextAlign.Center)
          .fontColor(gamingKeyColor(this.gamingPhase, this.gamingWave, this.gamingCenter, photoKeyColor($r('app.color.key_text'), this.hasBackgroundPhoto), this.active))
      }
    }
    .justifyContent(this.digitHint.length > 0 ? FlexAlign.Start : FlexAlign.Center)
    .width('100%')
    .height('100%')
    .backgroundColor(backgroundKeyColor(this.active
      ? $r('app.color.key_item_normal_pressed') : $r('app.color.key_item_normal'),
      this.backgroundKeyOpacity, this.backgroundThemeVersion, this.hasBackgroundPhoto))
    .borderRadius(6)
    .outline(gamingKeyOutline(this.gamingPhase, this.gamingWave, this.gamingCenter, 6, this.active))
    .linearGradient(gamingKeyTint(this.gamingWave))
    .shadow({ radius: 1, color: photoKeyColor($r('app.color.shadow'), this.hasBackgroundPhoto), offsetY: 2 })
    .onTouch((event: TouchEvent) => this.touch(event))
    .onAreaChange((_oldArea: Area, area: Area) => {
      this.gamingCenter = gamingKeyCenter(area);
      gamingWaveTargets.register(this.gamingCenter, this.onGamingWave);
      this.keyWidth = Number(area.width);
    })
    .id(this.keyId.length > 0 ? this.keyId : `flick_${this.values[0]}`)
  }
}
