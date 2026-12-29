import { UiFeedback } from '../data/UiFeedback';
import { display } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { InkTheme } from '../data/InkTheme';
import { InkIcon } from './InkIcon';
import { BookRecord } from '../model/Models';
import { OnlineDownloadManager } from '../data/OnlineDownloadManager';
import { LibraryStore } from '../data/LibraryStore';

export function discoverySheet(height: SheetSize | Length, closed: () => void = () => {}): SheetOptions {
  return {
    height: height, preferType: SheetType.BOTTOM, dragBar: false, showClose: false,
    width: '100%', backgroundColor: Color.Transparent, blurStyle: BlurStyle.NONE,
    maskColor: '#52000000', onDisappear: closed
  };
}

@Component
export struct NovelDownloads {
  onClose: () => void = () => {};
  @StorageLink('readerTint') private tint: number = 0;
  @StorageLink('onlineDownloadStatus') @Watch('refresh') private status: string = 'idle';
  @StorageLink('onlineDownloadMessage') private message: string = '';
  @StorageLink('onlineDownloadCompleted') private completed: number = 0;
  @StorageLink('onlineDownloadTotal') private total: number = 0;
  @StorageLink('onlineDownloadBookId') @Watch('refresh') private readable: string = '';
  @State private books: BookRecord[] = [];
  @State private error: string = '';

  @State private viewportHeight: number = 720;

  aboutToAppear(): void {
    // A percentage inside a FIT_CONTENT sheet resolves against the sheet itself.
    try {
      this.viewportHeight = this.getUIContext().px2vp(display.getDefaultDisplaySync().height);
    } catch (_) { this.viewportHeight = 720; }
    this.refresh();
  }

  private refresh(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.books = LibraryStore.load(context).books.filter((book: BookRecord): boolean =>
        !!book.origin || !!book.downloadKey).sort((a: BookRecord, b: BookRecord): number => b.updatedAt - a.updatedAt);
      this.error = '';
    } catch (_) { this.error = '暂时无法读取书架'; }
  }

  private open(id: string): void {
    if (!id) return;
    this.onClose();
    AppStorage.setOrCreate<string>('openLocalBookId', id);
  }

  private resume(book: BookRecord): void {
    if (!book.origin || book.downloadComplete || this.status === 'running') return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const format = book.fileType.toLowerCase().endsWith('epub') ? 'epub' : 'txt';
    if (!OnlineDownloadManager.shared().start(context, book.origin, format)) {
      UiFeedback.toast(this.getUIContext(), '已有一本书正在下载，请稍候');
    }
  }

  private count(book: BookRecord): number {
    if (book.id === this.readable && this.status === 'running') return this.completed;
    return book.downloadComplete ? book.totalChapters : book.availableChapters;
  }

  @Builder
  private entryRow(book: BookRecord) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(book.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Text((book.origin?.sourceId === 'fanqie' ? '番茄原生  ' : '') + this.count(book) + ' / ' +
          book.totalChapters + ' 章   ·   ' + (book.downloadComplete ? '已下载' : '未完成'))
          .fontSize(13).fontColor($r('app.color.ui_text_muted'))
        if (!book.downloadComplete && book.totalChapters > 0) {
          Progress({ value: this.count(book), total: book.totalChapters, type: ProgressType.Linear })
            .width('100%').color(InkTheme.accent(this.tint)).margin({ top: 2 })
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1).onClick(() => this.open(book.id))
      if (!book.downloadComplete && book.origin && this.status !== 'running') {
        Button('续传', { type: ButtonType.Normal }).height(48).fontSize(15).fontWeight(FontWeight.Bold)
          .backgroundColor(InkTheme.fill(this.tint)).fontColor(Color.White).borderRadius(14)
          .onClick(() => this.resume(book))
      } else {
        Button('阅读', { type: ButtonType.Normal }).height(48).fontSize(15).fontWeight(FontWeight.Bold)
          .backgroundColor(InkTheme.soft(this.tint)).fontColor(InkTheme.accent(this.tint)).borderRadius(14)
          .onClick(() => this.open(book.id))
      }
    }.width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(18)
      .padding({ left: 14, right: 12, top: 12, bottom: 12 }).margin({ bottom: 10 })
  }

  build() {
    Column() {
      Column() {
        Row().width(36).height(4).borderRadius(2).opacity(0.45)
          .backgroundColor($r('app.color.ui_text_muted')).margin({ top: 10, bottom: 4 })
        Scroll() {
          Column() {
            Text('下载管理').fontSize(24).fontFamily('serif').fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
            Row({ space: 8 }) {
              InkIcon({ symbol: 17, side: 18, tint: InkTheme.accent(this.tint) })
              Text(this.status === 'running' ? this.message : '书架中的在线下载').fontSize(15)
                .fontColor(InkTheme.accent(this.tint)).fontWeight(FontWeight.Bold).layoutWeight(1)
            }.padding({ top: 18, bottom: 14 }).width('100%')
            if (this.status === 'running') {
              if (this.total > 0) {
                Progress({ value: this.completed, total: this.total, type: ProgressType.Linear })
                  .width('100%').color(InkTheme.accent(this.tint)).margin({ bottom: 10 })
              }
              Row({ space: 8 }) {
                Button('暂停并保留进度', { type: ButtonType.Normal }).height(48).fontSize(15).fontWeight(FontWeight.Bold)
                  .layoutWeight(1).backgroundColor(InkTheme.soft(this.tint)).fontColor(InkTheme.accent(this.tint))
                  .borderRadius(14).onClick(() => OnlineDownloadManager.shared().cancel())
                if (this.readable) {
                  Button('立即阅读', { type: ButtonType.Normal }).height(48).fontWeight(FontWeight.Bold)
                    .backgroundColor(InkTheme.fill(this.tint)).fontColor(Color.White).fontSize(15)
                    .borderRadius(14).onClick(() => this.open(this.readable))
                }
              }.width('100%').margin({ bottom: 10 })
            } else if (this.status === 'failed' || this.status === 'cancelled') {
              Text(this.message).fontSize(13).fontColor($r('app.color.ui_text_secondary')).margin({ bottom: 10 })
            }
            if (!this.books.length || this.error) {
              Text(this.error || '尚无可阅读的下载').fontColor($r('app.color.ui_text_muted')).fontSize(15)
                .textAlign(TextAlign.Center).width('100%').padding({ top: 28, bottom: 28 })
                .backgroundColor($r('app.color.ui_surface')).borderRadius(18).margin({ bottom: 12 })
            } else {
              ForEach(this.books, (b: BookRecord) => { this.entryRow(b) },
                (b: BookRecord): string => b.id + '-' + b.downloadRevision + '-' + b.availableChapters + '-' + b.downloadComplete)
            }
            Button('完成', { type: ButtonType.Normal }).fontSize(15).height(48).fontWeight(FontWeight.Bold)
              .width('100%').borderRadius(14).backgroundColor(InkTheme.soft(this.tint)).fontColor(InkTheme.accent(this.tint))
              .onClick(() => this.onClose())
          }.width('100%').padding({ top: 20, left: 20, right: 20, bottom: 28 }).alignItems(HorizontalAlign.Start)
        }.width('100%').constraintSize({ maxHeight: this.viewportHeight * 0.8 })
      }.width('100%').constraintSize({ maxWidth: 560 }).borderRadius(26).clip(true)
        .backgroundColor($r('app.color.ui_background'))
    }.width('100%').padding({ left: 10, right: 10, bottom: 34 })
  }
}
