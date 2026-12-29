import { StorageIO } from './StorageIO';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { LibraryStore } from './LibraryStore';
import { LibrarySnapshot } from '../model/Models';

export class AvatarFiles {
  static async preview(path: string): Promise<image.PixelMap> {
    return StorageIO.usingAsync<image.PixelMap>(path, fs.OpenMode.READ_ONLY, async (f: fs.File): Promise<image.PixelMap> => {
      const source = image.createImageSource(f.fd);
      try {
        const size = (await source.getImageInfo()).size;
        if (!size.width || !size.height || size.width * size.height > 100000000) throw new Error('图片尺寸过大');
        const ratio = Math.min(1,2048 / Math.max(size.width,size.height));
        return await source.createPixelMap({editable:true,desiredSize:{
          width:Math.max(1,Math.round(size.width * ratio)),height:Math.max(1,Math.round(size.height * ratio))}});
      } finally { await source.release(); }
    });
  }

  static async crop(context: common.UIAbilityContext,path: string,zoom: number,dx: number,dy: number): Promise<string> {
    const folder = context.filesDir + '/avatars';
    LibraryStore.ensureDirectory(folder);
    const target = folder + '/' + LibraryStore.unique('portrait') + '.png';
    const pix = await AvatarFiles.preview(path);
    try {
      const size = (await pix.getImageInfo()).size;
      const side = Math.max(1,Math.floor(Math.min(size.width,size.height) / Math.max(1,Math.min(4,zoom))));
      const left = Math.round((size.width-side)/2 - dx*side);
      const top = Math.round((size.height-side)/2 - dy*side);
      await pix.crop({x:Math.max(0,Math.min(size.width-side,left)),y:Math.max(0,Math.min(size.height-side,top)),
        size:{width:side,height:side}});
      if (side > 512) await pix.scale(512/side,512/side);
      const packer = image.createImagePacker();
      try {
        const out = fs.openSync(target,fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC);
        try { await packer.packToFile(pix,out.fd,{format:'image/png',quality:100}); }
        finally { fs.closeSync(out); }
      } finally { await packer.release(); }
      if (!fs.statSync(target).size) throw new Error('未能写入头像');
      return target;
    } catch (e) {
      StorageIO.discardTemporary(target);
      throw e as Error;
    } finally { await pix.release(); }
  }

  // Every recovery index is a live reference. Refuse to clean if one cannot be read.
  static unused(context: common.UIAbilityContext): string[] {
    const folder = context.filesDir + '/avatars';
    try {
      if (!fs.accessSync(folder) || fs.lstatSync(folder).isSymbolicLink()) return [];
    } catch (e) { throw StorageIO.failure('无法核对头像目录，已停止清理', e as Error); }
    const root = LibraryStore.rootDir(context);
    const current = root + '/library.json';
    const refs = new Set<string>();
    const records = [current,current + '.bak'].concat(LibraryStore.history(context).map((name):string => root + '/recovery/' + name));
    for (const record of records) {
      if (!StorageIO.exists(record)) continue;
      let state: LibrarySnapshot;
      try {
        state = JSON.parse(StorageIO.readText(record)) as LibrarySnapshot;
      } catch (_) {
        throw new Error('无法确认头像引用，请先检查书库恢复点');
      }
      if (!state || !Array.isArray(state.books)) throw new Error('请先检查书库恢复点');
      if (state.avatarPath) refs.add(state.avatarPath);
    }
    return StorageIO.list(folder).filter((n):boolean =>
      /^(?:avatar_\d+|portrait-\d+-[a-f0-9]+)\.(?:png|jpg|jpeg|webp|img)$/i.test(n))
      .map((n):string => folder + '/' + n)
      .filter((file):boolean => !refs.has(file) && !fs.lstatSync(file).isSymbolicLink() && fs.statSync(file).isFile());
  }

  static clear(context: common.UIAbilityContext, approved: string[]): number {
    const unused = AvatarFiles.unused(context).filter((path):boolean => approved.includes(path));
    for (const file of unused) StorageIO.remove(file);
    return unused.length;
  }
}
