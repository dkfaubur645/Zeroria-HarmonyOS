import { ChapterRecord, TextPosition } from '../model/Models';
import { DataCodec } from './DataCodec';

export class TextAnchor {
  v: number = 1;
  unit: string = 'utf16';
  offset: number = 0;
  length: number = 0;
  bodyHash: string = '';
  before?: number;
  width?: number;
  contextHash?: string;
}

/** Offset on the display string includes a title and two line feeds. Body offsets never do. */
export class TextAnchors {
  static trim(text: string): string {
    let start = 0;
    let end = text.length;
    while (start < end && text.charCodeAt(start) <= 32) start++;
    while (end > start && text.charCodeAt(end - 1) <= 32) end--;
    return text.slice(start, end);
  }

  static body(chapter: ChapterRecord): string {
    const title = TextAnchors.trim(chapter.title);
    const raw = TextAnchors.trim(chapter.content);
    return title && raw.startsWith(title) ? TextAnchors.trim(raw.slice(title.length)) : raw;
  }

  static prefix(chapter: ChapterRecord): number {
    const title = TextAnchors.trim(chapter.title);
    return title ? title.length + 2 : 0;
  }

  static boundary(b: string, n: number): boolean {
    return n === 0 || n === b.length || !(b.charCodeAt(n) >= 0xdc00 && b.charCodeAt(n) <= 0xdfff &&
      b.charCodeAt(n - 1) >= 0xd800 && b.charCodeAt(n - 1) <= 0xdbff);
  }

  static capture(chapter: ChapterRecord, bodyOffset: number): TextPosition {
    const p = new TextPosition();
    const b = TextAnchors.body(chapter);
    p.bodyOffset = Math.max(0, Math.min(b.length, Math.floor(bodyOffset)));
    if (!TextAnchors.boundary(b, p.bodyOffset)) p.bodyOffset--;
    p.offset = p.bodyOffset + TextAnchors.prefix(chapter);
    p.chapterTitle = chapter.title;
    p.chapterKey = chapter.key ?? '';
    let left = Math.max(0, p.bodyOffset - 24);
    let right = Math.min(b.length, p.bodyOffset + 24);
    if (!TextAnchors.boundary(b, left)) left--;
    if (!TextAnchors.boundary(b, right)) right++;
    p.before = b.slice(left, p.bodyOffset);
    p.after = b.slice(p.bodyOffset, right);
    return p;
  }

  static locate(chapter: ChapterRecord, p: TextPosition): number {
    if (!p.offset || (p.chapterTitle && chapter.title !== p.chapterTitle)) return -1;
    const b = TextAnchors.body(chapter);
    const at = Math.max(0, p.offset - TextAnchors.prefix(chapter));
    const sample = p.before + p.after;
    if (!sample || b.slice(at - p.before.length, at + p.after.length) === sample) {
      return at <= b.length && TextAnchors.boundary(b, at) ? at : -1;
    }
    const i = b.indexOf(sample);
    return i >= 0 && i === b.lastIndexOf(sample) ? i + p.before.length : -1;
  }

  private static scope(id: string, index: number, chapter: ChapterRecord): string {
    return 'zeroria-text-v1\n' + id + '\n' + index + '\n' + TextAnchors.trim(chapter.title) + '\n';
  }

  static encode(id: string, index: number, chapter: ChapterRecord, display: number): TextAnchor | undefined {
    if (!id || display <= 0 || !Number.isInteger(display) || chapter.content.startsWith('image:') ||
      DataCodec.encode(chapter.content).length > 1048576) return undefined;
    const b = TextAnchors.body(chapter);
    const pos = display - TextAnchors.prefix(chapter);
    if (pos < 0 || pos > b.length || b.length < 32 || !TextAnchors.boundary(b, pos)) return undefined;
    const scope = TextAnchors.scope(id, index, chapter);
    const a = new TextAnchor();
    a.offset = pos;
    a.length = b.length;
    a.bodyHash = DataCodec.digest(scope + b);
    let l = Math.max(0, Math.min(pos - 24, b.length - 48));
    let r = Math.min(l + 48, b.length);
    if (!TextAnchors.boundary(b, l)) l--;
    if (!TextAnchors.boundary(b, r)) r++;
    const sample = b.slice(l, r);
    if (b.indexOf(sample) === b.lastIndexOf(sample)) {
      a.before = pos - l;
      a.width = r - l;
      a.contextHash = DataCodec.digest(scope + sample);
    }
    return a;
  }

  static resolve(id: string, index: number, chapter: ChapterRecord, display: number, a: TextAnchor): number {
    const prefix = TextAnchors.prefix(chapter);
    if (!a || !id || a.v !== 1 || a.unit !== 'utf16' || !Number.isInteger(a.offset) || display <= 0 ||
      display !== prefix + a.offset || !Number.isInteger(a.length) || a.length < 32 || a.length > 1048576 ||
      a.offset < 0 || a.offset > a.length || DataCodec.encode(chapter.content).length > 1048576) return -1;
    const body = TextAnchors.body(chapter);
    const scope = TextAnchors.scope(id, index, chapter);
    if (a.length === body.length && a.bodyHash === DataCodec.digest(scope + body)) {
      return TextAnchors.boundary(body, a.offset) ? display : -1;
    }
    const radius = Math.min(256, Math.max(16, Math.floor(a.length / 8)));
    const width = a.width ?? 0;
    const before = a.before ?? -1;
    if (Math.abs(body.length - a.length) > radius || !a.contextHash || !Number.isInteger(width) ||
      !Number.isInteger(before) || width < 32 || width > 50 || before < 0 || before > width ||
      before > a.offset || a.offset - before + width > a.length) return -1;
    const end = Math.min(body.length - width, a.offset - before + radius);
    for (let i = Math.max(0, a.offset - before - radius); i <= end; i++) {
      if (!TextAnchors.boundary(body, i) || !TextAnchors.boundary(body, i + width) ||
        !TextAnchors.boundary(body, i + before)) continue;
      const window = body.slice(i, i + width);
      if (DataCodec.digest(scope + window) === a.contextHash && body.indexOf(window) === body.lastIndexOf(window)) {
        return prefix + i + before;
      }
    }
    return -1;
  }
}
