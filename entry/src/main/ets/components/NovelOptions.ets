import { common } from '@kit.AbilityKit';
import { NovelReading, NovelPreferences } from '../data/NovelReading';

@Component
export struct NovelOptions {
  @State private prefs: NovelPreferences = new NovelPreferences();
  @State private notice: string = '';
  private store?: NovelReading;

  aboutToAppear(): void {
    this.store = new NovelReading(this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.prefs = this.store.settings();
  }

  private change(field: string, on: boolean = false): void {
    if (!this.store) return;
    const next = this.store.settings();
    if (field === 'ads') next.removeAds = on;
    else if (field === 'pictures') next.pictures = on;
    else next.conversion = field;
    try {
      this.store.save(next);
      this.prefs = next;
      this.notice = '';
    } catch (e) { this.notice = String(e.message); }
  }

  @Builder
  private option(label: string, id: string) {
    Button(label).fontSize(14).height(36).layoutWeight(1)
      .backgroundColor(this.prefs.conversion === id ? $r('sys.color.brand') : $r('app.color.ui_surface_button'))
      .fontColor(this.prefs.conversion === id ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
      .onClick((): void => this.change(id))
  }

  build() {
    Column({ space: 12 }) {
      Text('下载正文').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      Row() {
        Text('过滤第三方书源推广文案').fontSize(14).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        Toggle({type: ToggleType.Switch, isOn: this.prefs.removeAds}).onChange((v: boolean): void => this.change('ads',v))
      }.width('100%')
      Row() {
        Text('EPUB 保存可用的站内插图').fontSize(14).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        Toggle({type: ToggleType.Switch, isOn: this.prefs.pictures}).onChange((v: boolean): void => this.change('pictures',v))
      }.width('100%')
      Row({ space: 6 }) {
        this.option('保持原文','')
        this.option('转简体','simplified')
        this.option('转繁体','traditional')
      }.width('100%')
      Text(this.notice || '仅处理新下载或追加的正文。旧章节、标题和试读保持原文，断点续传沿用起始设置。')
        .fontSize(12).lineHeight(19).fontColor(this.notice ? $r('app.color.ui_text_error') : $r('app.color.ui_text_muted'))
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(18)
      .backgroundColor($r('app.color.ui_surface'))
  }
}
