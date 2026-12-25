// 与应用图标同一张图：`client/public/logo.png`（由 `assets/icon.png` 裁掉透明边后缩到 256×256 得到）。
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
