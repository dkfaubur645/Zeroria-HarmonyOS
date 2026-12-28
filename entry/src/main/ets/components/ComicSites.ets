import { InkDialog } from './InkDialog';
import { ComicSchedule } from '../comic/ComicSchedule';
import { InkIcon } from './InkIcon';
import { InkTheme } from '../data/InkTheme';
import { ComicStorage } from '../data/ComicStorage';
import { common } from '@kit.AbilityKit';
import { ComicProfile, ComicSource, comicError } from '../comic/Comics';
import { ComicService } from '../comic/ComicService';
import { PersonalLibrary } from '../comic/PersonalLibrary';
import { ComicMetadata } from '../comic/ComicMetadata';
import { ComicUpdates } from '../comic/ComicUpdates';
import { PrivateStore } from '../data/PrivateStore';

/** Android ComicUi.option uses a 34 vp tile, a wrapping subtitle and trailing chevron. */
@Component
export struct ComicOption {
  @StorageLink('readerTint') private tint: number = 0;
  @Prop title: string = '';
  @Prop note: string = '';
  @Prop symbol: number = -1;
  @Prop checked: boolean = false;
  @Prop value: string = '';
  @Prop separator: boolean = true;
  @Prop next: boolean = true;
  open: () => void = () => {};

  build() {
    Column() {
      Row({space:12}) {
        if (this.symbol >= 0) {
          Stack() {
            InkIcon({symbol:this.checked ? 23 : this.symbol,side:20,tint:this.checked ? Color.White : InkTheme.accent(this.tint)})
          }.width(34).height(34).backgroundColor(this.checked ? InkTheme.fill(this.tint) : InkTheme.soft(this.tint)).borderRadius(11)
        }
        Column({space:3}) {
          Text(this.title).width('100%').fontSize(16).fontWeight(this.checked ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.checked ? InkTheme.accent(this.tint) : $r('app.color.ui_text_primary'))
          if (this.note) {
            Text(this.note).width('100%').fontSize(13).lineHeight(18).fontColor($r('app.color.ui_text_muted'))
          }
        }.layoutWeight(1)
        if (this.value) {
          Row({space:6}) {
            Text(this.value).fontSize(15).fontWeight(FontWeight.Bold).fontColor(InkTheme.accent(this.tint))
              .constraintSize({maxWidth:155}).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
            InkIcon({symbol:14,side:16,tint:InkTheme.accent(this.tint)})
          }
        } else if (this.next) { InkIcon({symbol:20,side:16,tint:$r('app.color.ui_text_muted')}) }
      }.width('100%').padding({left:13,right:14,top:10,bottom:10}).constraintSize({minHeight:this.note ? 70 : 56})
        .accessibilityGroup(true).accessibilitySelected(this.checked).onClick(() => this.open())
      if (this.separator) {
        Divider().strokeWidth(0.5).color($r('app.color.ui_border')).margin({left:16,right:16})
      }
    }.width('100%')
  }
}

@Component
export struct ComicSites {
  service: ComicService = new ComicService(this.getUIContext().getHostContext() as common.UIAbilityContext);
  @Link profile: ComicProfile;
  @Link @Watch('preparePage') selection: string;
  @StorageLink('readerTint') private tint: number = 0;
  @Prop accent: ResourceColor = Color.Blue;
  @Prop hiddenScripts: boolean = false;
  restoreItems: () => void = () => {};
  @State private links: string[] = [];
  @State private totalCache: string = '';
  private orderList: Scroller = new Scroller();

  aboutToAppear(): void { this.accountState(); }

  private accountState(): void {
    try {
      this.links = ['komga','kavita','translate'].filter((site: string): boolean => !!PrivateStore.get('comic.' + site));
      const total = this.service.cache.space().reduce((sum: number,item) => sum + (item.source === 'local' ? 0 : item.bytes),0);
      this.totalCache = total ? (total/1048576).toFixed(2) + ' MB' : '0 B';
    } catch(e) { this.message = comicError(e); }
  }
  @State private message: string = '';
  @State private probing: boolean = false;
  @State private cacheSize: string = '';
  @State private address: string = '';
  @State private account: string = '';
  @State private secret: string = '';
  @State private connected: boolean = false;

  private refresh(): void {
    try { this.profile = this.service.library.profile(); }
    catch(e) { this.message = comicError(e); }
  }
  static label(site: string): string {
    const labels: Record<string,string> = {'order':'编辑漫画源','language':'语言与翻译','translate':'简介翻译',
      'updates':'追更与通知','accounts':'网页账号管理','library':'个人书库'};
    return site ? labels[site] || ComicSource.nameOf(site) : '漫画源管理';
  }

  private subtitle(item: ComicSource): string {
    const hint: Record<string,string> = {'mangadex':'在线阅读','xkcd':'英文短漫 · 最新与期号','bangumi':'中文资料与评分',
      'pixiv':'漫画、插画与画师','komga':this.links.includes('komga') ? '个人书库已连接' : '未连接',
      'kavita':this.links.includes('kavita') ? '已连接 · 浏览 OPDS 书库' : '未连接 · OPDS 书库'};
    const latency = item.latency > 0 ? item.latency + ' ms' : item.message ? '上次连接失败' : '';
    return (hint[item.key] || '') + (latency ? ' · ' + latency : '');
  }

  private row(): ComicSource {
    return this.profile.sources.find((s: ComicSource): boolean => s.key === this.selection) ?? ComicSource.defaults()[0];
  }

  private enter(site: string): void {
    if (this.probing) return;
    this.selection = site;
  }

  private preparePage(): void {
    const site = this.selection;
    this.connected = false;
    this.message = '';
    this.address = '';
    this.account = '';
    this.secret = '';
    this.cacheSize = '';
    if (!site || ['accounts','language','order','updates','library'].includes(site)) return;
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
      if (key === 'trackWifi') p.trackWifi = flag;
      if (key === 'wifi') p.wifi = flag;
      if (key === 'notify') p.notify = flag;
    });
    if (key === 'timer' || key === 'trackWifi') {
      ComicSchedule.configure(this.service.host.abilityInfo.bundleName,this.profile.timed,!!this.profile.trackWifi)
        .then((ok:boolean) => { if (!ok && this.profile.timed) this.message = '系统暂未安排后台检查，将在返回前台时检查'; });
    }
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
    } catch(e) { if (this.selection === key) this.message = comicError(e); }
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
      this.accountState();
      this.address = '';
      this.account = '';
      this.secret = '';
    } catch(e) { if (this.selection === site) this.message = comicError(e); }
    finally { this.probing = false; }
  }

  private disconnect(): void {
    const site = this.selection;
    InkDialog.show(this.getUIContext(),{ title:'断开本机连接', message:'保留收藏和离线文件。重新连接原书库后可继续使用，服务器内容不受影响。',
      primaryButton:{ value:'取消',action:(): void => {} },
      secondaryButton:{ value:'断开',action:(): void => {
        try {
          for (const b of this.service.library.all()) {
            if (b.subscription?.work.source === site && site === 'kavita') PersonalLibrary.forgetItem(b.subscription.work.id);
          }
          PersonalLibrary.forget(site);
          this.change('enabled',false);
          this.connected = false;
          this.accountState();
          this.message = '已断开。OPDS 条目需要在原目录中重新选择。';
          this.secret = '';
        } catch(e) { this.message = comicError(e); }
      } }
    });
  }

  private setEnabled(item: ComicSource,flag: boolean): void {
    if (item.enabled === flag) return;
    if (flag && ComicSource.personal(item.key) && !this.links.includes(item.key)) {
      this.enter(item.key);
      this.refresh();
      return;
    }
    this.patch((p: ComicProfile): void => {
      const source = p.sources.find((s: ComicSource): boolean => s.key === item.key);
      if (source) source.enabled = flag;
    });
  }

  private clearCache(key: string): void {
    const name = key ? ComicSource.nameOf(key) + ' 的临时图片' : '漫画图片缓存';
    InkDialog.show(this.getUIContext(),{title:'清除' + name + '？',message:'保留书架、离线文件和进度。',
      primaryButton:{value:'取消',action:(): void => {}},secondaryButton:{value:'清除', action:(): void => {
        try {
          for (const site of key ? [key] : ComicStorage.SOURCES) this.service.clear(site);
          this.cacheSize = '0 B';
          this.accountState();
          this.getUIContext().getPromptAction().showToast({message:'已清除临时图片'});
        } catch(e) { this.message = comicError(e); }
      }}});
  }

  private async website(key: string): Promise<void> {
    const sites: Record<string,string> = {'pixiv':'https://www.pixiv.net/','mangadex':'https://mangadex.org/',
      'bangumi':'https://bgm.tv/','xkcd':'https://xkcd.com/'};
    if (!sites[key]) return;
    try { await this.getUIContext().getRouter().pushUrl({url:'pages/Browser',params:{initialUrl:sites[key],comicWeb:true}}); }
    catch (_) { this.message = '暂时无法打开网站，请稍后重试'; }
  }

  private networkHelp(): void {
    InkDialog.show(this.getUIContext(),{
      title:'使用局域网服务器',
      message:'请让手机和书库服务器连接同一个局域网，使用证书受信任的 HTTPS 地址。Komga 需要服务器地址，Kavita 需要个人 OPDS 地址。请勿分享含密钥的地址。',
      confirm:{value:'知道了',action:(): void => {}}
    });
  }

  private scriptName(): string {
    return this.profile.script === 'simplified' ? '转为简体' : this.profile.script === 'traditional' ? '转为繁体' : '保持原文';
  }

  private selectScript(): void {
    const options = ['','simplified','traditional'];
    this.getUIContext().showTextPickerDialog({range:['保持原文','转为简体','转为繁体'],
      selected:Math.max(0,options.indexOf(this.profile.script)),onAccept:(r: TextPickerResult): void => {
        this.patch((p: ComicProfile): void => { p.script = options[Number(r.index)] || ''; });
      }});
  }

  private checked(key: string): boolean {
    if (key === 'timer') return this.profile.timed;
    if (key === 'trackWifi') return !!this.profile.trackWifi;
    if (key === 'notify') return this.profile.notify;
    if (key === 'wifi') return this.profile.wifi;
    return this.row().aggregate;
  }

  @Builder
  private line(label: string,key: string,note: string = '') {
    Row({space:12}) {
      Column({space:3}) {
        Text(label).width('100%').fontSize(16).fontColor($r('app.color.ui_text_primary'))
        if (note) { Text(note).width('100%').fontSize(13).fontColor($r('app.color.ui_text_muted')) }
      }.layoutWeight(1)
      Toggle({type:ToggleType.Switch,isOn:this.checked(key)}).selectedColor(InkTheme.fill(this.tint))
        .accessibilityText(label).onChange((v: boolean): void => {
          if (v === this.checked(key)) return;
          if (key === 'notify') this.notify(v);
          else this.change(key,v);
        })
    }.width('100%').padding({left:13,right:14,top:10,bottom:10}).constraintSize({minHeight:note ? 70 : 56})
  }

  @Builder
  private section(title: string) {
    Text(title).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.accent).width('100%')
      .padding({left:4,right:4,top:19,bottom:9})
  }

  @Builder
  private caption(value: string) {
    Text(value).fontSize(14).lineHeight(21).width('100%').fontColor($r('app.color.ui_text_muted'))
      .padding({left:4,right:4,top:12,bottom:4})
  }

  @Builder
  private sourceRow(item: ComicSource,detail: boolean = false) {
    Row({space:12}) {
      Text(item.name.substring(0,1)).fontSize(17).fontWeight(FontWeight.Bold).fontColor(Color.White)
        .width(38).height(38).textAlign(TextAlign.Center).borderRadius(12).backgroundColor(InkTheme.fill(this.tint))
      Column({space:3}) {
        Row({space:4}) {
          Text(detail ? '启用来源' : item.name).fontSize(16).fontWeight(detail ? FontWeight.Regular : FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary'))
          if (!detail) { InkIcon({symbol:20,side:14,tint:$r('app.color.ui_text_muted')}) }
        }
        Text(this.subtitle(item)).fontSize(13).width('100%').fontColor($r('app.color.ui_text_muted'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({type:ToggleType.Switch,isOn:item.enabled}).accessibilityText('启用 ' + item.name)
        .width(52).height(32).borderRadius(16)
        .switchStyle({pointRadius:item.enabled ? 12 : 8,pointColor:item.enabled ? Color.White : $r('app.color.ui_text_muted'),
          unselectedColor:$r('app.color.ui_surface_subtle'),trackBorderRadius:16})
        .border({width:item.enabled ? 0 : 1.8,color:$r('app.color.ui_text_muted')})
        .enabled(!detail || item.enabled || !ComicSource.personal(item.key) || this.links.includes(item.key))
        .selectedColor(InkTheme.fill(this.tint)).onChange((flag: boolean): void => this.setEnabled(item,flag))
    }.width('100%').constraintSize({minHeight:76}).padding({left:14,right:12,top:9,bottom:9})
      .onClick(() => { if (!detail) this.enter(item.key); })
  }

  private sourceKey(item: ComicSource): string {
    return item.key + item.enabled + item.message + item.latency + this.links.includes(item.key);
  }

  @Builder
  private sources(privateOnly: boolean) {
    this.section(privateOnly ? '个人书库' : '漫画来源')
    Column() {
      ForEach(this.profile.sources.filter((v: ComicSource): boolean => ComicSource.personal(v.key) === privateOnly),
        (item: ComicSource,i: number) => {
          if (i > 0) { Divider().strokeWidth(0.5).color($r('app.color.ui_border')).margin({left:16,right:16}) }
          if (item.key === 'kavita') {
            ComicOption({symbol:19,title:'使用局域网服务器',note:'仅自建书库需要',open:(): void => this.networkHelp()})
            ComicOption({symbol:19,title:'Kavita',note:this.subtitle(item),separator:false,open:(): void => this.enter('kavita')})
          } else {
            this.sourceRow(item)
          }
        },(s: ComicSource,i: number): string => this.sourceKey(s) + i)
    }.width('100%').borderRadius(19).backgroundColor($r('app.color.ui_surface'))
      .border({width:0.65,color:$r('app.color.ui_border')}).clip(true)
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
        .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(InkTheme.accent(this.tint)).backgroundColor($r('app.color.ui_surface_subtle'))
        .height(48).borderRadius(14).fontSize(15)
        .onChange((v: string): void => { this.address = v; })
      if (this.selection === 'komga') {
        TextInput({text:this.account,placeholder:'邮箱（可选）'})
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
          .caretColor(InkTheme.accent(this.tint)).backgroundColor($r('app.color.ui_surface_subtle'))
          .height(48).borderRadius(14).fontSize(15).onChange((v: string): void => { this.account = v; })
        TextInput({text:this.secret,placeholder:this.account ? '密码' : 'API Key'}).type(InputType.Password)
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
          .caretColor(InkTheme.accent(this.tint)).backgroundColor($r('app.color.ui_surface_subtle'))
          .height(48).borderRadius(14).fontSize(15).onChange((v: string): void => { this.secret = v; })
      }
      Button(this.probing ? '正在检查…' : this.selection === 'translate' ? '保存地址' : '验证并连接')
        .enabled(!this.probing && this.address.trim().length > 0).width('100%')
        .height(48).borderRadius(14).fontWeight(FontWeight.Bold).fontSize(15)
        .backgroundColor(InkTheme.fill(this.tint)).onClick(() => this.connect())
      if (this.connected) {
        Text(this.selection === 'translate' ? '关闭翻译服务' : '断开连接').fontColor($r('app.color.ui_text_error'))
          .height(42).fontSize(15).onClick(() => {
            if (this.selection === 'translate') { this.address = ''; this.connect(); }
            else this.disconnect();
          })
      }
    }.width('100%').padding(18).borderRadius(20).backgroundColor($r('app.color.ui_surface'))
  }

  @Styles
  private box() {
    .width('100%').borderRadius(19).backgroundColor($r('app.color.ui_surface'))
      .border({width:0.65,color:$r('app.color.ui_border')}).clip(true)
  }

  @Builder
  private siteDetail() {
    this.section('来源详情')
    Column() {
      ForEach(this.profile.sources.filter((s: ComicSource): boolean => s.key === this.selection),(row: ComicSource) => {
        this.sourceRow(row,true)
      },(row: ComicSource): string => this.sourceKey(row))
      ComicOption({title:'测试连接',note:this.probing ? '测试中…' : this.row().message,symbol:9,open:(): void => { this.test(); }})
      if (['mangadex','xkcd','komga'].includes(this.selection)) {
        this.line('参与全部来源搜索','all')
      }
      if (this.selection !== 'bangumi') {
        ComicOption({title:'此来源的图片缓存',note:this.cacheSize,symbol:2,separator:!ComicSource.personal(this.selection),
          open:(): void => this.clearCache(this.selection)})
      }
      if (!ComicSource.personal(this.selection)) {
        ComicOption({title:'访问官方网站',symbol:15,separator:false,open:(): void => { this.website(this.selection); }})
      }
    }.box()
    this.caption(this.row().help)
    if (this.selection === 'komga') { this.caption('参与全部来源搜索后，关键词也会发往个人书库。') }
    if (ComicSource.personal(this.selection)) {
      this.section('服务器与账号')
      this.loginForm()
    }
  }

  @Builder
  private list() {
    this.sources(false)
    this.sources(true)
    this.section('更多设置')
    Column() {
      ComicOption({title:'语言与翻译',note:this.scriptName(),symbol:13,open:(): void => this.enter('language')})
      ComicOption({title:'网页账号管理',symbol:4,open:(): void => this.enter('accounts')})
      ComicOption({title:'追更与通知',symbol:9,note:this.profile.timed ? '定时追更已开启' : '',open:(): void => this.enter('updates')})
      if (this.profile.blocked.length || this.hiddenScripts) {
        ComicOption({symbol:23,title:'恢复已隐藏的作品',open:(): void => this.restoreItems()})
      }
      ComicOption({title:'漫画图片缓存',note:this.totalCache,symbol:2,separator:false,open:(): void => this.clearCache('')})
    }.box()
  }

  private move(from: number,to: number): void {
    try { this.service.library.move(from,to); this.refresh(); }
    catch(e) { this.message = comicError(e); }
  }

  @Builder
  private edit() {
    this.caption('长按拖动调整搜索顺序，也可以点按一项将它置顶。修改会自动保存。')
    this.section('搜索顺序')
    List({scroller:this.orderList}) {
      ForEach(this.profile.sources,(item: ComicSource,i: number) => {
        ListItem() {
          Row({space:12}) {
            Stack() {
              InkIcon({symbol:22,side:20,tint:this.accent})
            }.width(34).height(34).backgroundColor(InkTheme.soft(this.tint)).borderRadius(11)
            Column({space:3}) {
              Text(item.name).width('100%').fontSize(16).fontColor($r('app.color.ui_text_primary'))
              Text(this.subtitle(item)).width('100%').fontSize(13).fontColor($r('app.color.ui_text_muted'))
            }.layoutWeight(1)
            Text(String(i+1)).fontSize(14).fontWeight(FontWeight.Bold).width(32).textAlign(TextAlign.Center).fontColor(this.accent)
          }.padding({left:13,right:14,top:10,bottom:10}).width('100%').constraintSize({minHeight:70})
            .onClick(() => { this.move(i,0); this.orderList.scrollToIndex(0,true); })
        }
      },(s: ComicSource,i: number): string => s.key + i)
        .onMove((from: number,to: number) => this.move(from,to))
    }.divider({strokeWidth:0.5,color:$r('app.color.ui_border'),startMargin:16,endMargin:16})
      .layoutWeight(1).scrollBar(BarState.Off).box()
    if (this.message) { this.caption(this.message) }
  }

  @Builder
  private more() {
    if (this.selection === 'language') {
      this.section('漫画资料')
      Column() {
        ComicOption({title:'简繁转换',note:this.scriptName(),symbol:13,open:(): void => this.selectScript()})
        ComicOption({title:'简介翻译',note:this.links.includes('translate') ? '已启用 LibreTranslate' : '未启用',symbol:1,
          separator:false,open:(): void => this.enter('translate')})
      }.box()
      this.caption('简繁转换只处理文字资料。Pixiv 优先显示站点中文资料。可配置翻译服务，再从作品详情手动翻译。')
    } else if (this.selection === 'translate') {
      this.section('翻译服务')
      this.loginForm()
    } else if (this.selection === 'accounts') {
      this.section('在官方网站登录或退出')
      Column() {
        ComicOption({title:'Pixiv',symbol:4,open:(): void => { this.website('pixiv'); }})
        ComicOption({title:'Bangumi',symbol:4,separator:false,open:(): void => { this.website('bangumi'); }})
      }.box()
      this.caption('站点登录由网页自行管理。漫画搜索与资料查询只使用公开内容。')
    } else if (this.selection === 'updates') {
      this.section('追更检查')
      Column() {
        this.line('定时追更','timer','约每 6 小时')
        this.line('仅用 Wi-Fi 自动追更','trackWifi')
        this.line('有更新时通知我','notify')
        this.line('仅用 Wi-Fi 保存离线页','wifi')
      }.box()
      this.caption('系统根据电量与网络安排检查，错过的检查会在打开应用时补上。可在作品详情中关闭单部漫画的追更。')
    } else if (this.selection === 'library') {
      this.sources(true)
    } else {
      this.siteDetail()
    }
  }

  build() {
    if (this.selection === 'order') {
      Column() {
        this.edit()
      }.width('100%').height('100%').padding({left:16,right:16,bottom:28})
        .transition(TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({y:8})).animation({duration:190,curve:Curve.EaseOut}))
    } else {
      ForEach([this.selection],(key: string) => {
        Scroll() {
          Column() {
            if (!key) { this.list() }
            else { this.more() }
            if (this.message) {
              Text(this.message).fontSize(14).fontColor($r('app.color.ui_text_muted')).width('100%').padding(12)
            }
          }.width('100%').padding({left:19,right:14,bottom:28})
        }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.opacity(0.35).combine(TransitionEffect.translate({y:8})).animation({duration:190,curve:Curve.EaseOut}),
            TransitionEffect.IDENTITY))
      },(key: string): string => key)
    }
  }
}
