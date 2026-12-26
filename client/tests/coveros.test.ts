// 封面按对方的系统版本选图：安卓要认得出大版本，其余系统只看家族
import assert from "node:assert/strict";
import { test } from "node:test";
import { androidPaperVersion, androidVersion, osFamily } from "../src/lib/coveros.ts";

test("安卓被控端报的 os 认得出大版本", () => {
  assert.equal(androidVersion("Android 14"), 14);
  assert.equal(androidVersion("Android 12"), 12);
  assert.equal(androidVersion("Android 15.0"), 15);
  assert.equal(androidVersion("Android 13 (API 33)"), 13);
  assert.equal(androidVersion("android-12"), 12);
  assert.equal(androidVersion("Android"), null, "只有系统名、没有版本号");
  assert.equal(androidVersion(""), null);
});

test("安卓封面图分档：12/13/14/15，15 及以后归 15，12 以前走渐变", () => {
  assert.equal(androidPaperVersion("Android 12"), 12);
  assert.equal(androidPaperVersion("Android 13"), 13);
  assert.equal(androidPaperVersion("Android 14"), 14);
  assert.equal(androidPaperVersion("Android 15"), 15);
  assert.equal(androidPaperVersion("Android 16"), 15, "新版本沿用最近一档");
  assert.equal(androidPaperVersion("Android 11"), null, "12 以前没有对应图，走渐变");
  assert.equal(androidPaperVersion("Android"), null);
});

test("非安卓不参与版本分档", () => {
  assert.equal(androidPaperVersion("macOS 15.3.1"), null);
  assert.equal(androidPaperVersion("Windows 11 Pro"), null);
  assert.equal(androidPaperVersion("Ubuntu 24.04.1 LTS"), null);
});

test("家族判定保持原样", () => {
  assert.equal(osFamily("Android 14"), "android");
  assert.equal(osFamily("iOS 18.1"), "ios");
  assert.equal(osFamily("iPadOS 18"), "ios");
  assert.equal(osFamily("macOS 15.3.1"), "mac");
  assert.equal(osFamily("Windows 11 Pro"), "win");
  assert.equal(osFamily("Ubuntu 24.04.1 LTS"), "linux");
  assert.equal(osFamily(""), "unknown");
});
