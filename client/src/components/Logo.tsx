// 与应用图标同一张图：`client/public/logo.png`（由深色图标去背景后的透明底彩环缩到 256×256，
// 构图收紧到 84%，透明底，深浅背景上都直接可见，所以标题栏和「关于」共用同一份）。
// 这里特意不再内联手绘 SVG：旧的那份是蓝紫渐变光标，换图标后它没跟着换，
// 标题栏左上角和设置里的「关于」就一直显示老图。换图标时只需重出 logo.png。
export function Logo({ size = 28 }: { size?: number }) {
  return (
    <img
      src="/logo.png"
      width={size}
      height={size}
      alt=""
      aria-hidden
      draggable={false}
      style={{ display: "block", flexShrink: 0 }}
    />
  );
}
