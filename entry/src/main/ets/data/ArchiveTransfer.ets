import { rcp } from '@kit.RemoteCommunicationKit';
import { fileIo as fs, hash } from '@kit.CoreFileKit';
import { ComicArchive } from '../parser/ComicArchive';

// Only for immutable, digest-addressed book payloads. DAV metadata keeps its
// much smaller independent response, replay and annotation budgets.
export class ArchiveTransfer {
  static readonly LIMIT: number = 256 * 1024 * 1024;
  private session?: rcp.Session;
  private cancelled: boolean = false;

  cancel(): void {
    this.cancelled = true;
    try { this.session?.cancel(); } catch (_) {}
  }

  check(): void {
    if (this.cancelled) throw new Error('传输已取消');
  }

  static async verify(file:string, expected:string): Promise<void> {
    const info = fs.lstatSync(file);
    if (!info.isFile() || info.isSymbolicLink() || !info.size || info.size > ArchiveTransfer.LIMIT) {
      throw new Error('书籍文件无效或超过 256 MiB');
    }
    if (!/^[a-f0-9]{64}$/.test(expected) || (await hash.hash(file,'sha256')).toLowerCase() !== expected) {
      throw new Error('正文回读摘要不一致，已停止同步并保留原件');
    }
  }

  async transfer(url:string, auth:string, file:string, write:boolean): Promise<number> {
    this.check();
    const client = rcp.createSession();
    this.session = client;
    let out: fs.File | undefined = undefined;
    let received = 0;
    let trouble = '';
    try {
      const headers: rcp.RequestHeaders = { 'Authorization':auth, 'Accept-Encoding':'identity',
        'Content-Type':'application/octet-stream', 'User-Agent':'Zeroria-HarmonyOS' };
      if (write) headers['If-None-Match'] = '*';
      const req = new rcp.Request(url,write ? 'PUT' : 'GET',headers);
      req.configuration = { transfer: {autoRedirect:false,timeout:{connectMs:20000,transferMs:600000,inactivityMs:45000}} };
      if (write) req.content = new rcp.UploadFromFile(file);
      else {
        ComicArchive.space(file.substring(0,file.lastIndexOf('/')),1024*1024);
        out = fs.openSync(file,fs.OpenMode.WRITE_ONLY|fs.OpenMode.CREATE|fs.OpenMode.TRUNC);
      }
      let allowance = 0;
      req.destination = (chunk: ArrayBuffer): void => {
        if (trouble || this.cancelled) return;
        received += chunk.byteLength;
        if (received > (write ? 1024*1024 : ArchiveTransfer.LIMIT)) trouble = '服务器返回的文件过大';
        if (!write && out && !trouble) {
          try {
            if (received > allowance) {
              ComicArchive.space(file.substring(0,file.lastIndexOf('/')),chunk.byteLength + 8 * 1024 * 1024);
              allowance = received + 8 * 1024 * 1024;
            }
            if (fs.writeSync(out.fd,chunk) !== chunk.byteLength) trouble = '文件写入不完整';
          } catch (_) { trouble = '空间不足或文件写入失败'; }
        }
        if (trouble) { try { client.cancel(); } catch (_) {} }
      };
      const reply = await client.fetch(req);
      this.check();
      if (trouble) throw new Error(trouble);
      if (out) fs.fsyncSync(out.fd);
      return reply.statusCode;
    } catch (_) {
      this.check();
      throw new Error(trouble || '书籍传输失败，请检查连接和剩余空间');
    } finally {
      this.session = undefined;
      try { client.close(); } finally { if (out) fs.closeSync(out); }
    }
  }
}
