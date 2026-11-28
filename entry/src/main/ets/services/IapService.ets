import { common } from '@kit.AbilityKit';
import { iap } from '@kit.IAPKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ProTier } from '../common/Types';
import { AppConstants } from '../common/Constants';

// API 待真机验证：IAP 需要 AGC 后台配置订阅商品 + 已登录华为账号的真机，模拟器一律走降级分支。
const DOMAIN: number = 0x0001;
const TAG: string = 'FhIap';
const UNSUPPORTED_MSG: string = '当前设备不支持应用内购买，请升级系统或在真机使用';
const NO_PRODUCT_MSG: string = '商品暂未上架（需在 AGC 配置订阅商品后生效）';

/** 契约 v1.1 第 9 节：会员商品展示项。 */
export interface IapProductDisplay {
  productId: string;
  title: string;
  priceText: string;
  period: string;
  description: string;
}

/** 契约 v1.1 第 9 节：购买/恢复结果。 */
export interface IapPurchaseResult {
  ok: boolean;
  tier: ProTier;
  message: string;
}

/** 订单 JWS 载荷（只取需要的字段，不校验签名：纯客户端无服务端验签条件）。 */
interface PurchaseOrderPayload {
  productId?: string;
  purchaseToken?: string;
  purchaseOrderId?: string;
  purchaseOrderRevocationReasonCode?: string;
}

interface RawOrderData {
  jwsPurchaseOrder?: string;
}

/**
 * 华为应用内支付（IAP Kit）封装。
 *
 * 关键点：
 * - 商品为**自动续期订阅**（AUTORENEWABLE），月度 / 年度两个商品 ID 与 AppConstants 保持一致；
 * - 无 AGC 商品配置、未登录华为账号、模拟器等场景 `isSupported()` 返回 false，页面显示降级提示，
 *   绝不让异常穿透到 UI；
 * - 购买成功后由页面调 `AppStore.setProTier(tier)` 落库（本服务不依赖 AppStore，避免循环 import）。
 */
export class IapService {
  /** 顺序按契约 [monthly, yearly]：页面默认选中 index=1（年卡，主推）。 */
  static readonly defaultProducts: IapProductDisplay[] = [
    {
      productId: AppConstants.IAP_PRODUCT_MONTHLY,
      title: '家康档 Pro 月卡',
      priceText: AppConstants.PRO_PRICE_TEXT_MONTHLY,
      period: '每月',
      description: '成员上限 10 位 · 无限端侧解析 · 异地漏服通知 · 就诊摘要导出'
    },
    {
      productId: AppConstants.IAP_PRODUCT_YEARLY,
      title: '家康档 Pro 年卡',
      priceText: AppConstants.PRO_PRICE_TEXT_YEARLY,
      period: '每年',
      description: '成员上限 10 位 · 无限端侧解析 · 异地漏服通知 · 就诊摘要导出'
    }
  ];

  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Payment.IAP') && iap.ProductType.AUTORENEWABLE !== undefined;
    } catch (_e) {
      return false;
    }
  }

  /** 查询应用市场商品；查不到时返回本地占位文案（页面可据此提示「未同步」）。 */
  static async queryProducts(ctx: common.UIAbilityContext): Promise<IapProductDisplay[]> {
    if (!IapService.isSupported()) return IapService.defaultProducts;
    try {
      const param: iap.QueryProductsParameter = {
        productType: iap.ProductType.AUTORENEWABLE,
        productIds: [AppConstants.IAP_PRODUCT_MONTHLY, AppConstants.IAP_PRODUCT_YEARLY]
      };
      const products = await iap.queryProducts(ctx, param);
      if (!products || products.length === 0) {
        hilog.warn(DOMAIN, TAG, 'queryProducts empty');
        return IapService.defaultProducts;
      }
      const out: IapProductDisplay[] = [];
      for (let i = 0; i < IapService.defaultProducts.length; i++) {
        const fallback: IapProductDisplay = IapService.defaultProducts[i];
        let matchedIndex: number = -1;
        for (let j = 0; j < products.length; j++) {
          if (products[j].id === fallback.productId) matchedIndex = j;
        }
        if (matchedIndex < 0) {
          out.push(fallback);
          continue;
        }
        const name: string = products[matchedIndex].name;
        const desc: string = products[matchedIndex].description;
        const localPrice: string | undefined = products[matchedIndex].localPrice;
        const price: string = localPrice && localPrice.length > 0 ? localPrice : products[matchedIndex].price;
        out.push({
          productId: fallback.productId,
          title: name && name.length > 0 ? name : fallback.title,
          priceText: price && price.length > 0 ? price : fallback.priceText,
          period: fallback.period,
          description: desc && desc.length > 0 ? desc : fallback.description
        });
      }
      return out;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'queryProducts failed: %{public}s', IapService.errText(e));
      return IapService.defaultProducts;
    }
  }

  /** 拉起收银台购买订阅。成功返回 ok=true + 对应 tier，页面再调 AppStore.setProTier。 */
  static async purchase(ctx: common.UIAbilityContext, productId: string): Promise<IapPurchaseResult> {
    if (!IapService.isSupported()) {
      return { ok: false, tier: 'free', message: UNSUPPORTED_MSG };
    }
    const product: IapProductDisplay | null = IapService.productOf(productId);
    if (!product) {
      return { ok: false, tier: 'free', message: NO_PRODUCT_MSG };
    }
    try {
      const param: iap.PurchaseParameter = {
        productId: product.productId,
        productType: iap.ProductType.AUTORENEWABLE
      };
      const result = await iap.createPurchase(ctx, param);
      const raw: string = result && result.purchaseData ? result.purchaseData : '';
      if (raw.length === 0) {
        return { ok: false, tier: 'free', message: '支付未完成' };
      }
      const payload: PurchaseOrderPayload | null = IapService.decodeOrder(raw);
      if (!payload) {
        // 解析失败不代表没付钱：提示用户走「恢复购买」而不是重复支付
        return { ok: false, tier: 'free', message: '支付结果解析失败，请点「恢复购买」重试' };
      }
      if (payload.purchaseOrderRevocationReasonCode) {
        return { ok: false, tier: 'free', message: '支付未完成或已撤销' };
      }
      await IapService.finishOrder(ctx, payload);
      const tier: ProTier = IapService.tierOf(payload.productId ? payload.productId : product.productId);
      hilog.info(DOMAIN, TAG, 'purchase ok product=%{public}s', product.productId);
      return { ok: true, tier: tier, message: `已开通「${product.title}」` };
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'purchase failed: %{public}s', IapService.errText(e));
      return { ok: false, tier: 'free', message: IapService.friendlyError(e) };
    }
  }

  /** 恢复购买：查当前账号下仍有效的订阅权益（换机 / 重装后使用）。 */
  static async restore(ctx: common.UIAbilityContext): Promise<IapPurchaseResult> {
    if (!IapService.isSupported()) {
      return { ok: false, tier: 'free', message: UNSUPPORTED_MSG };
    }
    try {
      let best: ProTier = 'free';
      let token: string | undefined = undefined;
      for (let page = 0; page < 5; page++) {
        const param: iap.QueryPurchasesParameter = {
          productType: iap.ProductType.AUTORENEWABLE,
          queryType: iap.PurchaseQueryType.CURRENT_ENTITLEMENT
        };
        if (token) param.continuationToken = token;
        const res = await iap.queryPurchases(ctx, param);
        const list: string[] = res.purchaseDataList ? res.purchaseDataList : [];
        for (let i = 0; i < list.length; i++) {
          const payload: PurchaseOrderPayload | null = IapService.decodeOrder(list[i]);
          if (!payload) continue;
          if (payload.purchaseOrderRevocationReasonCode) continue;
          const tier: ProTier = IapService.tierOf(payload.productId ? payload.productId : '');
          if (IapService.rank(tier) > IapService.rank(best)) best = tier;
          await IapService.finishOrder(ctx, payload);
        }
        token = res.continuationToken;
        if (!token || token.length === 0) break;
      }
      if (best === 'free') {
        return { ok: false, tier: 'free', message: '当前华为账号未查询到有效订阅' };
      }
      return { ok: true, tier: best, message: '已恢复 Pro 权益' };
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'restore failed: %{public}s', IapService.errText(e));
      return { ok: false, tier: 'free', message: IapService.friendlyError(e) };
    }
  }

  // ------------------------------------------------------------------ 内部

  private static productOf(productId: string): IapProductDisplay | null {
    for (let i = 0; i < IapService.defaultProducts.length; i++) {
      if (IapService.defaultProducts[i].productId === productId) return IapService.defaultProducts[i];
    }
    return null;
  }

  private static tierOf(productId: string): ProTier {
    if (productId === AppConstants.IAP_PRODUCT_YEARLY) return 'yearly';
    if (productId === AppConstants.IAP_PRODUCT_MONTHLY) return 'monthly';
    return 'free';
  }

  private static rank(tier: ProTier): number {
    if (tier === 'yearly') return 2;
    if (tier === 'monthly') return 1;
    return 0;
  }

  /** 从 purchaseData（JSON 信封）里解出 jwsPurchaseOrder 载荷。 */
  private static decodeOrder(raw: string): PurchaseOrderPayload | null {
    try {
      const envelope: RawOrderData = JSON.parse(raw) as RawOrderData;
      if (!envelope || !envelope.jwsPurchaseOrder) return null;
      return IapService.decodeJwsPayload(envelope.jwsPurchaseOrder);
    } catch (_e) {
      return null;
    }
  }

  /** 解 JWS 的 payload 段（base64url），不校验签名。 */
  private static decodeJwsPayload(jws: string): PurchaseOrderPayload | null {
    try {
      const parts: string[] = jws.split('.');
      if (parts.length < 2) return null;
      let b64: string = parts[1].replace(/-/g, '+').replace(/_/g, '/');
      const pad: number = b64.length % 4;
      if (pad === 2) b64 += '==';
      else if (pad === 3) b64 += '=';
      const bytes: Uint8Array = new util.Base64Helper().decodeSync(b64);
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      return JSON.parse(text) as PurchaseOrderPayload;
    } catch (_e) {
      return null;
    }
  }

  /** 确认订单（失败只记日志：订单仍是 UNFINISHED，下次「恢复购买」会重新确认）。 */
  private static async finishOrder(ctx: common.UIAbilityContext, payload: PurchaseOrderPayload): Promise<void> {
    if (!payload.purchaseToken || !payload.purchaseOrderId) return;
    try {
      const param: iap.FinishPurchaseParameter = {
        productType: iap.ProductType.AUTORENEWABLE,
        purchaseToken: payload.purchaseToken,
        purchaseOrderId: payload.purchaseOrderId
      };
      await iap.finishPurchase(ctx, param);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'finishPurchase failed: %{public}s', IapService.errText(e));
    }
  }

  private static friendlyError(e: Object): string {
    const code: number | undefined = (e as BusinessError)?.code;
    switch (code) {
      case 801: return UNSUPPORTED_MSG;
      case 1001860000: return '已取消支付';
      case 1001860002: return '应用未授权，请通过华为应用市场安装后重试';
      case 1001860003: return '商品信息无效，请稍后重试';
      case 1001860004: return '操作过于频繁，请稍后重试';
      case 1001860005: return '网络异常，请检查网络后重试';
      case 1001860007: return '当前地区暂未上架该商品';
      case 1001860050: return '请先登录华为账号';
      case 1001860054: return '当前账号所在国家或地区不支持应用内购买';
      default: break;
    }
    if (code !== undefined) return `内购服务暂不可用（${code}）`;
    return '内购服务不可用，请更新系统后重试';
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    const biz: BusinessError = e as BusinessError;
    if (biz && biz.code !== undefined) return `${biz.code}: ${biz.message ? biz.message : ''}`;
    return JSON.stringify(e);
  }
}
