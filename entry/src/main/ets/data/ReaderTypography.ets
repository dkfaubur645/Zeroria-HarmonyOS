// Saved marks, bookmarks and cross-device anchors use the original two-space
// display offsets. Change indentation at render time, never in the stored text.
export class ReaderTypography {
  // Android's TextView multiplies the entire CJK line box, while ArkUI's
  // lineHeight takes an absolute value. Measure and display with the same box.
  static lineBox(size: number, multiplier: number): number {
    return Math.round(size * multiplier * 1.42);
  }

  static prefix(indent: number): string {
    return '　'.repeat(Math.max(0, Math.min(8, Math.round(indent))));
  }

  static display(text: string, indent: number, compact: boolean = false): string {
    if (compact) text = text.replace(/\n\n/g, '\n');
    if (indent === 2) return text;
    return text.replace(/(^|\n)　　/g, '$1' + ReaderTypography.prefix(indent));
  }

  static spacing(text: string, gap: number): number {
    return gap > 0 ? (text.match(/\n\n/g) ?? []).length * gap : 0;
  }

  // A paragraph separator remains selectable. Its second line occupies the
  // selected gap, independent of the height of lines containing glyphs.
  static runs(text: string, gap: number): string[] {
    if (gap <= 0) return [text.replace(/\n\n/g, '\n')];
    const output: string[] = [];
    let start = 0;
    while (start < text.length) {
      const split = text.indexOf('\n\n',start);
      if (split < 0) {
        output.push(text.slice(start));
        break;
      }
      output.push(text.slice(start,split+1));
      output.push('\n');
      start = split+2;
    }
    return output;
  }

  static offset(text: string, value: number, indent: number, fromDisplay: boolean, compact: boolean = false): number {
    const width = ReaderTypography.prefix(indent).length;
    if (width === 2 && !compact) return value;
    const before = fromDisplay ? width : 2;
    const after = fromDisplay ? 2 : width;
    let delta = 0;
    let raw = 0;
    while (raw < text.length) {
      const start = raw + (fromDisplay ? delta : 0);
      if (start > value) break;
      if (text.startsWith('　　', raw)) {
        if (value < start + before) return value + (fromDisplay ? -delta : delta) -
          Math.max(0, value - start - after);
        delta += width - 2;
      }
      const newline = text.indexOf('\n', raw);
      if (newline < 0) break;
      raw = newline + 1;
      if (compact && text.charAt(raw) === '\n') {
        if (raw + (fromDisplay ? delta : 0) > value) break;
        if (!fromDisplay && value === raw) return value + delta;
        delta--;
        raw++;
      }
    }
    return value + (fromDisplay ? -delta : delta);
  }
}
