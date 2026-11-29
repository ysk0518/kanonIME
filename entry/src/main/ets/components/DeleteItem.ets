import { photoKeyColor } from '../common/KeyboardKeyPalette';
import { gamingKeyColor, gamingKeyOutline, gamingKeyCenter, gamingKeyTint, gamingPresses, gamingWaveTargets } from '../common/GamingKeyFeedback';
import { GamingPoint } from '../common/GamingEffectModel';
import { GamingWaveLook, NO_GAMING_WAVE } from '../common/GamingWaveTargets';
import { backgroundKeyColor } from '../common/KeyboardBackground';
// Modified for kanonIME by ysk0518 and contributors, 2026.
/*
 * Copyright (c) 2023 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF InputStyle KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { kanonIme } from '../kanon/KanonIme';
import { keyRollover } from '../common/KeyRollover';
import { KeyStyle, StyleConfiguration } from '../common/StyleConfiguration';

// タップで1文字削除。長押しでは間隔を短縮し、前の削除が完了してから次を送る。
@Component
export struct DeleteItem {
  @StorageProp('kanonBackgroundHasPhoto') hasBackgroundPhoto: boolean = false;
  photoThemeEnabled: boolean = true;
  @StorageProp('kanonGamingPhase') gamingPhase: number = -1;
  @State private gamingWave: GamingWaveLook = NO_GAMING_WAVE;
  @State private gamingCenter: GamingPoint | undefined = undefined;
  private onGamingWave: (look: GamingWaveLook) => void = (look: GamingWaveLook): void => {
    this.gamingWave = look;
  };
  @StorageLink('kanonBackgroundKeyOpacity') backgroundKeyOpacity: number = 100;
  @StorageLink('kanonBackgroundThemeVersion') backgroundThemeVersion: number = 0;
  keyWidth: Resource | string | undefined = undefined;
  @StorageLink('inputStyle') inputStyle: KeyStyle = StyleConfiguration.getSavedInputStyle();
  @State private pressing: boolean = false;
  private busy: boolean = false;
  private pressStarted: number = 0;
  private repeatTimer: number = -1;

  aboutToDisappear(): void {
    gamingWaveTargets.unregister(this.onGamingWave);
    this.stopRepeat();
  }

  private stopRepeat(): void {
    this.pressing = false;
    if (this.repeatTimer >= 0) {
      clearTimeout(this.repeatTimer);
      this.repeatTimer = -1;
    }
  }

  private scheduleRepeat(delayMs: number): void {
    if (this.repeatTimer >= 0) {
      clearTimeout(this.repeatTimer);
    }
    this.repeatTimer = setTimeout(() => {
      this.repeatTimer = -1;
      this.repeatOnce();
    }, delayMs);
  }

  private async deleteOnce(feedback: boolean): Promise<void> {
    this.busy = true;
    try { await kanonIme.keyDelete(feedback); }
    catch (e) { this.stopRepeat(); }
    finally { this.busy = false; }
  }

  private async repeatOnce(): Promise<void> {
    if (!this.pressing) {
      return;
    }
    if (this.busy) {
      this.scheduleRepeat(25);
      return;
    }
    await this.deleteOnce(false);
    if (!this.pressing) {
      return;
    }
    const heldMs: number = Date.now() - this.pressStarted;
    const delayMs: number = Math.max(40, 120 - Math.floor(Math.max(0, heldMs - 250) / 15));
    this.scheduleRepeat(delayMs);
  }

  @Styles pressedStyles() {
    .backgroundColor(backgroundKeyColor($r('app.color.key_item_gray_pressed'),
      this.backgroundKeyOpacity, this.backgroundThemeVersion, this.photoThemeEnabled && this.hasBackgroundPhoto))
  }

  @Styles normalStyles() {
    .backgroundColor(backgroundKeyColor($r('app.color.key_item_gray'),
      this.backgroundKeyOpacity, this.backgroundThemeVersion, this.photoThemeEnabled && this.hasBackgroundPhoto))
  }

  build() {
    Stack() {
      Image($rawfile('delete.svg'))
            .fillColor(gamingKeyColor(this.gamingPhase, this.gamingWave, this.gamingCenter, photoKeyColor($r('app.color.key_text'), this.photoThemeEnabled && this.hasBackgroundPhoto), this.pressing))
        .width(this.inputStyle.featurePicSize)
        .height(this.inputStyle.featurePicSize)
    }
    .backgroundColor(backgroundKeyColor($r('app.color.key_item_gray'),
      this.backgroundKeyOpacity, this.backgroundThemeVersion, this.photoThemeEnabled && this.hasBackgroundPhoto))
    .borderRadius(4)
    .outline(gamingKeyOutline(this.gamingPhase, this.gamingWave, this.gamingCenter, 4, this.pressing))
    .linearGradient(gamingKeyTint(this.gamingWave))
    .onAreaChange((_old: Area, area: Area) => {
      this.gamingCenter = gamingKeyCenter(area);
      gamingWaveTargets.register(this.gamingCenter, this.onGamingWave);
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        if (this.pressing) {
          return;
        }
        keyRollover.land();
        gamingPresses.down(event);
        this.pressing = true;
        this.pressStarted = Date.now();
        this.deleteOnce(true);
        this.scheduleRepeat(250);
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.stopRepeat();
      }
    })
    .width(this.keyWidth ?? this.inputStyle.switchButtonWidth)
    .height('100%')
    .id('deleteItem')
    .shadow({ radius: 1, color: photoKeyColor($r('app.color.shadow'), this.photoThemeEnabled && this.hasBackgroundPhoto), offsetY: 3 })
    .stateStyles({
      normal: this.normalStyles, pressed: this.pressedStyles
    })
  }
}
