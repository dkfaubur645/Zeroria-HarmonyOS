import { BookRecord, NoteRecord } from '../model/Models';

export class NoteThread {
  parent: NoteRecord;
  replies: NoteRecord[] = [];
  constructor(note: NoteRecord) { this.parent = note; }
}

/** Android's reply prefix contains a device-local row number, not a cross-device ID. */
export class ReaderNotes {
  static parent(text: string): string {
    const match = /^\u0001reply:([1-9]\d{0,18})\u0001/.exec(text);
    return match ? match[1] : '';
  }
  static body(text: string): string {
    return (text || '').replace(/^\u0001reply:[^\u0001]*\u0001/,'').replace(/\u0001/g,'');
  }
  static display(text: string): string {
    return (ReaderNotes.parent(text) ? '回复 · ' : '') + ReaderNotes.body(text);
  }
  static number(note: NoteRecord): string {
    if (/^[1-9]\d{0,17}$/.test(note.id)) return note.id;
    return String(Math.max(1,Math.floor(note.createdAt || 1)));
  }
  static encode(id: string, text: string): string {
    return (id ? '\u0001reply:' + id + '\u0001' : '') + text.trim();
  }
  static group(notes: NoteRecord[]): NoteThread[] {
    const roots: NoteThread[] = [];
    const orphans: NoteThread[] = [];
    for (const note of notes) {
      if (note.noteText && !ReaderNotes.parent(note.noteText)) roots.push(new NoteThread(note));
    }
    for (const note of notes) {
      const parent = ReaderNotes.parent(note.noteText);
      if (!parent) continue;
      const same = roots.filter((r): boolean => r.parent.bookId === note.bookId &&
        r.parent.chapterIndex === note.chapterIndex && r.parent.paragraphIndex === note.paragraphIndex);
      let matches = same.filter((r): boolean => note.replyTo ? r.parent.syncId === note.replyTo :
        ReaderNotes.number(r.parent) === parent);
      // Old Android exports omit the row number. Only accept a unique matching passage.
      if (!note.replyTo && !matches.length && note.selectedText) matches = same.filter((r): boolean =>
        r.parent.selectedText === note.selectedText && r.parent.createdAt <= note.createdAt);
      if (matches.length === 1) matches[0].replies.push(note);
      else orphans.push(new NoteThread(note));
    }
    return roots.concat(orphans);
  }

  static complete(book: BookRecord): boolean {
    return book.downloadComplete !== false && book.totalChapters > 0 &&
      (!book.downloadKey || !book.availableChapters || book.availableChapters >= book.totalChapters);
  }
  static remaining(book: BookRecord): string {
    if (!ReaderNotes.complete(book)) return '下载完成后估算';
    if (book.finishedAt) return '已读完';
    const minutes = Math.max(0,book.totalChapters - book.currentChapterIndex - 1) * 5;
    if (!minutes) return '不足 5 分钟';
    return '约 ' + (minutes >= 60 ? Math.floor(minutes / 60) + ' 小时 ' : '') + (minutes % 60) + ' 分钟';
  }
}
