import { InkTheme } from '../data/InkTheme';
import { common } from '@kit.AbilityKit';
import { NovelReading, NovelPreferences } from '../data/NovelReading';

@Component
export struct NovelOptions {
  onClose: () => void = () => {};
  @StorageLink('readerTint') private tint: number = 0;
  @State private prefs: NovelPreferences = new NovelPreferences();
  @State private notice: string = '';
  private store?: NovelReading;

  aboutToAppear(): void {
    this.store = new NovelReading(this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.prefs = this.store.settings();
  }

  private save(): void {
    if (!this.store) return;
    try {
      this.store.save(this.prefs);
      this.getUIContext().getPromptAction().showToast({ message: '下载正文设置已保存' });
      this.onClose();
    } catch (e) { this.notice = String(e.message); }
  }

  @Builder
  private option(label: string, id: string) {
    Row({ space: 12 }) {
      Radio({ value: id || 'original', group: 'novelConversion' }).width(20).height(20).margin(0)
        .radioStyle({ checkedBackgroundColor: InkTheme.fill(this.tint) })
        .checked(this.prefs.conversion === id).onChange((checked: boolean) => {
          if (checked) this.prefs.conversion = id;
        })
      Text(label).fontSize(16).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
    }.width('100%').constraintSize({ minHeight: 46 })
      .accessibilityGroup(true).accessibilitySelected(this.prefs.conversion === id)
      .onClick(() => { this.prefs.conversion = id; })
  }

  @Builder
  private check(label: string, ads: boolean) {
    Row({ space: 12 }) {
      Checkbox().width(20).height(20).margin(0).shape(CheckBoxShape.ROUNDED_SQUARE)
        .selectedColor(InkTheme.fill(this.tint)).select(ads ? this.prefs.removeAds : this.prefs.pictures)
        .onChange((v: boolean) => {
          if (ads) this.prefs.removeAds = v;
          else this.prefs.pictures = v;
        })
      Text(label).fontSize(16).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        .onClick(() => {
          if (ads) this.prefs.removeAds = !this.prefs.removeAds;
          else this.prefs.pictures = !this.prefs.pictures;
        })
    }.width('100%').constraintSize({ minHeight: 48 })
  }

  build() {
    Column() {
      Text('设置用于新下载和追加的章节。已有正文保持不变，续传沿用开始下载时的设置。')
        .fontSize(15).lineHeight(23).fontColor($r('app.color.ui_text_muted')).margin({ bottom: 8 })
      this.check('过滤第三方书源的广告', true)
      Text('此选项不影响番茄原生下载。').fontSize(15).fontColor($r('app.color.ui_text_muted'))
      this.check('EPUB 保存可用的站内插图', false)
      Divider().strokeWidth(0.65).color($r('app.color.ui_border')).margin({ top: 8, bottom: 12 })
      Text('简繁转换仅处理正文，目录标题保持原样。').fontSize(15).lineHeight(23)
        .fontColor($r('app.color.ui_text_muted')).margin({ bottom: 8 })
      this.option('保持原文', '')
      this.option('转为简体', 'simplified')
      this.option('转为繁体', 'traditional')
      if (this.notice) { Text(this.notice).fontSize(14).fontColor($r('app.color.ui_text_error')) }
      Row({ space: 8 }) {
        Button('取消', { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1)
          .height(48).borderRadius(14).backgroundColor(InkTheme.soft(this.tint)).fontColor(InkTheme.accent(this.tint))
          .onClick(() => this.onClose())
        Button('保存', { type: ButtonType.Normal }).fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1)
          .height(48).borderRadius(14).backgroundColor(InkTheme.fill(this.tint)).fontColor(Color.White)
          .onClick(() => this.save())
      }.width('100%').margin({ top: 16 })
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 18 })
  }
}
