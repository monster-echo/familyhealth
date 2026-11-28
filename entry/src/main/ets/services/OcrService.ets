import { image } from '@kit.ImageKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

// API 待真机验证：Core Vision Kit 只在真机/带 HMS 的模拟器上可用，模拟器缺能力时下面全部走降级分支。
const DOMAIN: number = 0x0001;
const TAG: string = 'FhOcr';

/**
 * 端侧文字识别封装（Core Vision Kit · textRecognition）。
 *
 * 设计约束：
 * - **绝不把异常抛给 UI**：识别失败一律返回 ''，页面回退到 ReportParser.demoDraft；
 * - 静态可用性用 canIUse 同步判断，真正的 `textRecognition.init()` 延迟到首次识别（避免拖慢冷启动）；
 * - 入参同时支持 photo picker 返回的 `file://media/...` uri 与沙箱绝对路径（`image.createImageSource(uri)` 两者都收）；
 * - 识别全程本地完成，不上传任何图像（隐私承诺）。
 */
export class OcrService {
  /** 0=未探测 1=可用 2=不可用 */
  private static probeState: number = 0;
  private static usable: boolean = false;
  private static initState: number = 0;
  private static inited: boolean = false;

  /** 同步可用性判断（capability + API 存在性），供页面决定是否直接走示例数据。 */
  static available(): boolean {
    if (OcrService.probeState !== 0) return OcrService.usable;
    OcrService.probeState = 2;
    try {
      const hasCap: boolean = canIUse('SystemCapability.AI.OCR.TextRecognition');
      OcrService.usable = hasCap && typeof textRecognition.recognizeText === 'function';
    } catch (e) {
      OcrService.usable = false;
      hilog.warn(DOMAIN, TAG, 'probe ocr failed: %{public}s', OcrService.errText(e));
    }
    OcrService.probeState = 1;
    hilog.info(DOMAIN, TAG, 'ocr available=%{public}s', `${OcrService.usable}`);
    return OcrService.usable;
  }

  /** 延迟初始化：识别服务是独立进程/模型，首次调用前 init 一次即可，失败后不再重试。 */
  private static async ensureReady(): Promise<boolean> {
    if (!OcrService.available()) return false;
    if (OcrService.initState === 1) return OcrService.inited;
    if (OcrService.initState === 2) return false;
    try {
      OcrService.inited = await textRecognition.init();
      OcrService.initState = 1;
      hilog.info(DOMAIN, TAG, 'ocr init=%{public}s', `${OcrService.inited}`);
      return OcrService.inited;
    } catch (e) {
      OcrService.initState = 2;
      hilog.warn(DOMAIN, TAG, 'ocr init failed: %{public}s', OcrService.errText(e));
      return false;
    }
  }

  /**
   * 识别图片文字。
   * @param imageUriOrPath photo picker uri（file://media/...）或沙箱路径
   * @returns 全文（行之间以 \n 分隔）；任意失败返回 ''
   */
  static async recognize(imageUriOrPath: string): Promise<string> {
    if (!imageUriOrPath || imageUriOrPath.length === 0) return '';
    const ready: boolean = await OcrService.ensureReady();
    if (!ready) return '';
    let source: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    try {
      source = image.createImageSource(imageUriOrPath);
      if (!source) return '';
      pixelMap = await source.createPixelMap({ editable: false, desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
      const visionInfo: textRecognition.VisionInfo = { pixelMap: pixelMap };
      const config: textRecognition.TextRecognitionConfiguration = { isDirectionDetectionSupported: false };
      const result: textRecognition.TextRecognitionResult = await textRecognition.recognizeText(visionInfo, config);
      const text: string = result && result.value ? result.value : '';
      hilog.info(DOMAIN, TAG, 'ocr done chars=%{public}d', text.length);
      return text;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'recognize failed: %{public}s', OcrService.errText(e));
      return '';
    } finally {
      if (pixelMap) {
        try {
          await pixelMap.release();
        } catch (_e) {
          // 释放失败不影响结果
        }
      }
      if (source) {
        try {
          await source.release();
        } catch (_e) {
          // 释放失败不影响结果
        }
      }
    }
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
