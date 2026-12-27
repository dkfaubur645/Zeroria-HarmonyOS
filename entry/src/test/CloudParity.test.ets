import { describe, it, expect } from '@ohos/hypium';
import { CloudContent, CloudData, CloudDevice, CloudEvent, CloudLedger, CloudProgress } from '../main/ets/data/CloudLedger';
import { CloudMerge } from '../main/ets/data/CloudMerge';
import { ChapterRecord } from '../main/ets/model/Models';
import { TextAnchors } from '../main/ets/data/TextAnchors';

function event(seq: number,kind: string,target: string): CloudEvent {
  const e = new CloudEvent();
  e.id = '22222222-2222-4222-8222-' + seq.toString().padStart(12,'0');
  e.kind = kind;
  e.time = 1000 + seq;
  e.seq = seq;
  e.device = 'deviceA';
  e.target = target;
  return e;
}

function initial(): CloudEvent {
  const start = event(2,'book','bookA');
  start.data.title = '同名书';
  start.data.content = new CloudContent();
  start.data.content.syncId = 'bookA';
  start.data.progress = new CloudProgress();
  return start;
}

export default function cloudParityTest() {
  describe('cloudParity', () => {
    it('privateSettingsCannotBeEnabledFromAnotherDevice',0,() => {
      const e = event(1,'device','deviceB');
      const fields: Record<string,boolean> = {'profile':true,'statistics':true,'newBooks':true,'pin':true};
      e.data.options = fields;
      const d = CloudLedger.replay([e]).devices.get('deviceB')!;
      expect(d.options['profile']).assertFalse();
      expect(d.options['statistics']).assertFalse();
      expect(d.options['newBooks']).assertFalse();
      expect(d.options['pin']).assertTrue();
    });
    it('archiveTransfersNeedSeparateConsent',0,() => {
      const d = new CloudDevice();
      const data = new CloudData();
      data.comic = true;
      data.archive = true;
      expect(d.fields('bookA',data).includes('content')).assertFalse();
      const perBook: Record<string,boolean> = {'archives':true,'notes':false};
      d.overrides.set('bookA',perBook);
      expect(d.fields('bookA',data).includes('content')).assertTrue();
      expect(d.fields('bookA',data).includes('notes')).assertFalse();
      expect(d.fields('bookB',data).includes('content')).assertFalse();
    });
    it('oldRestoreCannotUndoNewerTrash',0,() => {
      const chosen = event(3,'select','deviceB');
      chosen.data.on = true;
      chosen.data.ids = ['bookA'];
      const first = event(4,'trash','bookA');
      const second = event(5,'trash','bookA');
      const undo = event(6,'restore','bookA');
      undo.data.trashId = first.id;
      const stale = event(7,'book','bookA');
      stale.data.title = '旧编辑';
      const history = CloudLedger.replay([stale,second,undo,first,chosen,initial(),chosen]);
      expect(history.events.length).assertEqual(6);
      expect(history.devices.get('deviceB')!.selected.size).assertEqual(0);
      const b = history.books.get('bookA')!;
      expect(b.data.title).assertEqual('同名书');
      expect(b.trash!.id).assertEqual(second.id);
      expect(b.restorable(second.time + 29 * 86400000)).assertTrue();
      expect(b.restorable(second.time + 30 * 86400000)).assertFalse();
    });
    it('concurrentPositionRequiresAllParentsToResolve',0,() => {
      const a = initial();
      const b = event(3,'book','bookA');
      b.data.progress = new CloudProgress();
      b.data.progress.currentPageIndex = 12;
      const ledger = CloudLedger.replay([b,a]);
      expect(ledger.books.get('bookA')!.conflict()).assertTrue();
      const finalEvent = event(4,'book','bookA');
      finalEvent.parents = [a.id,b.id];
      finalEvent.data.progress = b.data.progress;
      expect(CloudLedger.replay([finalEvent,b,a]).books.get('bookA')!.heads.length).assertEqual(1);
      const p = new CloudProgress();
      p.currentPageStartOffset = 29;
      b.data.progress.currentPageStartOffset = 29;
      expect(CloudMerge.samePosition(p,b.data.progress)).assertTrue();
    });
    it('displayOffsetsRespectUTF16Boundaries',0,() => {
      const c = new ChapterRecord('第一章','0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz');
      const p = TextAnchors.capture(c,24);
      expect(p.offset).assertEqual(29);
      expect(TextAnchors.locate(c,p)).assertEqual(24);
      expect(TextAnchors.capture(new ChapterRecord('','😀A'),1).bodyOffset).assertEqual(0);
    });
  });
}
