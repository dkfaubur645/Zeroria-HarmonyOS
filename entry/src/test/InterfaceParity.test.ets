import { describe, it, expect } from '@ohos/hypium';
import { BookRecord, ComicOptions } from '../main/ets/model/Models';
import { HarmonyReleases } from '../main/ets/data/HarmonyReleases';
import { ComicDisplay } from '../main/ets/data/ComicDisplay';
import { ShelfService } from '../main/ets/data/ShelfService';
import { FeatureGuide } from '../main/ets/data/FeatureGuide';

export default function interfaceParityTest() {
  describe('interfaceParity', () => {
    it('comparesHarmonyPatchNumbersNotStrings',0,() => {
      expect(HarmonyReleases.compare('1.3.10','v1.3.9')).assertEqual(1);
      expect(HarmonyReleases.compare('v1.3.0','1.3.0')).assertEqual(0);
      expect(HarmonyReleases.compare('v1.3.23','1.4.0')).assertEqual(-1);
    });
    it('keepsReaderGuideSeparateFromUpdateItems',0,() => {
      const keys = new Set<string>();
      let reader = 0;
      for (const item of FeatureGuide.ITEMS) {
        expect(FeatureGuide.owns(item.id)).assertTrue();
        if (item.topic === 'comic') reader++;
        keys.add(item.id);
      }
      expect(reader).assertEqual(3);
      expect(keys.size).assertEqual(FeatureGuide.ITEMS.length);
      expect(FeatureGuide.owns('MENU')).assertFalse();
    });
    it('countsPagesAndTextChaptersIndependently',0,() => {
      const book = new BookRecord();
      book.fileType = 'EPUB';
      book.totalChapters = 3;
      book.currentChapterIndex = 2;
      expect(ShelfService.countLabel(book)).assertEqual('3章');
      book.fileType = 'CBZ';
      expect(ShelfService.comicProgress(book)).assertEqual('第 3 / 3 页');
      book.finishedAt = 1;
      expect(ShelfService.comicProgress(book)).assertEqual('已读完 · 3 页');
    });
    it('returnsToTheSameSpreadWithOddPageCount',0,() => {
      for (const rtl of [true,false]) {
        for (let p = 0; p < 9; p++) {
          const ordinal = ComicDisplay.index(p,9,true,rtl);
          expect(ComicDisplay.page(ordinal,9,true,rtl)).assertEqual(p-p%2);
        }
      }
    });
    it('keepsOldLayoutsWhileNormalizingUnsupportedComicPreferences',0,() => {
      const old = new ComicOptions();
      old.brightness = 0;
      old.mode = 99;
      old.quality = 9;
      const normalized = ComicDisplay.options(old,1);
      expect(normalized.mode).assertEqual(1);
      expect(normalized.brightness).assertEqual(20);
      expect(normalized.quality).assertEqual(1);
      expect(old.mode).assertEqual(99);
    });
  });
}
