import { util } from '@kit.ArkTS';
import { CryptoServices } from './CryptoServices';

/** Strict byte boundaries shared by the source catalogue and WebDAV events. */
export class DataCodec {
  static encode(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  static equal(left: Uint8Array, right: Uint8Array): boolean {
    if (left.length !== right.length) return false;
    for (let i = 0; i < left.length; i++) if (left[i] !== right[i]) return false;
    return true;
  }

  static text(bytes: Uint8Array): string {
    const text = util.TextDecoder.create('utf-8').decodeToString(bytes);
    if (text.charCodeAt(0) === 0xfeff || !DataCodec.equal(bytes, DataCodec.encode(text))) throw new Error('UTF-8 编码异常');
    return text;
  }

  static hash(bytes: Uint8Array): string {
    const provider = CryptoServices.digest();
    if (provider) {
      try {
        const md = provider.createMd('SHA256');
        if (bytes.length) md.updateSync({ data: bytes });
        const digest = md.digestSync().data;
        if (digest.length !== 32) throw new Error('摘要长度异常');
        let hex = '';
        for (let i = 0; i < digest.length; i++) hex += digest[i].toString(16).padStart(2, '0');
        return hex;
      } catch (_) {
        throw new Error('无法计算 SHA-256 摘要，已停止校验');
      }
    }
    throw new Error('当前设备不支持摘要校验');
  }

  static digest(input: string): string {
    return DataCodec.hash(DataCodec.encode(input));
  }

  static json(bytes: Uint8Array, max: number, depth: number = 48): string {
    if (bytes.length === 0 || bytes.length > max) throw new Error('数据为空或超过大小限制');
    const text = DataCodec.text(bytes);
    // Scan string tokens first. JSON.parse alone would discard duplicate fields,
    // including duplicate names encoded using Unicode escapes.
    const stack: Set<string>[] = [];
    let inside = -1;
    for (let i = 0; i < text.length; i++) {
      const c = text.charAt(i);
      if (inside >= 0) {
        if (c === '\\') { i++; continue; }
        if (c !== '"') continue;
        let j = i + 1;
        while (j < text.length && /\s/.test(text.charAt(j))) j++;
        if (text.charAt(j) === ':') {
          const name = JSON.parse(text.slice(inside, i + 1)) as string;
          const level = stack[stack.length - 1];
          if (!level || level.has(name) || name === '__proto__') throw new Error('JSON 键名重复或无效');
          level.add(name);
        }
        inside = -1;
      } else if (c === '"') inside = i;
      else if (c === '{' || c === '[') {
        if (stack.length >= depth) throw new Error('JSON 嵌套过深');
        stack.push(new Set<string>());
      } else if (c === '}' || c === ']') stack.pop();
    }
    JSON.parse(text);
    return text;
  }

  static verifyIndex(pem: string, signature: string, bytes: Uint8Array): boolean {
    if (bytes.length === 0 || bytes.length > 131072 || signature.length > 4096) return false;
    try {
      const b64 = new util.Base64Helper();
      const der = b64.decodeSync(pem.replace(/-----[A-Z ]+-----|\s/g, ''));
      if (DataCodec.hash(der) !== '6fce7816d7dca46a05983a71086edc9d7a111a8933f33f11762966fae54ce99b') return false;
      const provider = CryptoServices.signature();
      if (provider) {
        const pair = provider.createAsyKeyGenerator('RSA3072').convertKeySync({ data: der }, null);
        if (!pair.pubKey) return false;
        const verifier = provider.createVerify('RSA3072|PKCS1|SHA256');
        verifier.initSync(pair.pubKey);
        return verifier.verifySync({ data: bytes }, { data: b64.decodeSync(signature.trim()) });
      }
      return false;
    } catch (_) { return false; }
  }
}
