import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { ComicOptions } from '../model/Models';

export class ComicDisplay {
  static options(stored?: ComicOptions, fallback: number = 0): ComicOptions {
    const v = new ComicOptions();
    v.mode = stored && [0,1,2].includes(stored.mode) ? stored.mode : fallback === 1 ? 1 : 0;
    v.rotation = stored && [0,1,2].includes(stored.rotation) ? stored.rotation : 0;
    v.keepAwake = stored?.keepAwake === true;
    v.rtl = stored?.rtl === true;
    v.trim = stored?.trim === true;
    v.quality = stored && [0,1,2].includes(stored.quality) ? stored.quality : 1;
    v.gap = stored && [0,6,14].includes(stored.gap) ? stored.gap : 6;
    v.brightness = stored && Number.isFinite(stored.brightness) ? Math.max(20,Math.min(100,stored.brightness)) : 100;
    v.volume = stored?.volume === true;
    v.speed = stored && [0,12,26,42].includes(stored.speed) ? stored.speed : 0;
    return v;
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
    const f = fs.openSync(path,fs.OpenMode.READ_ONLY);
    try {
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
    } finally { fs.closeSync(f); }
  }
}
