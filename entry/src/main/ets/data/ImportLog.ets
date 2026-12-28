import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { LibraryStore } from './LibraryStore';

export class ImportLine {
  id: string = LibraryStore.unique('entry');
  at: number = Date.now();
  name: string;
  book: string;
  folder: boolean;
  status: string;
  error: string;

  constructor(name: string, folder: boolean, status: string, book: string = '', reason: string = '') {
    this.name = name.split(/[\\/]/).pop()?.replace(/[\x00-\x1f]/g,'').slice(0,180) || '未命名文件';
    this.book = book;
    this.folder = folder;
    this.status = status;
    this.error = reason.replace(/(?:file|https?|content):\S+|\/\S+/gi,'所选文件')
      .replace(/^Error:\s*/,'').replace(/[\x00-\x1f]/g,' ').slice(0,200);
  }
}

/** File selections are temporary grants. Store display names, never URIs or source folders. */
export class ImportLog {
  private static file(context: common.UIAbilityContext): string {
    return LibraryStore.rootDir(context) + '/imports.json';
  }

  static list(context: common.UIAbilityContext): ImportLine[] {
    try {
      const path = ImportLog.file(context);
      if (!fs.accessSync(path) || fs.statSync(path).size > 524288) return [];
      const list = JSON.parse(fs.readTextSync(path)) as ImportLine[];
      return list.filter((r):boolean => !!r && typeof r.id === 'string' && typeof r.name === 'string' &&
        typeof r.error === 'string' && Number.isFinite(r.at)).slice(0,200);
    } catch (_) { return []; }
  }

  static save(context: common.UIAbilityContext, rows: ImportLine[]): void {
    LibraryStore.ensureDirectory(LibraryStore.rootDir(context));
    LibraryStore.writeAtomic(ImportLog.file(context),JSON.stringify(rows.slice(0,200)));
  }

  static append(context: common.UIAbilityContext, batch: ImportLine[]): void {
    if (!batch.length) return;
    ImportLog.save(context,batch.slice().reverse().concat(ImportLog.list(context)));
  }
}
