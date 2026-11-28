import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CardData, CardSnapshot } from '../services/CardSnapshot';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhFormAbility';

/** 卡片 postCardAction message 的消息体。 */
interface FormActionMessage {
  msg?: string;
  doseId?: string;
}

/**
 * 「下次服药」卡片的 data provider。
 *
 * 只读 preferences 里的快照（CardData），**不碰 RDB、不 import AppStore**：
 * 卡片代码跑在独立进程，任何一次 onAddForm 卡住都会让桌面留白。
 *
 * 交互：
 * - 点卡片本体 → postCardAction router 打开 EntryAbility 并带 tab=0（今日页）；
 * - 点「已服」→ postCardAction message('confirm') + doseId → 这里把 doseId 写入 preferences
 *   待确认队列（pendingConfirmDoses），主进程下次前台消费后由今日页二次确认，卡片不直接写库。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  /** formId → 是否 2×4 宽卡片：onUpdateForm/onFormEvent 拿不到 dimension，只能记住 onAddForm 的结果。 */
  private wideCache: Map<string, boolean> = new Map<string, boolean>();

  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    let wide: boolean = false;
    try {
      const params: Record<string, Object> | undefined = want.parameters;
      if (params) {
        const dim: Object | undefined = params[formInfo.FormParam.DIMENSION_KEY];
        if (typeof dim === 'number') {
          wide = dim === formInfo.FormDimension.Dimension_2_4;
        } else if (typeof dim === 'string') {
          wide = dim === `${formInfo.FormDimension.Dimension_2_4}`;
        }
      }
    } catch (_e) {
      wide = false;
    }
    try {
      const params: Record<string, Object> | undefined = want.parameters;
      if (params) {
        const identity: Object | undefined = params[formInfo.FormParam.IDENTITY_KEY];
        if (typeof identity === 'string' && identity.length > 0) {
          this.wideCache.set(identity, wide);
        }
      }
    } catch (_e) {
      // 拿不到 formId 时只影响后续刷新时的尺寸判断，不影响首帧
    }
    return this.currentBinding(wide);
  }

  onUpdateForm(formId: string): void {
    // 卡片刷新失败只记日志，不影响主进程
    this.pushToForm(formId, this.wideOf(formId));
  }

  private wideOf(formId: string): boolean {
    const cached: boolean | undefined = this.wideCache.get(formId);
    return cached === true;
  }

  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, 'onFormEvent %{public}s', message);
    const action: FormActionMessage | null = EntryFormAbility.parseMessage(message);
    if (!action) return;
    if (action.msg === 'confirm' && action.doseId && action.doseId.length > 0) {
      CardSnapshot.appendPendingConfirmSync(this.context, action.doseId);
      // 卡片立即切成「待同步」，避免用户以为没点上
      this.pushToForm(formId, this.wideOf(formId));
      return;
    }
    if (action.msg === 'refresh') {
      this.pushToForm(formId, this.wideOf(formId));
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, 'onRemoveForm %{public}s', formId);
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  private currentBinding(wide: boolean): formBindingData.FormBindingData {
    const data: CardData = CardSnapshot.readSync(this.context);
    const pending: boolean = CardSnapshot.hasPendingConfirmSync(this.context);
    return CardSnapshot.buildPayload(data, pending, wide);
  }

  private pushToForm(formId: string, wide: boolean): void {
    try {
      const binding: formBindingData.FormBindingData = this.currentBinding(wide);
      formProvider.updateForm(formId, binding).catch((e: Error) => {
        hilog.warn(DOMAIN, TAG, 'updateForm failed: %{public}s', e.message);
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'pushToForm failed: %{public}s', EntryFormAbility.errText(e));
    }
  }

  private static parseMessage(message: string): FormActionMessage | null {
    if (!message || message.length === 0) return null;
    try {
      const parsed: FormActionMessage = JSON.parse(message) as FormActionMessage;
      return parsed;
    } catch (_e) {
      return null;
    }
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
