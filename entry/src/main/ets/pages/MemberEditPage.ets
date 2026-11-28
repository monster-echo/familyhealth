import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { FamilyMember, Gender, MemberEditParams, Relation } from '../common/Types';
import {
  AvatarBadge,
  FhToast,
  GroupCard,
  PillButton,
  RowDivider,
  SectionTitle,
  SubPageBar
} from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhMemberEditPage';

interface ChoiceItem {
  value: string;
  label: string;
}

/** 成员编辑 / 新建：姓名、关系、性别、生日、血型、标签、头像预设。 */
@Entry
@ComponentV2
struct MemberEditPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local memberId: string = '';
  @Local name: string = '';
  @Local relation: Relation = 'FATHER';
  @Local gender: Gender = 'UNKNOWN';
  @Local birthDate: string = '';
  @Local bloodType: string = '';
  @Local allergies: string[] = [];
  @Local chronicTags: string[] = [];
  @Local avatarPreset: number = 0;
  @Local customTag: string = '';
  @Local saving: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as MemberEditParams | undefined;
    const id: string = params !== undefined ? params.memberId : '';
    this.memberId = id;
    if (id.length > 0) {
      const member: FamilyMember | null = this.store.getMember(id);
      if (member !== null) {
        this.name = member.name;
        this.relation = member.relation;
        this.gender = member.gender;
        this.birthDate = member.birthDate;
        this.bloodType = member.bloodType;
        this.allergies = member.allergies.slice();
        this.chronicTags = member.chronicTags.slice();
        this.avatarPreset = member.avatarPreset;
      }
    } else {
      this.relation = 'FATHER';
      this.gender = 'UNKNOWN';
      this.birthDate = '';
      this.bloodType = '';
    }
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private isSelf(): boolean {
    return this.relation === 'SELF';
  }

  private isNew(): boolean {
    return this.memberId.length === 0;
  }

  private title(): string {
    if (this.isNew()) return '添加成员';
    return this.isSelf() ? '编辑本人' : '编辑成员';
  }

  private relationOptions(): ChoiceItem[] {
    const list: ChoiceItem[] = [];
    // 仅「本人」档案可保持 SELF，避免出现第二个本人档案
    if (this.isSelf()) {
      const selfOption: ChoiceItem = { value: 'SELF', label: '本人' };
      list.push(selfOption);
    }
    const father: ChoiceItem = { value: 'FATHER', label: '爸爸' };
    const mother: ChoiceItem = { value: 'MOTHER', label: '妈妈' };
    const spouse: ChoiceItem = { value: 'SPOUSE', label: '配偶' };
    const child: ChoiceItem = { value: 'CHILD', label: '孩子' };
    const other: ChoiceItem = { value: 'OTHER', label: '家人' };
    list.push(father);
    list.push(mother);
    list.push(spouse);
    list.push(child);
    list.push(other);
    return list;
  }

  private genderOptions(): ChoiceItem[] {
    const m: ChoiceItem = { value: 'M', label: '男' };
    const f: ChoiceItem = { value: 'F', label: '女' };
    const u: ChoiceItem = { value: 'UNKNOWN', label: '未填写' };
    return [m, f, u];
  }

  private bloodOptions(): ChoiceItem[] {
    const a: ChoiceItem = { value: 'A', label: 'A 型' };
    const b: ChoiceItem = { value: 'B', label: 'B 型' };
    const ab: ChoiceItem = { value: 'AB', label: 'AB 型' };
    const o: ChoiceItem = { value: 'O', label: 'O 型' };
    const un: ChoiceItem = { value: '', label: '未知' };
    return [a, b, ab, o, un];
  }

  private allergyOptions(): ChoiceItem[] {
    const arr: string[] = ['青霉素', '磺胺类', '海鲜', '花粉', '无'];
    const list: ChoiceItem[] = [];
    for (let i = 0; i < arr.length; i++) {
      const item: ChoiceItem = { value: arr[i], label: arr[i] };
      list.push(item);
    }
    return list;
  }

  private chronicOptions(): ChoiceItem[] {
    const arr: string[] = ['高血压', '糖尿病', '高血脂', '冠心病', '甲亢', '痛风'];
    const list: ChoiceItem[] = [];
    for (let i = 0; i < arr.length; i++) {
      const item: ChoiceItem = { value: arr[i], label: arr[i] };
      list.push(item);
    }
    return list;
  }

  private pickRelation(value: string): void {
    if (this.isSelf()) return;
    if (value === 'SELF') {
      this.relation = 'SELF';
    } else if (value === 'FATHER') {
      this.relation = 'FATHER';
    } else if (value === 'MOTHER') {
      this.relation = 'MOTHER';
    } else if (value === 'SPOUSE') {
      this.relation = 'SPOUSE';
    } else if (value === 'CHILD') {
      this.relation = 'CHILD';
    } else {
      this.relation = 'OTHER';
    }
  }

  private pickGender(value: string): void {
    if (value === 'M') {
      this.gender = 'M';
    } else if (value === 'F') {
      this.gender = 'F';
    } else {
      this.gender = 'UNKNOWN';
    }
  }

  private pickBlood(value: string): void {
    this.bloodType = value;
  }

  private hasTag(list: string[], tag: string): boolean {
    for (let i = 0; i < list.length; i++) {
      if (list[i] === tag) return true;
    }
    return false;
  }

  private toggleAllergy(tag: string): void {
    const next: string[] = [];
    let exists: boolean = false;
    for (let i = 0; i < this.allergies.length; i++) {
      if (this.allergies[i] === tag) {
        exists = true;
      } else {
        next.push(this.allergies[i]);
      }
    }
    if (!exists) {
      next.push(tag);
    }
    this.allergies = next;
  }

  private toggleChronic(tag: string): void {
    const next: string[] = [];
    let exists: boolean = false;
    for (let i = 0; i < this.chronicTags.length; i++) {
      if (this.chronicTags[i] === tag) {
        exists = true;
      } else {
        next.push(this.chronicTags[i]);
      }
    }
    if (!exists) {
      next.push(tag);
    }
    this.chronicTags = next;
  }

  private addCustomTag(): void {
    const tag: string = this.customTag.trim();
    if (tag.length === 0) {
      FhToast.show('请输入标签');
      return;
    }
    if (!this.hasTag(this.allergies, tag)) {
      const next: string[] = this.allergies.slice();
      next.push(tag);
      this.allergies = next;
    }
    this.customTag = '';
  }

  private dateValid(): boolean {
    if (this.birthDate.length === 0) return true;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.birthDate)) return false;
    return Formatters.parseDate(this.birthDate) > 0;
  }

  private async save(): Promise<void> {
    if (this.saving) return;
    if (this.name.trim().length === 0) {
      FhToast.show('请填写姓名');
      return;
    }
    if (!this.dateValid()) {
      FhToast.show('生日格式应为 2000-01-01');
      return;
    }
    this.saving = true;
    try {
      const member: FamilyMember = {
        id: this.isNew() ? `member_${Date.now()}` : this.memberId,
        name: this.name.trim(),
        relation: this.isSelf() ? 'SELF' : this.relation,
        gender: this.gender,
        birthDate: this.birthDate,
        bloodType: this.bloodType,
        allergies: this.allergies.slice(),
        chronicTags: this.chronicTags.slice(),
        avatarPreset: this.avatarPreset,
        isSharedRemote: false,
        updatedAt: Date.now()
      };
      const ok: boolean = await this.store.saveMember(member);
      if (ok) {
        FhToast.show(this.isNew() ? '已添加成员' : '已保存');
        this.getUIContext().getRouter().back();
        return;
      }
      // 超成员上限：引导开通 Pro（免费 2 位 / Pro 10 位）
      this.getUIContext().showAlertDialog({
        title: '成员已达上限',
        message: `免费版最多 ${AppConstants.FREE_MEMBER_LIMIT} 位成员，开通家康档 Pro 可添加至 ${AppConstants.PRO_MEMBER_LIMIT} 位。`,
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '去开通',
          fontColor: $r('app.color.brand_primary'),
          action: () => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/ProStorePage' });
          }
        }
      });
    } catch (e) {
      hilog.error(0x0001, TAG, 'saveMember failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('保存失败，请重试');
    } finally {
      this.saving = false;
    }
  }

  private confirmDelete(): void {
    if (this.isSelf() || this.isNew()) return;
    this.getUIContext().showAlertDialog({
      title: `删除「${this.name}」？`,
      message: '该成员的报告、指标、体征、用药计划与授权记录都会一并删除，且无法恢复。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除成员',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.deleteMember();
        }
      }
    });
  }

  private async deleteMember(): Promise<void> {
    try {
      const ok: boolean = await this.store.deleteMember(this.memberId);
      if (ok) {
        FhToast.show('已删除成员');
        this.getUIContext().getRouter().back();
      } else {
        FhToast.show('本人档案不可删除');
      }
    } catch (e) {
      hilog.error(0x0001, TAG, 'deleteMember failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('删除失败，请重试');
    }
  }

  @Builder
  fieldLabel(text: string) {
    Text(text)
      .fontSize(Ds.caption())
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .padding({ left: 4, top: 4, bottom: 6 })
  }

  @Builder
  choiceChips(kind: string, options: ChoiceItem[], selected: string) {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(options, (item: ChoiceItem) => {
        Text(item.label)
          .fontSize(Ds.control())
          .fontWeight(selected === item.value ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(selected === item.value ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          .height(32)
          .padding({ left: 14, right: 14 })
          .margin({ right: 8, bottom: 8 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor(selected === item.value ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
          .accessibilityText(item.label)
          .onClick(() => {
            if (kind === 'relation') {
              this.pickRelation(item.value);
            } else if (kind === 'gender') {
              this.pickGender(item.value);
            } else {
              this.pickBlood(item.value);
            }
          })
      }, (item: ChoiceItem) => item.value)
    }
    .width('100%')
  }

  @Builder
  tagChips(options: ChoiceItem[], selected: string[], kind: string) {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(options, (item: ChoiceItem) => {
        Text(this.hasTag(selected, item.value) ? `✓ ${item.label}` : item.label)
          .fontSize(Ds.control())
          .fontColor(this.hasTag(selected, item.value) ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          .height(32)
          .padding({ left: 12, right: 12 })
          .margin({ right: 8, bottom: 8 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor(this.hasTag(selected, item.value) ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
          .accessibilityText(item.label)
          .onClick(() => {
            if (kind === 'allergy') {
              this.toggleAllergy(item.value);
            } else {
              this.toggleChronic(item.value);
            }
          })
      }, (item: ChoiceItem) => item.value)
    }
    .width('100%')
  }

  @Builder
  avatarPicker() {
    Column({ space: 6 }) {
      Text('头像颜色')
        .fontSize(Ds.caption())
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row({ space: 10 }) {
        ForEach([0, 1, 2, 3, 4, 5], (preset: number) => {
          Column() {
            AvatarBadge({ name: this.name.length > 0 ? this.name : '?', preset: preset, avatarSize: 40 })
          }
          .padding(2)
          .borderRadius(24)
          .border({
            width: this.avatarPreset === preset ? 2 : 0,
            color: $r('app.color.brand_primary')
          })
          .accessibilityText(`头像配色 ${preset + 1}`)
          .onClick(() => {
            this.avatarPreset = preset;
          })
        }, (preset: number) => `${preset}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
  }

  build() {
    Column() {
      SubPageBar({
        title: this.title(),
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          // 基本资料
          GroupCard({ pad: 0 }) {
            Column({ space: 4 }) {
              this.fieldLabel('姓名')
              TextInput({ text: this.name, placeholder: '如：爸爸 / 妈妈' })
                .width('100%')
                .height(40)
                .fontSize(Ds.fs(14))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .placeholderFont({ size: Ds.fs(14) })
                .backgroundColor($r('app.color.input_bg'))
                .borderRadius(Ds.radiusInput)
                .padding({ left: 10, right: 10 })
                .onChange((text: string) => {
                  this.name = text;
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 6 })
            .alignItems(HorizontalAlign.Start)

            RowDivider({ indent: 14 })
            this.avatarPicker()
            RowDivider({ indent: 14 })

            Column({ space: 4 }) {
              this.fieldLabel('关系')
              this.choiceChips('relation', this.relationOptions(), this.relation)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 6, bottom: 4 })
            .alignItems(HorizontalAlign.Start)

            RowDivider({ indent: 14 })
            Column({ space: 4 }) {
              this.fieldLabel('性别')
              this.choiceChips('gender', this.genderOptions(), this.gender)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 6, bottom: 4 })
            .alignItems(HorizontalAlign.Start)

            RowDivider({ indent: 14 })
            Column({ space: 4 }) {
              this.fieldLabel('生日（YYYY-MM-DD）')
              TextInput({ text: this.birthDate, placeholder: '1958-06-01' })
                .width('100%')
                .height(40)
                .fontSize(Ds.fs(14))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .placeholderFont({ size: Ds.fs(14) })
                .backgroundColor($r('app.color.input_bg'))
                .borderRadius(Ds.radiusInput)
                .padding({ left: 10, right: 10 })
                .onChange((text: string) => {
                  this.birthDate = text;
                })
              Text(this.birthDate.length > 0 && this.dateValid() ? `年龄 ${Formatters.age(this.birthDate)}` : '生日用于计算年龄与参考区间说明，可留空')
                .fontSize(Ds.tiny())
                .fontColor(this.birthDate.length > 0 && !this.dateValid()
                  ? $r('app.color.warn') : $r('app.color.text_tertiary'))
                .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 6, bottom: 10 })
            .alignItems(HorizontalAlign.Start)

            RowDivider({ indent: 14 })
            Column({ space: 4 }) {
              this.fieldLabel('血型')
              this.choiceChips('blood', this.bloodOptions(), this.bloodType)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 6, bottom: 2 })
            .alignItems(HorizontalAlign.Start)
          }

          // 过敏史
          SectionTitle({ title: '过敏史' })
          GroupCard({ pad: 14 }) {
            this.tagChips(this.allergyOptions(), this.allergies, 'allergy')
            Row({ space: 8 }) {
              TextInput({ text: this.customTag, placeholder: '其他过敏原' })
                .layoutWeight(1)
                .height(36)
                .fontSize(Ds.fs(13))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .placeholderFont({ size: Ds.fs(13) })
                .backgroundColor($r('app.color.input_bg'))
                .borderRadius(Ds.radiusInput)
                .padding({ left: 10, right: 10 })
                .onChange((text: string) => {
                  this.customTag = text;
                })
              Text('添加')
                .fontSize(Ds.control())
                .fontColor($r('app.color.brand_primary'))
                .height(36)
                .padding({ left: 12, right: 12 })
                .borderRadius(Ds.radiusPill)
                .backgroundColor($r('app.color.brand_soft'))
                .accessibilityText('添加自定义过敏原')
                .onClick(() => {
                  this.addCustomTag();
                })
            }
            .width('100%')
          }

          // 慢病标签
          SectionTitle({ title: '慢病标签' })
          GroupCard({ pad: 14 }) {
            this.tagChips(this.chronicOptions(), this.chronicTags, 'chronic')
          }

          // 删除成员（SELF / 新建时不可删）
          if (!this.isNew() && !this.isSelf()) {
            GroupCard({ pad: 0 }) {
              Row() {
                Image($r('app.media.ic_trash'))
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.danger'))
                Text('删除成员')
                  .fontSize(Ds.listLabel())
                  .fontColor($r('app.color.danger'))
                  .margin({ left: 10 })
              }
              .width('100%')
              .height(Ds.rowHeightNow())
              .padding({ left: 14, right: 14 })
              .accessibilityText('删除成员')
              .onClick(() => {
                this.confirmDelete();
              })
            }
          }

          Text('成员档案与医疗数据仅保存在本机加密数据库，家人授权共享可随时撤销。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 24 })
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Row() {
        PillButton({
          label: this.saving ? '保存中…' : '保存',
          active: !this.saving,
          onTap: () => {
            this.save();
          }
        })
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, top: 8, bottom: 16 })
      .backgroundColor($r('app.color.bg_page'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
  }
}
