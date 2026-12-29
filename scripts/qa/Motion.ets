import { FrameCallback, UIContext } from '@ohos.arkui.UIContext';
import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

// Staged QA only. One explicitly armed transition, fixture screens only.
// Keep encoding and loopback transport outside the rendering interval.
export class Motion extends FrameCallback {
  private ui: UIContext;
  private maps: image.PixelMap[] = [];
  private ticks: number[] = [];
  private first: number = 0;
  private name: string;

  constructor(ui: UIContext, name: string) {
    super();
    this.ui = ui;
    this.name = name;
  }

  static next(ui: UIContext, name: string): void {
    if (AppStorage.get<string>('qaMotion') !== name) return;
    AppStorage.setOrCreate<string>('qaMotion','');
    ui.postFrameCallback(new Motion(ui,name));
  }

  onFrame(t: number): void {
    if (!this.first) this.first = t;
    const elapsed = Math.round((t - this.first) / 1000000);
    try {
      this.maps.push(this.ui.getComponentSnapshot().getSync('zMotionRoot',{scale:0.243,waitUntilRenderFinished:false}));
      this.ticks.push(elapsed);
      if (elapsed < 418 && this.maps.length < 32) {
        this.ui.postFrameCallback(this);
        return;
      }
    } catch (_) { hilog.warn(0,'ZParity','frame unavailable'); }
    this.save().catch(() => hilog.warn(0,'ZParity','frame collection unavailable'));
  }

  private async save(): Promise<void> {
    const packer = image.createImagePacker();
    try {
      for (let i = 0; i < this.maps.length; i++) {
        let bytes: ArrayBuffer;
        try {
          bytes = await packer.packToData(this.maps[i],{format:'image/jpeg',quality:83});
        } catch (_) {
          hilog.warn(0,'ZParity','cannot encode frame %{public}d',i);
          return;
        }
        const client = http.createHttp();
        try {
          const res = await client.request('http://127.0.0.1:46837/fixture/frame-' + this.name + '-' + i + '.jpg',
            {method:http.RequestMethod.PUT,extraData:bytes,connectTimeout:1500,readTimeout:2400,usingCache:false});
          if (res.responseCode < 200 || res.responseCode >= 300) throw new Error('Frame rejected');
        } catch (_) {
          hilog.warn(0,'ZParity','loopback rejected frame %{public}d',i);
          return;
        } finally { client.destroy(); }
      }
      hilog.info(0,'ZParity','motion %{public}s %{public}s',this.name,this.ticks.join(','));
    } finally {
      for (const map of this.maps) {
        try { await map.release(); }
        catch (_) { hilog.warn(0,'ZParity','frame release failed'); }
      }
      try { await packer.release(); }
      catch (_) { hilog.warn(0,'ZParity','encoder release failed'); }
    }
  }
}
