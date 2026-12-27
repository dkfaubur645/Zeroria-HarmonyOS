import { common } from '@kit.AbilityKit';
import { ComicProfile, ComicSource, comicError } from '../comic/Comics';
import { ComicService } from '../comic/ComicService';
import { PersonalLibrary } from '../comic/PersonalLibrary';
import { ComicMetadata } from '../comic/ComicMetadata';
import { ComicUpdates } from '../comic/ComicUpdates';
import { PrivateStore } from '../data/PrivateStore';

@Component
export struct ComicSites {
  service: ComicService = new ComicService(this.getUIContext().getHostContext() as common.UIAbilityContext);
  @Link profile: ComicProfile;
  @Link selection: string;
  @Prop accent: ResourceColor = Color.Blue;
  @State private message: string = '';
  @State private probing: boolean = false;
  @State private cacheSize: string = '';
  @State private address: string = '';
  @State private account: string = '';
  @State private secret: string = '';
  @State private connected: boolean = false;

  private refresh(): void { this.profile = this.service.library.profile(); }
  private row(): ComicSource {
    return this.profile.sources.find((s: ComicSource): boolean => s.key === this.selection) ?? ComicSource.defaults()[0];
  }

  private enter(site: string): void {
    if (this.probing) return;
    this.selection = site;
    this.message = '';
    this.address = '';
    this.account = '';
    this.secret = '';
    this.cacheSize = '';
    try {
      this.connected = !!PrivateStore.get('comic.' + site);
      const row = this.service.cache.space().find((r): boolean => r.source === site);
      this.cacheSize = row ? (row.bytes / 1048576).toFixed(2) + ' MB' : '0 MB';
    } catch (e) { this.message = comicError(e); }
  }

  private patch(fn: (p: ComicProfile) => void): void {
    try { this.profile = this.service.library.update(fn); }
    catch(e) { this.message = comicError(e); }
  }

  private change(key: string,flag: boolean): void {
    const site = this.selection;
    this.patch((p: ComicProfile): void => {
      const row = p.sources.find((v: ComicSource): boolean => v.key === site);
      if (key === 'enabled' && row) row.enabled = flag;
      if (key === 'all' && row) row.aggregate = flag;
      if (key === 'timer') p.timed = flag;
      if (key === 'wifi') p.wifi = flag;
      if (key === 'notify') p.notify = flag;
    });
  }

  private async notify(checked: boolean): Promise<void> {
    const allowed = !checked || await ComicUpdates.permission(this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.change('notify',allowed && checked);
    if (!allowed) this.message = '未开启系统通知，更新仍在追更中心显示';
  }

  private async test(): Promise<void> {
    if (this.probing || !this.selection) return;
    this.probing = true;
    const key = this.selection;
    try {
      const msg = await this.service.test(key);
      if (this.selection === key) this.message = msg;
      this.refresh();
    } catch(e) { this.message = comicError(e); }
    finally { this.probing = false; }
  }

  private async connect(): Promise<void> {
    if (this.probing) return;
    const site = this.selection;
    this.probing = true;
    try {
      if (site === 'translate') {
        ComicMetadata.setService(this.address);
        this.message = this.address ? '已保存。翻译时会另行确认发送的内容。' : '已关闭翻译';
        this.connected = !!this.address;
      } else {
        const lib = PersonalLibrary.create(this.service.api,site,this.address,this.account,this.secret);
        if (site === 'komga') await lib.search('',0);
        else await lib.browse();
        if (this.selection !== site) return;
        lib.save();
        this.change('enabled',true);
        this.connected = true;
        this.message = '已通过连接验证，凭据仅保存在这台设备';
      }
      this.address = '';
      this.account = '';
      this.secret = '';
    } catch(e) { this.message = comicError(e); }
    finally { this.probing = false; }
  }

  private disconnect(): void {
    const site = this.selection;
    this.getUIContext().showAlertDialog({ title:'断开本机连接', message:'保留收藏和离线文件。重新连接原书库后可继续使用，服务器内容不受影响。',
      primaryButton:{ value:'取消',action:(): void => {} },
      secondaryButton:{ value:'断开',action:(): void => {
        try {
          for (const b of this.service.library.all()) {
            if (b.subscription?.work.source === site && site === 'kavita') PersonalLibrary.forgetItem(b.subscription.work.id);
          }
          PersonalLibrary.forget(site);
          this.change('enabled',false);
          this.connected = false;
          this.message = '已断开。OPDS 条目需要在原目录中重新选择。';
          this.secret = '';
        } catch(e) { this.message = comicError(e); }
      } }
    });
  }

  @Builder
  private line(label: string,checked: boolean,key: string) {
    Row({space:14}) {
      Text(label).layoutWeight(1).fontSize(15).fontColor($r('app.color.ui_text_primary'))
      Toggle({type:ToggleType.Switch,isOn:checked}).selectedColor(this.accent)
        .onChange((v: boolean): void => {
          if (key === 'notify') this.notify(v);
          else this.change(key,v);
        })
    }.width('100%').constraintSize({minHeight:44})
  }

  @Builder
  private caption(value: string) {
    Text(value).fontSize(13).lineHeight(20).width('100%').fontColor($r('app.color.ui_text_secondary'))
  }

  @Builder
  private loginForm() {
    Column({space:12}) {
      Text(this.selection === 'translate' ? 'LibreTranslate' : this.connected ? '更换连接' : '连接书库')
        .fontSize(18).fontWeight(FontWeight.Bold).width('100%').fontColor($r('app.color.ui_text_primary'))
      this.caption(this.selection === 'komga' ? '使用服务器 HTTPS 地址，可含子路径。邮箱留空时使用 API Key。' :
        this.selection === 'kavita' ? '从个人设置复制 HTTPS OPDS 地址，地址通常包含密钥，请勿分享。' :
        '填写无需密钥的 HTTPS 服务根地址。仅手动发送公开作品文字，不会上传图片和私人书库内容。')
      TextInput({text:this.address,placeholder:this.selection === 'kavita' ? '个人 OPDS 地址' : 'https://…'})
        .type(this.selection === 'kavita' ? InputType.Password : InputType.Normal)
        .onChange((v: string): void => { this.address = v; })
      if (this.selection === 'komga') {
        TextInput({text:this.account,placeholder:'邮箱（可选）'}).onChange((v: string): void => { this.account = v; })
        TextInput({text:this.secret,placeholder:this.account ? '密码' : 'API Key'}).type(InputType.Password)
          .onChange((v: string): void => { this.secret = v; })
      }
      Button(this.probing ? '正在检查…' : this.selection === 'translate' ? '保存地址' : '验证并连接')
        .enabled(!this.probing && this.address.trim().length > 0).width('100%')
        .backgroundColor(this.accent).onClick(() => this.connect())
      if (this.connected) {
        Text(this.selection === 'translate' ? '关闭翻译服务' : '断开连接').fontColor($r('app.color.ui_text_error'))
          .height(42).fontSize(15).onClick(() => {
            if (this.selection === 'translate') { this.address = ''; this.connect(); }
            else this.disconnect();
          })
      }
    }.width('100%').padding(18).borderRadius(20).backgroundColor($r('app.color.ui_surface'))
  }

  @Builder
  private siteDetail() {
    Scroll() {
      Column({space:14}) {
        if (this.selection !== 'translate') {
          Column({space:12}) {
            this.caption(this.row().help)
            this.line('启用来源',this.row().enabled,'enabled')
            if (['mangadex','xkcd','komga'].includes(this.selection)) {
              this.line('参与全部来源搜索',this.row().aggregate,'all')
              if (this.selection === 'komga') { this.caption('开启后，聚合搜索的关键词也会发往个人书库。') }
            }
            Row({space:10}) {
              Button(this.probing ? '测试中…' : '测试连接').fontSize(14).backgroundColor(this.accent)
                .layoutWeight(1).enabled(!this.probing).onClick(() => this.test())
              if (this.selection !== 'bangumi') {
                Button('清缓存 ' + this.cacheSize).layoutWeight(1).fontSize(13).backgroundColor($r('app.color.ui_surface_button'))
                  .fontColor($r('app.color.ui_text_primary')).onClick(() => {
                    try {
                      this.service.clear(this.selection);
                      this.cacheSize = '0 MB';
                      this.message = '仅清除临时页，收藏和离线文件已保留';
                    } catch (e) { this.message = comicError(e); }
                  })
              }
            }.width('100%')
          }.padding(18).width('100%').borderRadius(20).backgroundColor($r('app.color.ui_surface'))
        }
        if (ComicSource.personal(this.selection) || this.selection === 'translate') { this.loginForm() }
        if (this.message) { this.caption(this.message) }
      }.width('100%').padding({left:20,right:20,top:12,bottom:78})
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  @Builder
  private list() {
    List({space:10}) {
      ListItem() { this.caption('长按拖动调整顺序，轻点来源可测速、管理连接和清理缓存。关闭来源会保留已有收藏。') }
      ForEach(this.profile.sources,(item: ComicSource,i: number) => {
        ListItem() {
          Row({space:12}) {
            Text('≡').fontSize(20).fontColor($r('app.color.ui_text_muted'))
            Column({space:4}) {
              Text(item.name).width('100%').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary'))
              Text(item.message || (item.aggregate ? '参与聚合搜索' : item.key === 'bangumi' ? '资料补充' : '独立入口'))
                .fontSize(12).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%').fontColor($r('app.color.ui_text_secondary'))
            }.layoutWeight(1)
            Text(item.enabled ? '已开启' : '已关闭').fontSize(13).fontColor(item.enabled ? this.accent : $r('app.color.ui_text_muted'))
            Text('›').fontSize(19).fontColor($r('app.color.ui_text_muted'))
          }.padding(15).width('100%').borderRadius(19).backgroundColor($r('app.color.ui_surface')).onClick(() => this.enter(item.key))
        }
      },(row: ComicSource): string => row.key + row.enabled + row.message + row.aggregate)
        .onMove((from: number,to: number) => {
          try { this.service.library.move(from,to); this.refresh(); }
          catch(e) { this.message = comicError(e); }
        })
      ListItem() {
        Column({space:8}) {
          this.line('返回前台时检查追更',this.profile.timed,'timer')
          this.caption('最多每 6 小时检查一次。手机在后台时不会发起新检查。')
          this.line('有更新时通知我',this.profile.notify,'notify')
          this.line('仅用 Wi-Fi 保存离线页',this.profile.wifi,'wifi')
          Row({space:8}) {
            Text('文字').layoutWeight(1).fontSize(15).fontColor($r('app.color.ui_text_primary'))
            ForEach(['原文','简体','繁体'],(name: string,i: number) => {
              Button(name).fontSize(14).height(34).backgroundColor(['','simplified','traditional'][i] === this.profile.script ?
                this.accent : $r('app.color.ui_surface_button')).fontColor(['','simplified','traditional'][i] === this.profile.script ?
                $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_body'))
                .onClick(() => this.patch((p: ComicProfile): void => { p.script = ['','simplified','traditional'][i]; }))
            },(title: string): string => title + this.profile.script)
          }.width('100%')
          Text('配置翻译服务  ›').width('100%').fontSize(15).height(46).fontColor(this.accent).onClick(() => this.enter('translate'))
          if (this.message) { this.caption(this.message) }
        }.padding(18).width('100%').borderRadius(20).backgroundColor($r('app.color.ui_surface')).margin({bottom:68})
      }
    }.padding({left:20,right:20,top:12}).width('100%').height('100%').scrollBar(BarState.Off)
  }

  build() {
    if (this.selection) { this.siteDetail() }
    else { this.list() }
  }
}
