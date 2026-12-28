import { UIContext } from '@kit.ArkUI';
import { InkTheme } from '../data/InkTheme';

type InkAlert = AlertDialogParamWithConfirm | AlertDialogParamWithButtons | AlertDialogParamWithOptions;

// Use the system dialog for focus, Back and scrolling long notices. Preserve
// existing cancel callbacks, default button roles and explicit warning colours.
export class InkDialog {
  private static button(item?: AlertDialogButtonBaseOptions): void {
    if (!item || item.fontColor !== undefined || item.backgroundColor !== undefined) return;
    const label = typeof item.value === 'string' ? item.value : '';
    if (/^(取消|返回|暂不|先不|关闭|稍后)/.test(label)) {
      item.fontColor = $r('app.color.ui_text_secondary');
    } else if (/删除|清空|清除|重置|解散|移除|移出|断开|覆盖|放弃|退出登录|取消任务/.test(label)) {
      item.fontColor = $r('app.color.ui_text_error');
    } else {
      item.fontColor = InkTheme.accent(AppStorage.get<number>('readerTint') ?? 0);
    }
  }

  static show(context: UIContext, options: InkAlert): void {
    options.cornerRadius = 24;
    options.alignment = DialogAlignment.Center;
    options.backgroundColor = $r('app.color.ui_surface');
    options.backgroundBlurStyle = BlurStyle.NONE;
    options.transition = TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x:0.965, y:0.965 })).animation({duration:190,curve:Curve.EaseOut}),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x:0.98, y:0.98 })).animation({duration:140,curve:Curve.EaseIn}));
    InkDialog.button((options as AlertDialogParamWithConfirm).confirm);
    const pair = options as AlertDialogParamWithButtons;
    InkDialog.button(pair.primaryButton);
    InkDialog.button(pair.secondaryButton);
    const choices = options as AlertDialogParamWithOptions;
    if (choices.buttons) {
      choices.buttons.forEach((button:AlertDialogButtonOptions) => InkDialog.button(button));
      if (choices.buttons.length >= 3) choices.buttonDirection = DialogButtonDirection.VERTICAL;
    }
    context.showAlertDialog(options);
  }
}
