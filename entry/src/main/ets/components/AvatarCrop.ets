import { image } from '@kit.ImageKit';
import { AvatarFiles } from '../data/AvatarFiles';
import { common } from '@kit.AbilityKit';

@Component
export struct AvatarCrop {
  @Prop source: string = '';
  @Prop tint: ResourceColor = $r('app.color.ui_accent');
  @State private bitmap?: image.PixelMap = undefined;
  @State private zoom: number = 1;
  @State private ratio: number = 1;
  @State private dx: number = 0;
  @State private dy: number = 0;
  @State private frameSide: number = 216;
  @State private busy: boolean = false;
  @State private error: string = '';
  private startX: number = 0;
  private startY: number = 0;
  private initialZoom: number = 1;
  private visible: boolean = false;
  apply: (path: string) => void = () => {};

  aboutToAppear(): void {
    this.visible = true;
    AvatarFiles.preview(this.source).then(async (pix: image.PixelMap) => {
      const shape = (await pix.getImageInfo()).size;
      if (!this.visible) { await pix.release(); return; }
      this.ratio = shape.width / shape.height;
      this.bitmap = pix;
    }).catch(() => { this.error = '无法读取图片，请选择其他图片'; });
  }
  aboutToDisappear(): void {
    this.visible = false;
    this.bitmap?.release().catch(()=>{});
  }
  private adjustCrop(x: number,y: number): void {
    const w = (this.zoom * Math.max(1,this.ratio) - 1) / 2;
    const h = (this.zoom * Math.max(1,1/this.ratio) - 1) / 2;
    this.dx = Math.max(-w,Math.min(w,x));
    this.dy = Math.max(-h,Math.min(h,y));
  }
  private scaleTo(zoom: number): void {
    this.zoom = Math.max(1,Math.min(4,zoom));
    this.adjustCrop(this.dx,this.dy);
  }
  private async save(): Promise<void> {
    if (this.busy || !this.bitmap) return;
    this.busy = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const file = await AvatarFiles.crop(context,this.source,this.zoom,this.dx,this.dy);
      if (this.visible) this.apply(file);
    } catch (_) { this.error = '头像裁剪失败，请重试'; }
    finally { this.busy = false; }
  }
  build() {
    Column({space:12}) {
      if (this.bitmap) {
        Stack() {
          Image(this.bitmap).width(this.frameSide * Math.max(this.ratio,1) * this.zoom)
            .height(this.frameSide * Math.max(1/this.ratio,1) * this.zoom)
            .objectFit(ImageFit.Fill).translate({x:this.dx*this.frameSide,y:this.dy*this.frameSide})
        }.width(this.frameSide).height(this.frameSide).borderRadius(this.frameSide/2).clip(true)
          .gesture(GestureGroup(GestureMode.Exclusive,
            PinchGesture().onActionStart(()=>{this.initialZoom=this.zoom;})
              .onActionUpdate((e:GestureEvent)=>this.scaleTo(e.scale*this.initialZoom)),
            PanGesture().onActionStart(()=>{this.startX=this.dx;this.startY=this.dy;})
              .onActionUpdate((e:GestureEvent)=>this.adjustCrop(this.startX+e.offsetX/this.frameSide,this.startY+e.offsetY/this.frameSide))))
        Text('拖动调整位置，双指缩放').fontSize(14).fontColor($r('app.color.ui_text_secondary'))
        Slider({value:this.zoom,min:1,max:4,step:0.01}).width('100%').height(44).selectedColor(this.tint)
          .accessibilityText('头像缩放').onChange((n:number)=>this.scaleTo(n))
      }
      if (this.error) { Text(this.error).fontSize(14).fontColor($r('app.color.ui_text_error')) }
      Row({space:10}) {
        Button('重置',{type:ButtonType.Normal}).height(48).layoutWeight(1).borderRadius(14)
          .backgroundColor($r('app.color.ui_surface_button')).fontColor(this.tint)
          .onClick(()=>{this.scaleTo(1);this.adjustCrop(0,0);})
        Button(this.busy ? '处理中' : '保存头像',{type:ButtonType.Normal}).height(48).layoutWeight(1).borderRadius(14)
          .backgroundColor(this.tint).fontColor(Color.White).enabled(!!this.bitmap && !this.busy)
          .onClick(()=>this.save())
      }.width('100%')
    }.width('100%').onAreaChange((_,a:Area)=>{this.frameSide=Math.max(90,Math.min(216,Number(a.width)-12));})
  }
}
