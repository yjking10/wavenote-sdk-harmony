import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { WaveNoteSDK } from '@wavenote/sdk';

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index');
  }

  onForeground(): void {
    WaveNoteSDK.getInstance(this.context).setForeground(true);
  }

  onBackground(): void {
    WaveNoteSDK.getInstance(this.context).setForeground(false);
  }

  onDestroy(): void {
    WaveNoteSDK.getInstance(this.context).clearConfiguration();
  }
}
