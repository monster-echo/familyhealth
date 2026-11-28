import { hilog } from '@kit.PerformanceAnalysisKit';
import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhBackup';

/**
 * 备份/恢复扩展（空壳）。
 *
 * 家康档的健康数据属敏感个人信息，V1.0 **不参与系统云备份**（backup_config 里只声明能力，
 * 不复制数据库与报告原图）；这里保留空实现，保证 extension 配置可被系统正常拉起。
 * 用户手动导出的 .fhb 见 AppStore.exportBackup()。
 */
export default class EntryBackupAbility extends BackupExtensionAbility {
  async onBackup(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'onBackup: sensitive health data is not uploaded to cloud backup');
    await Promise.resolve();
  }

  async onRestore(bundleVersion: BundleVersion): Promise<void> {
    hilog.info(DOMAIN, TAG, 'onRestore from %{public}s', JSON.stringify(bundleVersion));
    await Promise.resolve();
  }
}
