import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';

// API 待真机验证：AES-GCM 走 cryptoFramework，模拟器上首次生成密钥可能较慢，失败一律降级为 ''。
const DOMAIN: number = 0x0001;
const TAG: string = 'FhCryptoVault';

/** 「AES256|GCM」：GCM 不需要 padding，密钥 32 字节，IV 12 字节，认证标签 16 字节。 */
const TRANSFORM: string = 'AES256|GCM|PKCS7';
const KEY_PREF: string = 'vaultAesKeyB64';
const AAD_TEXT: string = 'FamilyHealthReportImageV1';
const IV_BYTES: number = 12;
const TAG_BYTES: number = 16;
const MAGIC: number[] = [0x46, 0x48, 0x45, 0x31]; // "FHE1"

/**
 * 报告原图加密仓（AES-256-GCM）。
 *
 * 文件布局：`FHE1`(4B) + IV(12B) + 密文 + authTag(16B)，扩展名 `.fhe`，落在 `filesDir/reports`（el2 沙箱）。
 * 密钥 32 字节随机生成后以 base64 存在 preferences：
 * - 该目录只有本应用可读，数据库本身另有 S3 加密；
 * - 生产环境应改为 Asset Store Kit / HUKS 托管（不新增权限，但需额外的密钥迁移逻辑），
 *   当前版本为演示与审核可复现，保留 preferences 方案并在隐私页如实说明「端侧加密」。
 *
 * 约定：任何失败都返回 ''，绝不阻断报告归档（ScanSheet 会退化为保存原始 uri）。
 */
export class CryptoVault {
  private static keyCache: cryptoFramework.SymKey | null = null;

  /** 加密图片 → 沙箱相对路径 `reports/xxx.fhe`；失败 ''。 */
  static async encryptImage(ctx: common.UIAbilityContext, sourceUriOrPath: string): Promise<string> {
    if (!ctx || !sourceUriOrPath) return '';
    try {
      const plain: Uint8Array = CryptoVault.readBytes(sourceUriOrPath);
      if (plain.length === 0) {
        hilog.warn(DOMAIN, TAG, 'encryptImage: empty source');
        return '';
      }
      const key: cryptoFramework.SymKey | null = await CryptoVault.loadKey(ctx);
      if (!key) return '';
      const iv: Uint8Array = await CryptoVault.randomBytes(IV_BYTES);
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(TRANSFORM);
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: iv },
        aad: { data: CryptoVault.stringToBytes(AAD_TEXT) },
        authTag: { data: new Uint8Array(TAG_BYTES) }
      };
      await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, params);
      const output: cryptoFramework.DataBlob = await cipher.doFinal({ data: plain });
      if (!output || !output.data) return '';
      const cipherBytes: Uint8Array = new Uint8Array(output.data);
      if (cipherBytes.length <= TAG_BYTES) return '';

      const packed: Uint8Array = new Uint8Array(MAGIC.length + IV_BYTES + cipherBytes.length);
      for (let i = 0; i < MAGIC.length; i++) {
        packed[i] = MAGIC[i];
      }
      packed.set(iv, MAGIC.length);
      packed.set(cipherBytes, MAGIC.length + IV_BYTES);

      const absDir: string = `${ctx.filesDir}/${AppConstants.IMAGE_DIR}`;
      CryptoVault.ensureDir(absDir);
      const name: string = `img_${Date.now()}_${CryptoVault.randomHex(4)}`;
      const relative: string = `${AppConstants.IMAGE_DIR}/${name}.fhe`;
      CryptoVault.writeBytes(`${ctx.filesDir}/${relative}`, packed);
      hilog.info(DOMAIN, TAG, 'image encrypted bytes=%{public}d', plain.length);
      return relative;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'encryptImage failed: %{public}s', CryptoVault.errText(e));
      return '';
    }
  }

  /** 解密到 cacheDir 临时文件，返回可直接给 Image() 的绝对路径；失败 ''。 */
  static async decryptToTemp(ctx: common.UIAbilityContext, relativePath: string): Promise<string> {
    if (!ctx || !relativePath) return '';
    try {
      const packed: Uint8Array = CryptoVault.readBytes(`${ctx.filesDir}/${relativePath}`);
      if (packed.length <= MAGIC.length + IV_BYTES + TAG_BYTES) return '';
      for (let i = 0; i < MAGIC.length; i++) {
        if (packed[i] !== MAGIC[i]) {
          hilog.warn(DOMAIN, TAG, 'decryptToTemp: bad magic');
          return '';
        }
      }
      const iv: Uint8Array = packed.slice(MAGIC.length, MAGIC.length + IV_BYTES);
      const payload: Uint8Array = packed.slice(MAGIC.length + IV_BYTES);
      const tag: Uint8Array = payload.slice(payload.length - TAG_BYTES);
      const cipherText: Uint8Array = payload.slice(0, payload.length - TAG_BYTES);

      const key: cryptoFramework.SymKey | null = await CryptoVault.loadKey(ctx);
      if (!key) return '';
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(TRANSFORM);
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: iv },
        aad: { data: CryptoVault.stringToBytes(AAD_TEXT) },
        authTag: { data: tag }
      };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, params);
      const output: cryptoFramework.DataBlob = await cipher.doFinal({ data: cipherText });
      if (!output || !output.data) return '';
      const plain: Uint8Array = new Uint8Array(output.data);
      const tempPath: string = `${ctx.cacheDir}/fh_report_${Date.now()}_${CryptoVault.randomHex(3)}.jpg`;
      CryptoVault.writeBytes(tempPath, plain);
      return tempPath;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'decryptToTemp failed: %{public}s', CryptoVault.errText(e));
      return '';
    }
  }

  /** 删除加密原图（幂等，失败仅记日志）。 */
  static async deleteImage(ctx: common.UIAbilityContext, relativePath: string): Promise<void> {
    if (!ctx || !relativePath) return;
    try {
      const abs: string = `${ctx.filesDir}/${relativePath}`;
      if (fs.accessSync(abs)) {
        fs.unlinkSync(abs);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'deleteImage failed: %{public}s', CryptoVault.errText(e));
    }
  }

  /** 抹除数据时清空整个加密原图目录。 */
  static async clearAllImages(ctx: common.UIAbilityContext): Promise<void> {
    if (!ctx) return;
    try {
      const absDir: string = `${ctx.filesDir}/${AppConstants.IMAGE_DIR}`;
      if (!fs.accessSync(absDir)) return;
      const names: string[] = fs.listFileSync(absDir);
      for (let i = 0; i < names.length; i++) {
        try {
          fs.unlinkSync(`${absDir}/${names[i]}`);
        } catch (_e) {
          // 单个文件删不掉不影响整体抹除
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'clearAllImages failed: %{public}s', CryptoVault.errText(e));
    }
  }

  // ------------------------------------------------------------------ 内部工具

  private static async loadKey(ctx: common.UIAbilityContext): Promise<cryptoFramework.SymKey | null> {
    if (CryptoVault.keyCache) return CryptoVault.keyCache;
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      const generator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
      const stored: string = await prefs.get(KEY_PREF, '') as string;
      let key: cryptoFramework.SymKey;
      if (stored && stored.length > 0) {
        const raw: Uint8Array = new util.Base64Helper().decodeSync(stored);
        key = await generator.convertKey({ data: raw });
      } else {
        key = await generator.generateSymKey();
        const encoded: cryptoFramework.DataBlob = key.getEncoded();
        await prefs.put(KEY_PREF, new util.Base64Helper().encodeToStringSync(new Uint8Array(encoded.data)));
        await prefs.flush();
        hilog.info(DOMAIN, TAG, 'new AES256 image key generated');
      }
      CryptoVault.keyCache = key;
      return key;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'loadKey failed: %{public}s', CryptoVault.errText(e));
      return null;
    }
  }

  private static async randomBytes(len: number): Promise<Uint8Array> {
    const random: cryptoFramework.Random = cryptoFramework.createRandom();
    const blob: cryptoFramework.DataBlob = await random.generateRandom(len);
    return new Uint8Array(blob.data);
  }

  private static randomHex(bytes: number): string {
    const chars: string = '0123456789abcdef';
    let out: string = '';
    for (let i = 0; i < bytes; i++) {
      out += chars.charAt(Math.floor(Math.random() * 16));
    }
    return out;
  }

  private static stringToBytes(str: string): Uint8Array {
    return new util.TextEncoder().encodeInto(str);
  }

  private static readBytes(pathOrUri: string): Uint8Array {
    const file: fs.File = fs.openSync(pathOrUri, fs.OpenMode.READ_ONLY);
    try {
      const stat: fs.Stat = fs.statSync(file.fd);
      const size: number = stat.size;
      if (size <= 0) return new Uint8Array(0);
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      let read: number = 0;
      while (read < size) {
        const once: number = fs.readSync(file.fd, buffer, { offset: read, length: size - read });
        if (once <= 0) break;
        read += once;
      }
      return new Uint8Array(buffer.slice(0, read));
    } finally {
      fs.closeSync(file);
    }
  }

  private static writeBytes(absPath: string, bytes: Uint8Array): void {
    const file: fs.File = fs.openSync(absPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(bytes.length);
      new Uint8Array(buffer).set(bytes);
      fs.writeSync(file.fd, buffer);
    } finally {
      fs.closeSync(file);
    }
  }

  private static ensureDir(absDir: string): void {
    if (fs.accessSync(absDir)) return;
    fs.mkdirSync(absDir, true);
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
