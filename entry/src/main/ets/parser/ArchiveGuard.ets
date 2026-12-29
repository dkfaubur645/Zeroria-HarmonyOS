import { StorageIO } from '../data/StorageIO';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

/** Inspect directory and local names before the system extractor sees an untrusted archive. */
export class ArchiveGuard {
  private static bytes(fd: number, start: number, size: number): Uint8Array {
    if (!Number.isSafeInteger(start) || start < 0 || size < 0 || size > 16 * 1024 * 1024) {
      throw new Error('压缩包偏移或目录大小无效');
    }
    const buf = new ArrayBuffer(size);
    try {
      if (fs.readSync(fd, buf, {offset: start, length: size}) !== size) throw new Error('压缩包读取不完整');
    } catch (e) { throw StorageIO.failure('无法读取压缩包目录', e as Error); }
    return new Uint8Array(buf);
  }

  static validPath(path: string): boolean {
    if (!path || path.length > 768 || /[\\:\u0000-\u001f\u007f]/.test(path) || path.includes('\ufffd')) return false;
    const parts = path.replace(/\/$/, '').split('/');
    return parts.length <= 48 && parts.every((part: string): boolean =>
      !!part && part !== '..' && part !== '.' && part.length <= 255);
  }

  static check(path: string, maxBytes: number = 512 * 1024 * 1024, maxFiles: number = 16000,
    limits?: Map<string,number>, maxFile: number = 256 * 1024 * 1024): string[] {
    const size = StorageIO.size(path);
    if (size < 22 || size > maxBytes) throw new Error('压缩包为空或过大');
    return StorageIO.using<string[]>(path, fs.OpenMode.READ_ONLY, (file: fs.File): string[] => {
      const length = Math.min(size, 65557);
      const tail = new DataView(ArchiveGuard.bytes(file.fd, size - length, length).buffer);
      let e = length - 22;
      while (e >= 0 && (tail.getUint32(e, true) !== 0x06054b50 || e + 22 + tail.getUint16(e + 20, true) !== length)) e--;
      if (e < 0 || tail.getUint32(e + 4, true) !== 0) throw new Error('压缩包尾记录异常或使用分卷');
      const entries = tail.getUint16(e + 10, true);
      const span = tail.getUint32(e + 12, true);
      const start = tail.getUint32(e + 16, true);
      if (!entries || entries > maxFiles || tail.getUint16(e + 8, true) !== entries ||
        start + span !== size - length + e) throw new Error('压缩包目录超限或损坏');
      const directory = ArchiveGuard.bytes(file.fd, start, span);
      const view = new DataView(directory.buffer);
      const names = new Set<string>();
      const paths: string[] = [];
      let total = 0;
      let at = 0;
      for (let i = 0; i < entries; i++) {
        if (at + 46 > span || view.getUint32(at, true) !== 0x02014b50) throw new Error('压缩包条目无效');
        const flags = view.getUint16(at + 8, true);
        const method = view.getUint16(at + 10, true);
        const packed = view.getUint32(at + 20, true);
        const unpacked = view.getUint32(at + 24, true);
        const len = view.getUint16(at + 28, true);
        const extra = view.getUint16(at + 30, true);
        const note = view.getUint16(at + 32, true);
        const mode = view.getUint16(at + 40, true) & 0xf000;
        const offset = view.getUint32(at + 42, true);
        total += unpacked;
        if (flags & 1 || (method !== 0 && method !== 8) || (mode && mode !== 0x4000 && mode !== 0x8000) ||
          len > 2048 || total > maxBytes || unpacked > maxFile || (method === 0 && packed !== unpacked) || packed * 500 + 1048576 < unpacked ||
          at + 46 + len + extra + note > span) throw new Error('压缩包含加密、特殊文件或展开大小超限');
        const bytes = directory.slice(at + 46, at + 46 + len);
        const name = util.TextDecoder.create('utf-8').decodeToString(bytes);
        if (!ArchiveGuard.validPath(name) || names.has(name)) throw new Error('压缩包文件名重复或路径不安全');
        const header = ArchiveGuard.bytes(file.fd, offset, 30 + len);
        const local = new DataView(header.buffer);
        if (local.getUint32(0, true) !== 0x04034b50 || local.getUint16(26, true) !== len ||
          local.getUint16(8, true) !== method || local.getUint16(6, true) !== flags ||
          offset + 30 + len + local.getUint16(28, true) + packed > start) throw new Error('压缩包文件头冲突');
        for (let k = 0; k < len; k++) if (header[30 + k] !== bytes[k]) throw new Error('压缩包路径不一致');
        if (!(flags & 8) && (local.getUint32(18,true) !== packed || local.getUint32(22,true) !== unpacked ||
          local.getUint32(14,true) !== view.getUint32(at + 16,true))) throw new Error('压缩包文件长度或校验字段不一致');
        if (name.endsWith('/') && unpacked) throw new Error('压缩包目录项异常');
        names.add(name);
        if (!name.endsWith('/')) limits?.set(name,unpacked);
        if (!name.endsWith('/')) paths.push(name);
        at += 46 + len + extra + note;
      }
      if (at !== span) throw new Error('压缩包尾部数据异常');
      return paths;
    });
  }
}
