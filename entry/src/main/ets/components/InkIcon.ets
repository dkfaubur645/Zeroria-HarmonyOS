// Shared Android Ink.icon paths, drawn on the same 24-unit grid.
const paths: string[] = [
  'M4 3 V21 M9 3 V21 M14 4 L20 20 M3 6 H5 M8 17 H10 M15 8 L17 7',
  'M12 2 A10 10 0 1 0 12 22 A10 10 0 1 0 12 2 M16 8 L13 13 L8 16 L11 11 Z',
  'M3 3 H10 V10 H3 Z M14 3 H21 V10 H14 Z M3 14 H10 V21 H3 Z M14 14 H21 V21 H14 Z',
  'M4 20 V13 H7 V20 Z M11 20 V8 H14 V20 Z M18 20 V3 H21 V20 Z',
  'M12 3 A4.5 4.5 0 1 0 12 12 A4.5 4.5 0 1 0 12 3 M4 21 C4 12 20 12 20 21 Z',
  'M10 3 A7 7 0 1 0 10 17 A7 7 0 1 0 10 3 M15 15 L21 21',
  'M12 4 V20 M4 12 H20',
  'M3 12 H4 M11.5 12 H12.5 M20 12 H21',
  'M19 5 L5 19 M5 5 L19 19',
  'M20 10 A8 8 0 1 0 19 17 M20 4 V10 H14',
  'M15 5 L8 12 L15 19',
  'M6 3 H18 Q19 3 19 4 V21 L12 16 L5 21 V4 Q5 3 6 3 Z',
  'M20 10 A8 8 0 1 0 19 16 M20 4 V10 H14',
  'M3 7 H7 M11 7 H21 M3 17 H13 M17 17 H21 M7 7 A2 2 0 1 0 11 7 A2 2 0 1 0 7 7 M13 17 A2 2 0 1 0 17 17 A2 2 0 1 0 13 17',
  'M6 9 L12 15 L18 9',
  'M6 18 L18 6 M7 6 H18 V17',
  'M7 20V4L3 8M7 4L11 8M17 4V20L13 16M17 20L21 16',
  'M4 15V20H20V15M12 3V15L7 10M12 15L17 10',
  'M3 6H10L12 8H21V20H3Z',
  'M4 5H20V11H4ZM4 14H20V20H4ZM7 8H8M7 17H8',
  'M9 5L16 12L9 19',
  'M7 4L20 12L7 20Z',
  'M4 7H20M4 12H20M4 17H20',
  'M4 12L10 18L20 6',
  'M3 5V10H8 M3 10A9 9 0 1 1 5 18 M12 7V12L15 14',
  'M4 21V4H19L16 9L19 14H4',
  'M3 12H21 M12 2A10 10 0 1 0 12 22A10 10 0 1 0 12 2 M12 2C5 7 5 17 12 22C19 17 19 7 12 2',
  'M4 15V20H20V15 M12 15V3L7 8M12 3L17 8',
  'M3 6H21M9 6V3H15V6M5 6L6 21H18L19 6M10 10V17M14 10V17',
  'M4 4H20V20H4Z M4 16L10 10L15 15L17 13L20 16M15 8H16',
  'M5 3H19V21H5Z M9 8H15M9 12H15M9 16H12',
  'M4 16L16 4Q17 3 18 4L20 6Q21 7 20 8L8 20L3 21ZM14 6L18 10',
  'M9 3H18L17 9L20 14H6L10 9ZM13 14L9 22',
  'M9 5H19V15H9ZM5 9V19H15',
  'M4 5Q8 3 12 6Q16 3 20 5V20Q16 18 12 21Q8 18 4 20ZM12 6V21',
  'M6 6H20M16 2L20 6L16 10 M18 18H4M8 14L4 18L8 22'
];

@Component
export struct InkIcon {
  @Prop symbol: number = 0;
  @Prop side: number = 22;
  @Prop tint: ResourceColor = $r('app.color.ui_text_primary');

  build() {
    Shape() {
      Path().commands(paths[this.symbol] || paths[0]).fill(Color.Transparent)
        .stroke(this.tint).strokeWidth(this.symbol === 7 ? '3.2px' : '2.1px')
        .strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round)
    }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
    .width(this.side).height(this.side).hitTestBehavior(HitTestMode.None)
  }
}
