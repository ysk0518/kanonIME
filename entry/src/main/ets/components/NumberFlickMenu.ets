import { photoKeyColor } from '../common/KeyboardKeyPalette';
import inputMethodEngine from '@ohos.inputMethodEngine';
import { numberFlickKeys } from '../model/NumberFlickData';
import { numberFlickKind } from '../model/KeyboardModes';
import { KeyStyle, StyleConfiguration } from '../common/StyleConfiguration';
import { FLICK_ACTION_COLUMN_WIDTH, FLICK_SIDE_PADDING } from '../common/KeyboardLayout';
import { kanonIme } from '../kanon/KanonIme';
import { FlickKey } from './FlickKey';
import { backgroundKeyColor } from '../common/KeyboardBackground';
import { DeleteItem } from './DeleteItem';
import { LayoutItem } from './LayoutItem';
import { ModeCycleItem } from './ModeCycleItem';
import { ReturnItem } from './ReturnItem';
import { spaceKeyLabel } from '../model/KeyboardKeyLabels';
import { gamingControlPressed, gamingKeyColor, gamingKeyOutline, gamingKeyCenter, gamingKeyTint, gamingWaveTargets } from '../common/GamingKeyFeedback';
import { GamingPoint } from '../common/GamingEffectModel';
import { GamingWaveLook, NO_GAMING_WAVE } from '../common/GamingWaveTargets';

@Component
export struct NumberFlickMenu {
  @StorageLink('inputStyle') inputStyle: KeyStyle = StyleConfiguration.getSavedInputStyle();
  @StorageLink('inputPattern') inputPattern: InputType = InputType.Normal;
  @State private pressedControl: number = -1;

  private kind(): string {
    return numberFlickKind(this.inputPattern);
  }

  @Builder
  control(label: string, action: number) {
    NumberFlickControl({ label: label, action: action, pressed: this.pressedControl === action,
      fontScale: Math.max(1, Math.min(1.5, this.inputStyle.basicButtonHeight / 24)),
      controlEnabled: this.kind() === 'general' || action !== 5,
      onControlTouch: (event: TouchEvent, phase: number) => {
        if (this.kind() !== 'general' && action === 5) { return; }
        if (gamingControlPressed(event, phase, this.pressedControl === action)) { this.pressedControl = action; }
        else if (this.pressedControl === action) { this.pressedControl = -1; }
      },
      onActivate: () => this.activateControl(action) })
  }

  private activateControl(action: number): void {
    if (action === 1) { kanonIme.keyUndo(); }
    else if (action === 2) { kanonIme.keyMove(inputMethodEngine.CURSOR_LEFT); }
    else if (action === 5) { kanonIme.keyText(' '); }
    else if (action === 6) { kanonIme.keyMove(inputMethodEngine.CURSOR_RIGHT); }
  }

  build() {
    Column({ space: this.inputStyle.keyGap }) {
      ForEach([0, 1, 2, 3], (row: number) => {
        Row({ space: this.inputStyle.keyGap }) {
          Column() {
            if (row === 3) { LayoutItem({ keyWidth: '100%', keyRadius: 6, globe: true,
              fromNumberMode: this.kind() === 'general' }) }
            else if (row === 2) { ModeCycleItem({ keyWidth: '100%', keyRadius: 6, flick: true }) }
            else { this.control(row === 0 ? '↺' : '←', row === 0 ? 1 : 2) }
          }.width(FLICK_ACTION_COLUMN_WIDTH).height('100%')
          ForEach(numberFlickKeys(this.kind()).slice(row * 3, row * 3 + 3), (values: string[], index: number) => {
            Column() {
              if (values[0].length > 0) {
                FlickKey({ values: values, textInput: true,
                  symbolHint: this.kind() === 'general' ? values.slice(1).join('') : '',
                  keyId: `number_flick_${row * 3 + index}` })
              }
            }.layoutWeight(1).height('100%')
          }, (_values: string[], index: number) => `${row * 3 + index}:${this.kind()}`)
          Column() {
            if (row === 0) { DeleteItem({ keyWidth: '100%' }) }
            else if (row === 3) { ReturnItem({ returnWidth: '100%', keyId: 'number_flick_control_7', flick: true }) }
            else { this.control(row === 1 ? '→' : spaceKeyLabel('NUMBER'), row === 1 ? 6 : 5) }
          }.width(FLICK_ACTION_COLUMN_WIDTH).height('100%')
        }.layoutWeight(1).width('100%')
      })
    }
    .padding({ left: FLICK_SIDE_PADDING, right: FLICK_SIDE_PADDING, top: 6, bottom: 6 })
    .width('100%').height('100%').constraintSize({ maxWidth: 720 })
  }
}

@Component
struct NumberFlickControl {
  @StorageProp('kanonBackgroundHasPhoto') hasBackgroundPhoto: boolean = false;
  @StorageLink('kanonBackgroundKeyOpacity') backgroundKeyOpacity: number = 100;
  @StorageLink('kanonBackgroundThemeVersion') backgroundThemeVersion: number = 0;
  @StorageProp('kanonGamingPhase') gamingPhase: number = -1;
  @Prop label: string = '';
  @Prop action: number = 0;
  @Prop pressed: boolean = false;
  @Prop fontScale: number = 1;
  @Prop controlEnabled: boolean = true;
  onControlTouch: (event: TouchEvent, phase: number) => void = (_event: TouchEvent, _phase: number): void => {};
  onActivate: () => void = () => {};
  @State private gamingCenter: GamingPoint | undefined = undefined;
  @State private gamingWave: GamingWaveLook = NO_GAMING_WAVE;
  private onGamingWave: (look: GamingWaveLook) => void = (look: GamingWaveLook): void => {
    this.gamingWave = look;
  };

  aboutToDisappear(): void { gamingWaveTargets.unregister(this.onGamingWave); }

  build() {
    Text(this.label)
      .fontSize(16).maxFontScale(this.fontScale)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      .fontColor(gamingKeyColor(this.gamingPhase, this.gamingWave, this.gamingCenter, photoKeyColor($r('app.color.key_text'), this.hasBackgroundPhoto))).textAlign(TextAlign.Center)
      .width('100%').height('100%').borderRadius(6)
      .outline(gamingKeyOutline(this.gamingPhase, this.gamingWave, this.gamingCenter, 6, this.pressed))
      .linearGradient(gamingKeyTint(this.gamingWave))
      .onAreaChange((_old: Area, area: Area) => {
        this.gamingCenter = gamingKeyCenter(area);
        gamingWaveTargets.register(this.gamingCenter, this.onGamingWave);
      })
      .onTouch((event: TouchEvent) => this.onControlTouch(event, this.gamingPhase))
      .backgroundColor(backgroundKeyColor($r('app.color.key_item_gray'),
        this.backgroundKeyOpacity, this.backgroundThemeVersion, this.hasBackgroundPhoto))
      .enabled(this.controlEnabled)
      .opacity(this.controlEnabled ? 1 : 0.4)
      .accessibilityText(this.action === 1 ? '直前の確定を取り消す' : this.label)
      .onClick(() => this.onActivate()).id(`number_flick_control_${this.action}`)
  }
}
