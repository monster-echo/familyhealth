import { describe, it, expect } from '@ohos/hypium';
import { Formatters } from '../../../main/ets/common/Formatters';
import { IndicatorDictionary } from '../../../main/ets/services/IndicatorDictionary';
import { ReportParser } from '../../../main/ets/services/ReportParser';

export default function familyHealthTest() {
  describe('FamilyHealthUnit', () => {
    it('formatsLabelsAndUnits', 0, () => {
      expect(Formatters.relation('SELF')).assertEqual('本人');
      expect(Formatters.vitalUnit('BLOOD_PRESSURE')).assertEqual('mmHg');
      expect(Formatters.percent(0.5)).assertEqual('50%');
      expect(Formatters.doseStatus('TAKEN')).assertEqual('已服');
    });

    it('classifiesIndicatorFlags', 0, () => {
      expect(IndicatorDictionary.flagOf(6.8, 3.9, 6.1, true)).assertEqual('HIGH');
      expect(IndicatorDictionary.flagOf(3.0, 3.9, 6.1, true)).assertEqual('LOW');
      expect(IndicatorDictionary.flagOf(5.0, 3.9, 6.1, true)).assertEqual('NORMAL');
      expect(IndicatorDictionary.flagOf(0, 3.9, 6.1, false)).assertEqual('UNKNOWN');
    });

    it('looksUpIndicatorDictionary', 0, () => {
      expect(IndicatorDictionary.lookup('空腹血糖') !== null).assertTrue();
      expect(IndicatorDictionary.byCode('GLU_FASTING') !== null).assertTrue();
    });

    it('parsesDemoReport', 0, () => {
      const raw = ReportParser.demoRawText(0);
      const draft = ReportParser.parse(raw, null);
      expect(draft.indicators.length > 0).assertTrue();
      expect(draft.hospitalName.length > 0).assertTrue();
      expect(draft.rawText.length > 0).assertTrue();
    });
  });
}

export function familyHealthIntegrationTest() {
  describe('FamilyHealthIntegration', () => {
    it('parsesReportAndFlagsIndicator', 0, () => {
      const draft = ReportParser.parse(ReportParser.demoRawText(0), null);
      const flag = IndicatorDictionary.flagOf(6.8, 3.9, 6.1, true);
      expect(draft.indicators.length > 0).assertTrue();
      expect(flag).assertEqual('HIGH');
      expect(Formatters.flagArrow(flag)).assertEqual('↑');
    });
  });
}
