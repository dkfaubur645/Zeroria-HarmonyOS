import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { Regression } from '../../../main/ets/qa/Regression';
import { DataCodec } from '../../../main/ets/data/DataCodec';
import { LibraryStore } from '../../../main/ets/data/LibraryStore';
import { TextAnchors } from '../../../main/ets/data/TextAnchors';
import { ChapterRecord } from '../../../main/ets/model/Models';

export default function deviceTest() {
  describe('ZeroriaParity', () => {
    it('privateSampleOnly', 0, async () => {
      const ctx = abilityDelegatorRegistry.getAbilityDelegator().getAppContext() as common.UIAbilityContext;
      expect(LibraryStore.rootDir(ctx).includes('/qa_parity/')).assertTrue();
      Regression.start(ctx, { bundleName: 'com.wjnocal.novelreader', parameters: { parity: 'seed' } });
      await Regression.check(ctx);
      const s = LibraryStore.load(ctx);
      expect(s.books.length >= 5).assertTrue();
      expect(s.notes.some((n): boolean => n.noteText === '必须保留')).assertTrue();
    });
    it('referenceHashAndAnchor', 0, () => {
      const c = new ChapterRecord('第一章','0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz');
      const a = TextAnchors.encode('22222222-2222-4222-8222-222222222222',0,c,29);
      expect(a?.offset).assertEqual(24);
      expect(a?.bodyHash).assertEqual('d2c7887f76f1a6d0736a067d29ab730548f9d5c7663d3232b22c5a339468a064');
      expect(DataCodec.encode('🙂').length).assertEqual(4);
    });
    it('publicNetwork', 0, async () => {
      await Regression.probe();
    });
  });
}
