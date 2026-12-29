import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

// A failed lookup must never be interpreted as permission to create an empty library.
export class StorageIO {
  static failure(action: string, error: Error): Error {
    const code = (error as BusinessError).code;
    // SDK messages may contain a private path or picker URI. Keep the diagnostic code.
    if (code !== undefined) return new Error(action + '（错误码 ' + code + '）');
    return error.message ? error : new Error(action);
  }

  static exists(path: string): boolean {
    try { return fs.accessSync(path); }
    catch (e) { throw StorageIO.failure('无法确认文件是否存在，请检查访问权限', e as Error); }
  }

  static size(path: string): number {
    try { return fs.statSync(path).size; }
    catch (e) { throw StorageIO.failure('无法读取文件大小', e as Error); }
  }

  static list(path: string): string[] {
    try { return fs.listFileSync(path); }
    catch (e) { throw StorageIO.failure('无法读取文件列表', e as Error); }
  }

  static readText(path: string): string {
    try { return fs.readTextSync(path); }
    catch (e) { throw StorageIO.failure('无法读取文件，请检查访问权限', e as Error); }
  }

  static remove(path: string): void {
    try { if (fs.accessSync(path)) fs.unlinkSync(path); }
    catch (e) { throw StorageIO.failure('未能删除文件', e as Error); }
  }

  // Used only while propagating an earlier error. Never recurse into a path
  // that was supposed to be a temporary file, or obscure the primary failure.
  static discardTemporary(path: string): void {
    try { StorageIO.remove(path); }
    catch (_) { console.warn('临时文件清理失败，已保留原始错误'); }
  }

  static copy(source: string, destination: string): void {
    try {
      const size = fs.statSync(source).size;
      fs.copyFileSync(source, destination);
      if (fs.statSync(destination).size !== size) throw new Error('文件未完整复制，请检查存储空间');
    } catch (e) { throw StorageIO.failure('复制失败，请检查存储空间', e as Error); }
  }

  private static open(path: string, mode: number): fs.File {
    try { return fs.openSync(path, mode); }
    catch (e) { throw StorageIO.failure('无法打开文件，请检查访问权限和存储空间', e as Error); }
  }

  private static close(file: fs.File, completed: boolean): void {
    try { fs.closeSync(file); }
    catch (e) {
      // A failed close can report a late write error. Never turn that into success,
      // but keep the original reason when both the operation and the close fail.
      if (completed) throw StorageIO.failure('关闭文件失败，请检查存储空间', e as Error);
      console.warn('文件操作失败，关闭文件时也发生错误');
    }
  }

  static using<T>(path: string, mode: number, work: (file: fs.File) => T): T {
    const file = StorageIO.open(path, mode);
    let completed = false;
    try {
      const result = work(file);
      completed = true;
      return result;
    } catch (e) {
      throw StorageIO.failure('文件操作失败，请检查访问权限和存储空间', e as Error);
    } finally {
      StorageIO.close(file, completed);
    }
  }

  static async usingAsync<T>(path: string, mode: number, work: (file: fs.File) => Promise<T>): Promise<T> {
    const file = StorageIO.open(path, mode);
    let completed = false;
    try {
      const result = await work(file);
      completed = true;
      return result;
    } catch (e) {
      throw StorageIO.failure('文件处理失败，请检查原文件和存储空间', e as Error);
    } finally {
      StorageIO.close(file, completed);
    }
  }
}
