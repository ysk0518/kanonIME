/* Kanon IME: HarmonyOS runtime bindings and keyboard entry points. */

import { CandidateLabel, OpResult } from './ImeCoordinator';
import { EditorEdge, KanaModifier } from './InputEventTypes';
import { fromEditorDirection } from './EditorDirectionMap';
import { SDK_EDITOR_DIRECTIONS } from './SdkEditorDirections';
import { realEditorPort } from './RealEditorPort';
import { MozcEngine } from './MozcEngine';
import { NativeMozcBridge } from './NativeMozcBridge';
import { cancelEditorPreview } from './PreviewLifecycle';
import { ImeViewPublisher } from './ImeViewPublisher';
import { appStorageImeView } from './AppStorageImeView';
import { imeRuntimeBindings } from './AppStorageImeBindings';
import { editorAdapter } from './EditorAdapter';
import { englishPrediction } from './EnglishRuntime';
import { keyboardHaptics } from '../common/KeyboardHaptics';
import { perfBegin, perfEnd } from '../common/PerfTrace';
import { emojiHistory } from '../common/EmojiHistoryStorage';
import Log from '../model/Log';
import { EmptyEditorRead } from './ExternalEditorSync';
import { CandidateDeletionResult, ImeSession, ImeSessionPorts } from './ImeSession';
import { KeyPressPosition } from './KeyEdgeCorrection';

/** SDK access stays at the runtime boundary, shared by composing and direct input. */
async function sendEnterAction(epoch: number): Promise<void> {
  if (epoch !== realEditorPort.getEpoch()) { return; }
  const attr = await editorAdapter.queryAttribute();
  if (attr.ok && attr.value !== undefined && epoch === realEditorPort.getEpoch()) {
    await editorAdapter.sendEnterAction(attr.value.enterKeyType);
  }
}

class KanonIme {
  private nativeBridge: NativeMozcBridge = new NativeMozcBridge();
  private ports: ImeSessionPorts = {
    editor: realEditorPort,
    queryEmpty: async (): Promise<EmptyEditorRead> => {
      const result = await editorAdapter.queryEmpty();
      return { ok: result.ok, code: result.code, value: result.value };
    },
    cancelPreview: (): Promise<OpResult> => cancelEditorPreview(realEditorPort),
    bindings: imeRuntimeBindings,
    prediction: englishPrediction,
    viewPublisher: new ImeViewPublisher(appStorageImeView),
    engine: new MozcEngine(this.nativeBridge, true, (): boolean => imeRuntimeBindings.emojiSuggestionsEnabled()),
    enterKeyAction: (epoch: number): Promise<void> => sendEnterAction(epoch),
    log: (tag: string, message: string): void => { Log.showInfo(tag, message); }
  };
  private session: ImeSession = new ImeSession(this.ports);

  configureProfile(filesDirectory: string): void {
    this.nativeBridge.configureProfile(filesDirectory);
  }

  /**
   * Starts loading Mozc in the background. Creating its session takes about
   * 0.65 s on a cold start, off the UI thread; beginning when the IME is
   * created instead of when the keyboard page appears shortens the time the
   * keyboard is shown before Mozc can convert.
   */
  warmUpEngine(): void {
    this.nativeBridge.prepare().catch((): void => {});
  }

  async discardTypingText(): Promise<void> {
    await this.session.discardTypingText();
  }

  selectionChanged(begin: number, end: number): void {
    this.session.selectionChanged(begin, end);
  }

  textChanged(empty: boolean): void {
    this.session.textChanged(empty);
  }

  editorVisibilityChanged(): void {
    this.session.editorVisibilityChanged();
  }

  async keyText(ch: string, feedback: boolean = true, position?: KeyPressPosition): Promise<void> {
    const perfId: number = perfBegin('key.down');
    if (feedback) { keyboardHaptics.key(); }
    await this.session.keyText(ch, position);
    perfEnd('key.done', perfId);
  }

  async keyPaste(value: string): Promise<boolean> {
    return this.session.keyPaste(value);
  }

  async keyEmoji(value: string): Promise<void> {
    keyboardHaptics.key();
    const remember: boolean = this.ports.bindings.predictionAllowed();
    if (await this.keyPaste(value) && remember) { emojiHistory.remember(value); }
  }

  async keyKana(kana: string): Promise<void> {
    const perfId: number = perfBegin('key.down');
    keyboardHaptics.key();
    await this.session.keyKana(kana);
    perfEnd('key.done', perfId);
  }

  async keyToggleTap(key: string, uppercase: boolean): Promise<void> {
    const perfId: number = perfBegin('key.down');
    keyboardHaptics.key();
    await this.session.keyToggleTap(key, uppercase);
    perfEnd('key.done', perfId);
  }

  toggleInputEnabled(): boolean { return this.ports.bindings.toggleInputEnabled(); }

  async keyToggleRight(): Promise<void> {
    keyboardHaptics.key();
    await this.session.keyToggleRight();
  }

  async keyToggleBack(): Promise<void> {
    keyboardHaptics.key();
    await this.session.keyToggleBack();
  }

  endToggleInput(): void { this.session.endToggleInput(); }

  async modifyKana(modifier?: KanaModifier): Promise<void> {
    keyboardHaptics.key();
    await this.session.modifyKana(modifier);
  }

  async keySpace(feedback: boolean = true): Promise<void> {
    if (feedback) { keyboardHaptics.key(); }
    await this.session.keySpace();
  }

  async keyReturn(feedback: boolean = true): Promise<void> {
    if (feedback) { keyboardHaptics.key(); }
    await this.session.keyReturn();
  }

  async keyDelete(feedback: boolean = true): Promise<void> {
    if (feedback) { keyboardHaptics.key(); }
    await this.session.keyDelete();
  }

  async keyDeleteForward(feedback: boolean = true): Promise<void> {
    if (feedback) { keyboardHaptics.key(); }
    await this.session.keyDeleteForward();
  }

  async keyUndoEnglish(): Promise<void> {
    await this.session.keyUndoEnglish();
  }

  async keyUndo(): Promise<void> {
    keyboardHaptics.key();
    await this.session.keyUndo();
  }

  forgetJapaneseCommit(): Promise<void> { return this.session.forgetJapaneseCommit(); }

  async keyMove(direction: number, feedback: boolean = true): Promise<void> {
    if (feedback) { keyboardHaptics.key(); }
    await this.session.keyMove(fromEditorDirection(direction, SDK_EDITOR_DIRECTIONS));
  }

  async keySelectMove(direction: number): Promise<void> {
    keyboardHaptics.key();
    await this.session.keySelectMove(fromEditorDirection(direction, SDK_EDITOR_DIRECTIONS));
  }

  async keySelectEdge(edge: EditorEdge): Promise<void> {
    keyboardHaptics.key();
    await this.session.keySelectEdge(edge);
  }

  async keySelectAll(): Promise<void> {
    keyboardHaptics.key();
    await this.session.keySelectAll();
  }

  async keyMoveBegin(): Promise<void> {
    keyboardHaptics.key();
    await this.session.keyMoveBegin();
  }

  async keyMoveEnd(): Promise<void> {
    keyboardHaptics.key();
    await this.session.keyMoveEnd();
  }

  async selectCandidate(id: number): Promise<void> {
    keyboardHaptics.key();
    await this.session.selectCandidate(id);
  }

  deleteLearnedCandidate(candidate: CandidateLabel): Promise<CandidateDeletionResult> {
    return this.session.deleteLearnedCandidate(candidate);
  }

  async partialCommit(): Promise<void> {
    keyboardHaptics.key();
    await this.session.partialCommit();
  }

  async cancelCompose(): Promise<void> {
    await this.session.cancelCompose();
  }

  async revertConversion(): Promise<void> {
    await this.session.revertConversion();
  }

  async switchMode(): Promise<void> {
    await this.session.switchMode();
  }

  async toggleLayout(fromNumberMode: boolean = false): Promise<boolean> {
    if (!this.session.flickEnabled()) { return false; }
    keyboardHaptics.key();
    return this.session.toggleLayout(fromNumberMode);
  }

  async prepare(): Promise<void> {
    await this.session.prepare();
  }

  async applyLayoutConfig(value: string): Promise<boolean> {
    return this.session.applyLayoutConfig(value);
  }

  getCandidates(): CandidateLabel[] {
    return this.session.getCandidates();
  }

  getCandidateLabelAt(index: number): string {
    return this.session.getCandidateLabelAt(index);
  }

  getCandidateIdAt(index: number): number {
    return this.session.getCandidateIdAt(index);
  }

  getCandidateSlotCount(): number {
    return this.session.getCandidateSlotCount();
  }

  getCandidateIds(): string {
    return this.session.getCandidateIds();
  }

  getCandidateLens2(): string {
    return this.session.getCandidateLens2();
  }

  getMode(): string {
    return this.session.getMode();
  }
}

export const kanonIme: KanonIme = new KanonIme();
