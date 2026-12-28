// Time labels shared by the shelf, goals and chart.
export class ReadingDuration {
  static minutes(ms: number): string {
    if (ms > 0 && ms < 60000) return '<1';
    return String(Math.max(0, Math.floor(ms / 60000)));
  }

  static summary(ms: number): string {
    if (ms > 0 && ms < 60000) return '不足 1 分钟';
    if (ms < 3600000) return ReadingDuration.minutes(ms) + ' 分钟';
    return Math.floor(ms / 3600000) + ' 小时 ' + Math.floor(ms / 60000) % 60 + ' 分钟';
  }

  static chart(ms: number): string {
    return ms < 3600000 ? ReadingDuration.minutes(ms) + 'm' : Math.floor(ms / 3600000) + 'h';
  }

  static percent(ms: number, goal: number): number {
    return goal > 0 && ms > 0 ? Math.min(100, Math.floor(ms / (goal * 60000) * 100)) : 0;
  }
}
