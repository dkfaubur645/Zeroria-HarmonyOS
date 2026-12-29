import { cryptoFramework } from '@kit.CryptoArchitectureKit';

// Check the installed services independently. Digest support is also needed on
// devices that do not offer RSA. The SDK namespace is not an ArkTS object, so
// this TypeScript boundary checks its optional runtime exports before use.
interface DigestService {
  createMd(algorithm: string): cryptoFramework.Md;
}

interface KeyReader {
  convertKeySync(pub: cryptoFramework.DataBlob, priv: null): { readonly pubKey?: cryptoFramework.PubKey };
}

interface SignatureService {
  createAsyKeyGenerator(algorithm: string): KeyReader;
  createVerify(algorithm: string): cryptoFramework.Verify;
}

export class CryptoServices {
  static digest(): DigestService | undefined {
    if (!canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) return undefined;
    const service: DigestService | undefined = cryptoFramework;
    return typeof service?.createMd === 'function' ? service : undefined;
  }

  static signature(): SignatureService | undefined {
    if (!canIUse('SystemCapability.Security.CryptoFramework.Key.AsymKey') ||
      !canIUse('SystemCapability.Security.CryptoFramework.Signature')) return undefined;
    const service: SignatureService | undefined = cryptoFramework;
    if (typeof service?.createAsyKeyGenerator !== 'function' || typeof service.createVerify !== 'function') return undefined;
    return service;
  }
}
