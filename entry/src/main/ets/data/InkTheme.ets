// Android Ink palette. Keep the saturated action fill separate from text on dark paper.
const accents: ResourceColor[] = [
  $r('app.color.ink_accent_0'),
  $r('app.color.ink_accent_1'),
  $r('app.color.ink_accent_2'),
  $r('app.color.ink_accent_3'),
  $r('app.color.ink_accent_4'),
  $r('app.color.ink_accent_5')
];
const softs: ResourceColor[] = [
  $r('app.color.ink_soft_0'),
  $r('app.color.ink_soft_1'),
  $r('app.color.ink_soft_2'),
  $r('app.color.ink_soft_3'),
  $r('app.color.ink_soft_4'),
  $r('app.color.ink_soft_5')
];
const fills: ResourceColor[] = [
  '#4B5E8E',
  '#4E5361',
  '#245FAE',
  '#7051AE',
  '#A03366',
  '#994928'
];
const panels: ResourceColor[] = [
  '#282D3E',
  '#292A31',
  '#1D2E47',
  '#322A47',
  '#402132',
  '#3E2721'
];

export class InkTheme {
  static accent(index: number): ResourceColor { return accents[index] ?? accents[0]; }
  static fill(index: number): ResourceColor { return fills[index] ?? fills[0]; }
  static panel(index: number): ResourceColor { return panels[index] ?? panels[0]; }
  static soft(index: number): ResourceColor { return softs[index] ?? softs[0]; }
}
