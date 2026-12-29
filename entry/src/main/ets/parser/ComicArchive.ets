import { StorageIO } from '../data/StorageIO';
import { fileIo as fs, statfs } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { ChapterRecord, ParsedBook } from '../model/Models';
import { LibraryStore } from '../data/LibraryStore';
import { OnlineBookExporter } from '../data/OnlineBookExporter';
import { ArchiveGuard } from './ArchiveGuard';

export class ComicArchive {
  static readonly MAX_TOTAL: number = 512 * 1024 * 1024;
  static readonly MAX_PAGE: number = 32 * 1024 * 1024;
  static readonly MAX_PAGES: number = 3000;

  static imageName(name: string): boolean {
    return /\.(?:jpe?g|png|gif|webp|bmp|avif)$/i.test(name) &&
      !name.split('/').some((part: string): boolean => part.startsWith('.') || part === '__MACOSX');
  }

  static compare(first: string, second: string): number {
    const a = first.toLowerCase().match(/\d+|[^\d]+/g) ?? [];
    const b = second.toLowerCase().match(/\d+|[^\d]+/g) ?? [];
    for (let i = 0; i < Math.min(a.length,b.length); i++) {
      if (a[i] === b[i]) continue;
      if (/^\d/.test(a[i]) && /^\d/.test(b[i])) {
        const x = a[i].replace(/^0+(?=\d)/,'');
        const y = b[i].replace(/^0+(?=\d)/,'');
        if (x.length !== y.length) return x.length - y.length;
        if (x === y) return a[i].length - b[i].length;
        return x < y ? -1 : 1;
      }
      return a[i] < b[i] ? -1 : 1;
    }
    return a.length - b.length || (first === second ? 0 : first < second ? -1 : 1);
  }

  static space(root: string, required: number): void {
    try {
      if (statfs.getFreeSizeSync(root) < required + 16 * 1024 * 1024) throw new Error('本机空间不足，请先释放空间再导入');
    } catch (e) { throw StorageIO.failure('无法确认本机剩余空间，已停止写入', e as Error); }
  }

  static checkImage(bytes: Uint8Array): string {
    if (bytes.length < 16) return '';
    if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'jpg';
    if (bytes[0] === 0x89 && bytes[1] === 80 && bytes[2] === 78 && bytes[3] === 71 &&
      bytes[4] === 13 && bytes[5] === 10 && bytes[6] === 26 && bytes[7] === 10) return 'png';
    if (bytes[0] === 71 && bytes[1] === 73 && bytes[2] === 70 && bytes[3] === 56) return 'gif';
    if (bytes[0] === 66 && bytes[1] === 77) return 'bmp';
    if (bytes[0] === 82 && bytes[1] === 73 && bytes[2] === 70 && bytes[3] === 70 && bytes[8] === 87 &&
      bytes[9] === 69 && bytes[10] === 66 && bytes[11] === 80) return 'webp';
    if (bytes[4] === 102 && bytes[5] === 116 && bytes[6] === 121 && bytes[7] === 112 &&
      bytes[8] === 97 && bytes[9] === 118 && bytes[10] === 105 && bytes[11] === 102) return 'avif';
    return '';
  }

  static pages(fileNames: string[]): string[] {
    const ordered = fileNames.filter((name: string): boolean => ComicArchive.imageName(name)).sort(ComicArchive.compare);
    if (!ordered.length) throw new Error('没有识别到漫画图片');
    if (ordered.length > ComicArchive.MAX_PAGES) throw new Error('一次最多导入 3000 页');
    return ordered;
  }

  static async parse(original: string, root: string, name: string, format: string): Promise<ParsedBook> {
    const sizes = new Map<string,number>();
    const list = ArchiveGuard.check(original,ComicArchive.MAX_TOTAL,6000,sizes,ComicArchive.MAX_PAGE);
    const pages = ComicArchive.pages(list);
    let total = 0;
    sizes.forEach((size: number): void => { total += size; });
    ComicArchive.space(root,total);
    const stage = root + '/unpack';
    const media = root + '/media';
    LibraryStore.ensureDirectory(stage);
    LibraryStore.ensureDirectory(media);
    try {
      await zlib.decompressFile(original,stage);
      const result = new ParsedBook();
      result.title = name.replace(/\.(?:cbz|zip)$/i,'').trim() || '图片漫画';
      result.author = '未知作者';
      result.fileType = format;
      let written = 0;
      for (let i = 0; i < pages.length; i++) {
        const path = stage + '/' + pages[i];
        const info = fs.lstatSync(path);
        if (!info.isFile() || info.isSymbolicLink() || info.size !== sizes.get(pages[i]) || info.size <= 16) {
          throw new Error('第 ' + (i+1) + ' 页损坏或文件长度异常');
        }
        const all = await ComicArchive.prepare(path,media,i);
        for (const p of all) {
          written += fs.statSync(p.content.slice(6)).size;
          if (written > ComicArchive.MAX_TOTAL || result.chapters.length >= 6000) throw new Error('漫画展开后超过存储上限');
          result.chapters.push(p);
        }
      }
      result.coverPath = result.chapters[0].content.slice(6);
      result.description = '本地漫画 · ' + pages.length + ' 页' +
        (result.chapters.length === pages.length ? '' : ' · 长图已分为 ' + result.chapters.length + ' 段');
      return result;
    } catch (e) {
      throw StorageIO.failure('漫画解压或页面处理失败，请检查原文件及剩余空间', e as Error);
    } finally { LibraryStore.deleteRecursively(stage); }
  }

  static async dimensions(path: string): Promise<image.Size> {
    return StorageIO.usingAsync<image.Size>(path, fs.OpenMode.READ_ONLY, async (f: fs.File): Promise<image.Size> => {
      const source = image.createImageSource(f.fd);
      try {
        const size = (await source.getImageInfo()).size;
        ComicArchive.validateDimensions(size.width,size.height);
        return size;
      } finally { await source.release(); }
    });
  }

  static validateDimensions(width: number, height: number): void {
    if (!Number.isInteger(width) || !Number.isInteger(height) || width <= 0 || height <= 0 ||
      width > 20000 || height > 64000 || width * height > 80000000) throw new Error('图片尺寸无效或过大');
  }

  static async prepare(path: string, dir: string, i: number): Promise<ChapterRecord[]> {
    return StorageIO.usingAsync<ChapterRecord[]>(path, fs.OpenMode.READ_ONLY, async (fh: fs.File): Promise<ChapterRecord[]> => {
      const pages: ChapterRecord[] = [];
      const head = new ArrayBuffer(16);
      const ext = fs.readSync(fh.fd,head) === 16 ? ComicArchive.checkImage(new Uint8Array(head)) : '';
      if (!ext) throw new Error('第 ' + (i + 1) + ' 页不是有效的图片');
      const source = image.createImageSource(fh.fd);
      try {
        const size = (await source.getImageInfo()).size;
        ComicArchive.validateDimensions(size.width,size.height);
        const count = size.height > 6000 && size.height > size.width * 3 ? Math.ceil(size.height / 3600) : 1;
        const stride = Math.ceil(size.height / count);
        for (let part = 0; part < count; part++) {
          const start = part * stride;
          const height = Math.min(size.height - start,stride);
          const file = dir + '/p' + i + '-' + part + '.' + (count > 1 ? 'png' : ext);
          if (count === 1) {
            const sample = await source.createPixelMap({desiredSize:{width:24,height:24}});
            await sample.release();
            fs.renameSync(path,file);
          } else {
            ComicArchive.space(dir,Math.min(size.width * height * 4,ComicArchive.MAX_PAGE));
            const tile = await source.createPixelMap({
              desiredRegion: { x: 0, y: start, size: { width: size.width,height: height } }
            });
            try {
              const tileSize = (await tile.getImageInfo()).size;
              if (tileSize.width !== size.width || tileSize.height !== height) throw new Error('系统未能正确分割长图');
              const mode = fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY;
              await StorageIO.usingAsync<void>(file, mode, async (handle: fs.File): Promise<void> => {
                const packer = image.createImagePacker();
                try { await packer.packToFile(tile,handle.fd,{format:'image/png',quality:100}); }
                catch (e) { throw StorageIO.failure('第 ' + (i + 1) + ' 页分段写入失败', e as Error); }
                finally { await packer.release(); }
              });
            } finally { await tile.release(); }
          }
          const page = new ChapterRecord('第 ' + (i+1) + ' 页' + (count > 1 ? ' · ' + (part+1) + '/' + count : ''),'image:' + file);
          page.originalPage = i;
          page.part = part;
          page.imageWidth = size.width;
          page.imageHeight = height;
          page.key = 'p' + i + '-' + part;
          pages.push(page);
        }
        return pages;
      } finally { await source.release(); }
    });
  }

  static folder(root: string, out: string): void {
    const paths: string[] = [];
    let total = 0;
    let entries = 0;
    const visit = (path: string,depth: number): void => {
      if (depth > 12) throw new Error('文件夹层级过深');
      for (const name of fs.listFileSync(path)) {
        if (name.startsWith('.') || name === '__MACOSX' || !ArchiveGuard.validPath(name) || name.includes('/')) continue;
        const item = path + '/' + name;
        if (++entries > 6000) throw new Error('所选目录文件过多，请选择单本漫画文件夹');
        const s = fs.lstatSync(item);
        if (s.isSymbolicLink()) continue;
        if (s.isDirectory()) visit(item,depth + 1);
        else if (s.isFile() && ComicArchive.imageName(name)) {
          if (s.size > ComicArchive.MAX_PAGE || (total += s.size) > ComicArchive.MAX_TOTAL) throw new Error('图片文件过大');
          paths.push(item);
        }
      }
    };
    visit(root,0);
    ComicArchive.space(out.substring(0,out.lastIndexOf('/')),total * 2);
    OnlineBookExporter.writeComicArchive(out,ComicArchive.pages(paths));
  }
}
