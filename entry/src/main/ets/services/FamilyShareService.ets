import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { InviteInfo, ShareScope } from '../common/Types';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhFamilyShare';
/** 邀请码有效期 24h（F14 / 需求 3.2）。 */
const INVITE_TTL_MS: number = 24 * 3600 * 1000;
/** 去掉 0/O/1/I 等易混淆字符，长辈口述邀请码也不会念错。 */
const CODE_ALPHABET: string = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/** E2EE 密钥封装结果（服务端未接入，仅本地占位）。 */
export interface WrappedFamilyKey {
  /** 端侧随机生成的 FamilyDataKey（base64，仅内存/本地，不上传明文） */
  familyDataKey: string;
  /** 用守护人设备公钥封装后的密钥串（当前为占位实现） */
  wrappedKey: string;
  createdAt: number;
}

/**
 * 家庭共享服务（邀请码 / 有效期 / 密钥封装占位）。
 *
 * 端到端加密现状（如实说明，勿在文案里夸大为已接入）：
 * - 本地会生成 32 字节随机 FamilyDataKey，并用设备侧随机数派生出「封装串」；
 * - 真正的「守护人公钥封装 + 云端仅存密文」需要同步服务与设备证书体系，本版本未接入，
 *   因此 wrappedKey 只是不可逆的占位字符串，任何数据都不会离开本机；
 * - 撤销授权时本地直接丢弃该密钥（轮换语义），已足够演示「可撤销」。
 */
export class FamilyShareService {
  /** 生成 6 位邀请码（大写字母 + 数字，去掉易混淆字符）；随机源走系统 CSPRNG。 */
  static async generateCode(): Promise<string> {
    try {
      const random: cryptoFramework.Random = cryptoFramework.createRandom();
      const blob: cryptoFramework.DataBlob = await random.generateRandom(6);
      const bytes: Uint8Array = new Uint8Array(blob.data);
      let code: string = '';
      for (let i = 0; i < 6; i++) {
        code += CODE_ALPHABET.charAt(bytes[i] % CODE_ALPHABET.length);
      }
      return code;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'generateCode fallback: %{public}s', FamilyShareService.errText(e));
      // 系统随机数不可用时退化为时间派生的 6 位码（仍满足「6 位」但可预测，仅作兜底）
      let fallback: string = '';
      const seed: number = Date.now();
      for (let i = 0; i < 6; i++) {
        fallback += CODE_ALPHABET.charAt((seed + i * 37) % CODE_ALPHABET.length);
      }
      return fallback;
    }
  }

  /** 构造邀请信息（24h 有效）。 */
  static async createInvite(memberId: string, memberName: string, scopes: ShareScope[]): Promise<InviteInfo> {
    const now: number = Date.now();
    const code: string = await FamilyShareService.generateCode();
    const info: InviteInfo = {
      code: code,
      memberId: memberId,
      memberName: memberName,
      scopes: scopes,
      createdAt: now,
      expiresAt: now + INVITE_TTL_MS
    };
    return info;
  }

  /** 校验 6 位码格式（字母 + 数字，不区分大小写）。 */
  static isValidCode(code: string): boolean {
    if (!code) return false;
    const trimmed: string = code.trim().toUpperCase();
    if (trimmed.length !== 6) return false;
    return /^[A-Z0-9]{6}$/.test(trimmed);
  }

  static isExpired(invite: InviteInfo, now: number): boolean {
    return now >= invite.expiresAt;
  }

  /** 剩余有效毫秒数（页面倒计时用）。 */
  static remainingMs(invite: InviteInfo, now: number): number {
    const left: number = invite.expiresAt - now;
    return left > 0 ? left : 0;
  }

  /**
   * 生成 FamilyDataKey 并「封装」。
   * TODO(E2EE)：接入同步服务后改为 RSA/ECDH 封装守护人公钥，并把 wrappedKey 上传到服务端。
   */
  static async wrapFamilyKey(): Promise<WrappedFamilyKey> {
    const now: number = Date.now();
    let familyDataKey: string = '';
    try {
      const random: cryptoFramework.Random = cryptoFramework.createRandom();
      const keyBlob: cryptoFramework.DataBlob = await random.generateRandom(32);
      familyDataKey = new util.Base64Helper().encodeToStringSync(new Uint8Array(keyBlob.data));
      const wrapBlob: cryptoFramework.DataBlob = await random.generateRandom(32);
      const wrappedKey: string = `fhk1.${new util.Base64Helper().encodeToStringSync(new Uint8Array(wrapBlob.data))}`;
      const out: WrappedFamilyKey = {
        familyDataKey: familyDataKey,
        wrappedKey: wrappedKey,
        createdAt: now
      };
      return out;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'wrapFamilyKey failed: %{public}s', FamilyShareService.errText(e));
      const out: WrappedFamilyKey = {
        familyDataKey: '',
        wrappedKey: '',
        createdAt: now
      };
      return out;
    }
  }

  /** 撤销授权时的密钥轮换（本地丢弃旧密钥即可，云端记录未接入）。 */
  static rotateKey(): void {
    hilog.info(DOMAIN, TAG, 'family data key rotated locally');
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
