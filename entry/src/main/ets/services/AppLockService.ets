import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhAppLock';

/** 存储格式：sha256$<saltBase64>$<hashBase64>，salt 16 字节随机，哈希 32 字节。 */
const PREFIX: string = 'sha256';
const SALT_BYTES: number = 16;
const MAX_FAILURES: number = 5;
const LOCKOUT_MS: number = 5 * 60 * 1000;

/**
 * 应用锁 PIN（4 位数字，加盐 SHA-256）。
 *
 * 为什么不存明文：PIN 空间只有 1e4，必须避免「拿到 preferences 就知道密码」；
 * 加盐可防彩虹表，5 次错误锁定 5 分钟可挡住暴力枚举（进程内计数，重启清零）。
 *
 * 说明：Settings 里只存 hash 串（AppSettings.appLockPin），不新增任何权限；
 * 生物识别（人脸/指纹）需要 `ohos.permission.ACCESS_BIOMETRIC` 与 userAuthn 交互，本版本未接入。
 */
export class AppLockService {
  private static failCount: number = 0;
  private static lockedUntil: number = 0;

  /** 4 位纯数字。 */
  static isValidPin(pin: string): boolean {
    if (!pin) return false;
    return /^\d{4}$/.test(pin);
  }

  static isLockedOut(now: number): boolean {
    if (AppLockService.lockedUntil <= 0) return false;
    if (now >= AppLockService.lockedUntil) {
      AppLockService.lockedUntil = 0;
      AppLockService.failCount = 0;
      return false;
    }
    return true;
  }

  static lockoutRemainingSeconds(now: number): number {
    if (AppLockService.lockedUntil <= now) return 0;
    return Math.ceil((AppLockService.lockedUntil - now) / 1000);
  }

  /** 生成加盐哈希串；非法 PIN 返回 ''。 */
  static async hashPin(pin: string): Promise<string> {
    if (!AppLockService.isValidPin(pin)) return '';
    try {
      const salt: Uint8Array = await AppLockService.randomBytes(SALT_BYTES);
      const hash: Uint8Array = await AppLockService.sha256(AppLockService.concat(salt, AppLockService.stringToBytes(pin)));
      const helper: util.Base64Helper = new util.Base64Helper();
      return `${PREFIX}$${helper.encodeToStringSync(salt)}$${helper.encodeToStringSync(hash)}`;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'hashPin failed: %{public}s', AppLockService.errText(e));
      return '';
    }
  }

  /** 校验 PIN；成功清零失败计数，失败累计到 5 次后锁定 5 分钟。 */
  static async verifyPin(pin: string, stored: string): Promise<boolean> {
    const now: number = Date.now();
    if (AppLockService.isLockedOut(now)) {
      hilog.warn(DOMAIN, TAG, 'verify rejected: locked out');
      return false;
    }
    if (!stored || stored.length === 0) return false;
    if (!AppLockService.isValidPin(pin)) {
      AppLockService.recordFailure(now);
      return false;
    }
    try {
      const parts: string[] = stored.split('$');
      if (parts.length !== 3 || parts[0] !== PREFIX) return false;
      const helper: util.Base64Helper = new util.Base64Helper();
      const salt: Uint8Array = helper.decodeSync(parts[1]);
      const expected: string = parts[2];
      const actual: Uint8Array = await AppLockService.sha256(
        AppLockService.concat(salt, AppLockService.stringToBytes(pin)));
      const actualB64: string = helper.encodeToStringSync(actual);
      const ok: boolean = AppLockService.constantEquals(expected, actualB64);
      if (ok) {
        AppLockService.failCount = 0;
        AppLockService.lockedUntil = 0;
      } else {
        AppLockService.recordFailure(now);
      }
      return ok;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'verifyPin failed: %{public}s', AppLockService.errText(e));
      return false;
    }
  }

  /** 剩余可尝试次数（页面提示用）。 */
  static remainingAttempts(): number {
    const left: number = MAX_FAILURES - AppLockService.failCount;
    return left > 0 ? left : 0;
  }

  private static recordFailure(now: number): void {
    AppLockService.failCount++;
    if (AppLockService.failCount >= MAX_FAILURES) {
      AppLockService.lockedUntil = now + LOCKOUT_MS;
      AppLockService.failCount = 0;
      hilog.warn(DOMAIN, TAG, 'too many failures, locked for 5 minutes');
    }
  }

  private static async sha256(data: Uint8Array): Promise<Uint8Array> {
    const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
    await md.update({ data: data });
    const digest: cryptoFramework.DataBlob = await md.digest();
    return new Uint8Array(digest.data);
  }

  private static async randomBytes(len: number): Promise<Uint8Array> {
    const random: cryptoFramework.Random = cryptoFramework.createRandom();
    const blob: cryptoFramework.DataBlob = await random.generateRandom(len);
    return new Uint8Array(blob.data);
  }

  private static stringToBytes(str: string): Uint8Array {
    return new util.TextEncoder().encodeInto(str);
  }

  private static concat(a: Uint8Array, b: Uint8Array): Uint8Array {
    const out: Uint8Array = new Uint8Array(a.length + b.length);
    out.set(a, 0);
    out.set(b, a.length);
    return out;
  }

  private static constantEquals(a: string, b: string): boolean {
    if (a.length !== b.length) return false;
    let diff: number = 0;
    for (let i = 0; i < a.length; i++) {
      diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
    }
    return diff === 0;
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
