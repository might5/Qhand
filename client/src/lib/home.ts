// 首页自己的本机偏好：每栏放几列、两栏各自折叠了没有（见 lib/prefs，桌面版写盘、网页版写 localStorage）。
//
// 和「连接默认」那类偏好分开：这些是「这台电脑上怎么摆首页」的选择，和对方无关，也不跟着会话走。
import { readPref, writePref } from "./prefs";

/** 每栏显示几列（1~4）：窗口放不下时只降渲染列数，不改这里选的值（拉宽就恢复） */
export type HomeCols = 1 | 2 | 3 | 4;

export const HOME_COLS: HomeCols[] = [1, 2, 3, 4];

const COLS_KEY = "home.cols";

export function readCols(): HomeCols {
  const v = Number(readPref(COLS_KEY));
  return v === 1 || v === 2 || v === 3 || v === 4 ? v : 2;
}

export function writeCols(v: HomeCols) {
  writePref(COLS_KEY, String(v));
}

/** 首页的两栏：远程（我的设备）/ 附近（同一局域网） */
export type HomeSection = "remote" | "near";

const foldKey = (s: HomeSection) => `home.fold.${s}`;

/** 这一栏折叠着没有（默认展开） */
export function readFold(s: HomeSection): boolean {
  return readPref(foldKey(s)) === "1";
}

export function writeFold(s: HomeSection, v: boolean) {
  writePref(foldKey(s), v ? "1" : null);
}
