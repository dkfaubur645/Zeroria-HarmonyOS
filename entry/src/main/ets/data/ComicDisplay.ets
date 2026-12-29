import { StorageIO } from './StorageIO';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { ComicOptions } from '../model/Models';

export class ComicDisplay {
  static quality(v: ComicOptions, source: string): number {
    if (source === 'pixiv') return v.pixivQuality ?? v.quality;
    if (source === 'mangadex') return (v.saver ?? (v.quality === 0)) ? 0 : 1;
    return v.quality;
  }
  static options(stored?: ComicOptions, fallback: number = 0): ComicOptions {
    const v = new ComicOptions();
    v.mode = stored && [0,1,2].includes(stored.mode) ? stored.mode : fallback === 1 ? 1 : 0;
    v.rotation = stored && [0,1,2].includes(stored.rotation) ? stored.rotation : 0;
    v.keepAwake = stored?.keepAwake === true;
    v.paper = stored && [0,1,2].includes(stored.paper) ? stored.paper : 0;
    v.fitMode = stored && [0,1,2,3].includes(stored.fitMode) ? stored.fitMode : 0;
    v.clock = stored?.clock === true;
    v.cross = stored?.cross === true;
    v.hidePage = stored?.hidePage === true;
    v.rtl = stored?.rtl === true;
    v.trim = stored?.trim === true;
    v.quality = stored && [0,1,2].includes(stored.quality) ? stored.quality : 1;
    v.gap = stored && [0,6,10,14].includes(stored.gap) ? stored.gap : 6;
    v.windowLight = true;
    v.brightness = !stored || !Number.isFinite(stored.brightness) || !stored.brightness ||
      (!stored.windowLight && stored.brightness === 100) ? 0 :
      Math.max(stored.windowLight ? 2 : 20,Math.min(100,stored.brightness));
    v.pixivQuality = stored?.pixivQuality !== undefined && [0,1,2].includes(stored.pixivQuality) ?
      stored.pixivQuality : v.quality;
    v.saver = stored?.saver ?? v.quality === 0;
    v.volume = stored?.volume === true;
    v.speed = stored && [0,12,26,42].includes(stored.speed) ? stored.speed : 0;
    return v;
  }

  static fitScale(mode: number, imageWidth: number, imageHeight: number, frameWidth: number, frameHeight: number): number {
    if (imageWidth <= 0 || imageHeight <= 0 || frameWidth <= 0 || frameHeight <= 0) return 0;
    const width = frameWidth / imageWidth;
    const height = frameHeight / imageHeight;
    if (mode === 1) return width;
    if (mode === 2) return height;
    if (mode === 3) return 1;
    return width > height * 1.6 ? width : Math.min(width, height);
  }

  static modeIndex(options: ComicOptions): number {
    return options.mode === 0 ? (options.rtl ? 1 : 0) : options.mode + 1;
  }

  static setMode(options: ComicOptions, index: number): void {
    if (index < 0 || index > 3) return;
    options.mode = index < 2 ? 0 : index - 1;
    if (index < 2) options.rtl = index === 1;
  }

  static index(page: number, count: number, double: boolean, rtl: boolean): number {
    const step = double ? 2 : 1;
    const group = Math.floor(Math.max(0,Math.min(page,count-1)) / step);
    return rtl ? Math.max(0,Math.ceil(count / step) - 1 - group) : group;
  }

  static page(index: number,count: number,double: boolean,rtl: boolean): number {
    const step = double ? 2 : 1;
    const group = rtl ? Math.ceil(count / step) - 1 - index : index;
    return Math.max(0, Math.min(count-1,group * step));
  }

  // Only trim symmetric, nearly white margins. Stop the moment any ink is found.
  static margin(data: Uint8Array, stride: number, n: number): number {
    if (n < 8 || data.length < stride*n || stride < 4*n) return 0;
    const white = (x: number,y: number): boolean => {
      const at = y*stride+x*4;
      return data[at] > 244 && data[at+1] > 244 && data[at+2] > 244 && data[at+3] > 248;
    };
    const max = Math.floor(n*0.12);
    for (let d = 0; d < max; d++) {
      for (let i = d; i < n-d; i++) {
        if (!white(i,d) || !white(d,i) || !white(i,n-1-d) || !white(n-1-d,i)) return Math.max(0,d-1);
      }
    }
    return 0;
  }

  static async trimScale(path: string): Promise<number> {
    if (!path.startsWith('/') || path.includes('..')) return 1;
    return StorageIO.usingAsync<number>(path, fs.OpenMode.READ_ONLY, async (f: fs.File): Promise<number> => {
      const src = image.createImageSource(f.fd);
      try {
        const n = 96;
        const pixels = await src.createPixelMap({ desiredSize: {width:n,height:n},
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
        try {
          const stride = pixels.getBytesNumberPerRow();
          const raw = new ArrayBuffer(pixels.getPixelBytesNumber());
          await pixels.readPixelsToBuffer(raw);
          const margin = ComicDisplay.margin(new Uint8Array(raw),stride,n);
          return n / (n - 2 * margin);
        } finally { await pixels.release(); }
      } finally { await src.release(); }
    });
  }
}
