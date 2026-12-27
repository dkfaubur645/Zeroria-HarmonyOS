import { HtmlNode, SimpleHtml } from './SimpleHtml';

class Quanben5SearchResponse {
  content: string = '';
}

export class OnlineRuleAdapter {
  static selector(rule: string): string {
    let end = rule.length;
    const jsIndex = rule.indexOf('@js:');
    const javaIndex = rule.indexOf('@java:');
    if (jsIndex >= 0) {
      end = Math.min(end, jsIndex);
    }
    if (javaIndex >= 0) {
      end = Math.min(end, javaIndex);
    }
    return rule.substring(0, end).trim();
  }

  static buildSearchUrl(sourceId: string, rule: string, keyword: string): string {
    if (!rule.startsWith('@js:')) {
      return rule.replace('%s', encodeURIComponent(keyword));
    }
    if (sourceId !== 'quanben5') {
      throw new Error('暂不支持这个书源的动态搜索地址');
    }
    const alphabet = 'PXhw7UT1B0a9kQDKZsjIASmOezxYG4CHo5Jyfg2b8FLpEvRr3WtVnlqMidu6cN';
    const encoded = encodeURIComponent(keyword);
    let encrypted = '';
    for (let index = 0; index < encoded.length; index++) {
      const value = encoded.charAt(index);
      const alphabetIndex = alphabet.indexOf(value);
      const shifted = alphabetIndex < 0 ? value : alphabet.charAt((alphabetIndex + 3) % alphabet.length);
      encrypted += alphabet.charAt(Math.floor(Math.random() * alphabet.length));
      encrypted += shifted;
      encrypted += alphabet.charAt(Math.floor(Math.random() * alphabet.length));
    }
    return `https://quanben5.com/?c=book&a=search.json&callback=search&keywords=${encoded}&b=${encodeURIComponent(encrypted)}`;
  }

  static preprocessSearchHtml(sourceId: string, response: string): string {
    if (sourceId !== 'quanben5') {
      return response;
    }
    const match = /search\((\{[\s\S]*\})\)\s*;?/.exec(response);
    if (match === null) {
      return response;
    }
    try {
      const parsed = JSON.parse(match[1]) as Quanben5SearchResponse;
      return parsed.content.trim().length > 0 ? parsed.content : response;
    } catch (error) {
      return response;
    }
  }

  static chapterText(content: HtmlNode, rule: string): string {
    if (rule.indexOf('data-id') >= 0) {
      const blocks = SimpleHtml.select(content, 'dd[data-id]');
      if (blocks.length > 0) {
        blocks.sort((left: HtmlNode, right: HtmlNode): number => Number(left.attr('data-id')) - Number(right.attr('data-id')));
        return blocks.map((block: HtmlNode): string => block.text()).join('\n\n');
      }
    }
    const text = content.text();
    if (rule.indexOf('base64.decode') < 0 && text.indexOf('document.writeln') < 0) {
      return text;
    }
    const pattern = /document\.writeln\(qsbs\.bb\(['"]([^'"]+)['"]\)\);?/gi;
    let transformed = '';
    let start = 0;
    let match: RegExpExecArray | null = pattern.exec(text);
    while (match !== null) {
      transformed += text.substring(start, match.index);
      transformed += OnlineRuleAdapter.decodeBase64Utf8(match[1]);
      start = pattern.lastIndex;
      match = pattern.exec(text);
    }
    if (start === 0) {
      return text;
    }
    transformed += text.substring(start);
    return SimpleHtml.parse(transformed, content.baseUrl).text();
  }

  static prepareChapterContent(content: HtmlNode, rule: string): void {
    const fixed = rule.endsWith('@java:writelnBase64');
    if (!fixed && rule.indexOf('base64.decode') < 0) return;
    SimpleHtml.select(content, 'script').forEach((script: HtmlNode): void => {
      const pattern = fixed ? /\bwriteln\s*\([^'";\r\n]*['"]([A-Za-z0-9+/_=-]+)['"]/gi :
        /document\.writeln\(qsbs\.bb\(['"]([^'"]+)['"]\)\);?/gi;
      let replacement = '';
      let match = pattern.exec(script.textValue);
      while (match !== null) {
        const decoded = OnlineRuleAdapter.decodeBase64Utf8(match[1]);
        if (fixed && (!decoded || decoded === match[1] || decoded.includes('\ufffd'))) throw new Error('章节正文解码失败');
        replacement += decoded + (fixed ? '<br>' : '');
        match = pattern.exec(script.textValue);
      }
      if (replacement.length === 0 || script.parent === undefined) return;
      const parent = script.parent;
      const index = parent.children.indexOf(script);
      const wrapper = SimpleHtml.parse(`<div>${replacement}</div>`, script.baseUrl).children[0];
      wrapper.parent = parent;
      wrapper.tail = script.tail;
      parent.children.splice(index, 1, wrapper);
    });
  }

  static tocLinks(document: HtmlNode, list: string, selector: string, template: string, id: string): HtmlNode[] {
    if (!list) return SimpleHtml.select(document, OnlineRuleAdapter.selector(selector));
    const candidates = SimpleHtml.select(document, list);
    if (!candidates.length) return [];
    const longest = candidates.sort((a: HtmlNode, b: HtmlNode): number => b.children.length - a.children.length)[0];
    const css = SimpleHtml.select(document, 'style').map((s: HtmlNode): string => s.textValue).join('\n');
    const hidden = /li:nth-(last-)?child\(\s*(\d+)\s*\)\s*\{\s*display\s*:\s*none/gi;
    let beginning = 0;
    let end = 0;
    let match = hidden.exec(css);
    while (match) {
      if (match[1]) end = Math.max(end, Number(match[2]));
      else beginning = Math.max(beginning, Number(match[2]));
      match = hidden.exec(css);
    }
    const rows = longest.children.slice();
    rows.forEach((row: HtmlNode, i: number): void => {
      if (i < beginning || i >= rows.length - end) row.remove();
    });
    const inner = selector.startsWith(list) ? selector.substring(list.length).replace(/^\s*>\s*/, '') : selector;
    const links = SimpleHtml.select(longest, inner);
    const counts = new Map<string, number>();
    let highest = 0;
    for (const node of links) {
      const m = /\/book[_/](\d+)\//.exec(node.attr('href'));
      if (!m) continue;
      const count = 1 + (counts.get(m[1]) ?? 0);
      counts.set(m[1], count);
      if (count > highest) { highest = count; id = m[1]; }
    }
    if (template && /^\d+$/.test(id)) {
      const base = template.replace('%s', id);
      for (const node of links) {
        const m = /\bread_tz\s*\(\s*['"]?(\d+)['"]?\s*\)/.exec(node.attr('onclick'));
        if (m) node.attributes.set('href', base + m[1] + '.html');
      }
    }
    return links;
  }

  static sameChapter(first: string, candidate: string): boolean {
    const base = first.split(/[?#]/)[0].replace(/^https?:\/\/[^/]+/i, '').replace(/(?:\.html?|\/)$/i, '');
    const path = candidate.split(/[?#]/)[0].replace(/^https?:\/\/[^/]+/i, '').replace(/(?:\.html?|\/)$/i, '');
    if (!base || !path.startsWith(base)) return false;
    const tail = path.substring(base.length);
    return tail === '' ? /[?&](?:page|p)=\d+(?:&|$)/.test(candidate) : /^[-_/]\d+$/.test(tail);
  }

  static nextScript(document: HtmlNode, rule: string): string {
    if (rule === 'keyboardRight') {
      const scripts = SimpleHtml.select(document, 'script').map((s: HtmlNode): string => s.textValue).join('\n');
      const key = /\bkey\s*={2,3}\s*39\s*\)\s*\{?\s*(?:window\.)?location(?:\.href)?\s*=\s*([\w$]+)/.exec(scripts);
      if (!key) return '';
      const value = /(?:^|[\s,;])([\w$]+)\s*=\s*['"]([^'"]+_\d+\.html)['"]/g;
      let m = value.exec(scripts);
      while (m) {
        if (m[1] === key[1]) return m[2];
        m = value.exec(scripts);
      }
      return '';
    }
    if (!rule) return '';
    const scripts = SimpleHtml.select(document, rule.split('@js:')[0]);
    const next = scripts.length ? /nextpage\s*=\s*[\\]?['"]([^'"]+)['"]/i.exec(scripts[0].text()) : null;
    return next ? next[1] : '';
  }

  static applyTocTransform(document: HtmlNode, sourceId: string): void {
    if (sourceId !== 'wxsy') {
      return;
    }
    const htmlText = document.text();
    const hiddenFromStart = OnlineRuleAdapter.countMatches(htmlText,
      /\.section-list\.ycxsid\s*>\s*li:nth-child\(\d+\)\s*\{\s*display\s*:\s*none/gi);
    const hiddenFromEnd = OnlineRuleAdapter.countMatches(htmlText,
      /\.section-list\.ycxsid\s*>\s*li:nth-last-child\(\d+\)\s*\{\s*display\s*:\s*none/gi);
    SimpleHtml.select(document, 'ul.section-list.ycxsid').forEach((list: HtmlNode): void => {
      let items = list.children.filter((item: HtmlNode): boolean => item.tag === 'li');
      for (let index = 0; index < hiddenFromStart && items.length > 0; index++) {
        items[0].remove();
        items = list.children.filter((item: HtmlNode): boolean => item.tag === 'li');
      }
      for (let index = 0; index < hiddenFromEnd && items.length > 0; index++) {
        items[items.length - 1].remove();
        items = list.children.filter((item: HtmlNode): boolean => item.tag === 'li');
      }
    });
  }

  static decodeBase64Utf8(encoded: string): string {
    try {
      const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
      const clean = encoded.replace(/\s+/g, '').replace(/-/g, '+').replace(/_/g, '/');
      const output = new Array<number>();
      for (let index = 0; index < clean.length; index += 4) {
        const first = alphabet.indexOf(clean.charAt(index));
        const second = alphabet.indexOf(clean.charAt(index + 1));
        const thirdCharacter = clean.charAt(index + 2);
        const fourthCharacter = clean.charAt(index + 3);
        const third = thirdCharacter === '=' || thirdCharacter.length === 0 ? 0 : alphabet.indexOf(thirdCharacter);
        const fourth = fourthCharacter === '=' || fourthCharacter.length === 0 ? 0 : alphabet.indexOf(fourthCharacter);
        if (first < 0 || second < 0 || third < 0 || fourth < 0) {
          return encoded;
        }
        output.push((first << 2) | (second >> 4));
        if (thirdCharacter !== '=' && thirdCharacter.length > 0) {
          output.push(((second & 15) << 4) | (third >> 2));
        }
        if (fourthCharacter !== '=' && fourthCharacter.length > 0) {
          output.push(((third & 3) << 6) | fourth);
        }
      }
      const bytes = new Uint8Array(output.length);
      for (let index = 0; index < output.length; index++) {
        bytes[index] = output[index];
      }
      return OnlineRuleAdapter.decodeUtf8(bytes);
    } catch (error) {
      return encoded;
    }
  }

  private static decodeUtf8(bytes: Uint8Array): string {
    let output = '';
    for (let index = 0; index < bytes.length;) {
      const first = bytes[index++];
      if (first < 0x80) {
        output += String.fromCharCode(first);
        continue;
      }
      if ((first & 0xE0) === 0xC0 && index < bytes.length) {
        const codePoint = ((first & 0x1F) << 6) | (bytes[index++] & 0x3F);
        output += String.fromCharCode(codePoint);
        continue;
      }
      if ((first & 0xF0) === 0xE0 && index + 1 < bytes.length) {
        const codePoint = ((first & 0x0F) << 12) | ((bytes[index++] & 0x3F) << 6) | (bytes[index++] & 0x3F);
        output += String.fromCharCode(codePoint);
        continue;
      }
      if ((first & 0xF8) === 0xF0 && index + 2 < bytes.length) {
        const codePoint = ((first & 0x07) << 18) | ((bytes[index++] & 0x3F) << 12) |
          ((bytes[index++] & 0x3F) << 6) | (bytes[index++] & 0x3F);
        const adjusted = codePoint - 0x10000;
        output += String.fromCharCode(0xD800 + (adjusted >> 10), 0xDC00 + (adjusted & 0x3FF));
        continue;
      }
      output += '\uFFFD';
    }
    return output;
  }

  private static countMatches(value: string, pattern: RegExp): number {
    const matches = value.match(pattern);
    return matches === null ? 0 : matches.length;
  }
}
