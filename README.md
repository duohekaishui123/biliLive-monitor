<div align="center">
  <img src="./assets/icon.png" width="76" height="76" alt="biliLive-monitor" />
  <h1>biliLive-monitor</h1>
  <p>面向 <a href="https://github.com/renmu123/biliLive-tools">biliLive-tools</a> 的纯白极简移动端客户端（Android / iOS）</p>
  <p>
    <a href="https://github.com/2211739979/biliLive-monitor/releases/latest"><img src="https://img.shields.io/github/v/release/2211739979/biliLive-monitor?color=2563eb&label=Release" alt="Release" /></a>
    <a href="https://github.com/2211739979/biliLive-monitor/releases"><img src="https://img.shields.io/github/downloads/2211739979/biliLive-monitor/total?color=0d9f6e&label=Downloads" alt="Downloads" /></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-64748b" alt="MIT License" /></a>
  </p>
  <p>
    <a href="#界面预览">界面预览</a> ·
    <a href="#主要特性">主要特性</a> ·
    <a href="#安装与连接">安装与连接</a> ·
    <a href="#本地构建">本地构建</a> ·
    <a href="./CHANGELOG.md">更新日志</a>
  </p>
</div>

将部署在电脑、NAS 或服务器上的 `biliLive-tools` 装进手机——随时查看录制状态、直连看播与实时弹幕、管理转码与投稿队列。所有地址与凭据仅保存在手机本地，无任何第三方中转或数据追踪。

## 界面预览

![核心界面预览](./docs/screenshots/showcase-main.png)

![看播与多主题预览](./docs/screenshots/showcase-details.png)

## 主要特性

**监看与控录**
- 首页自适应 2×3 监控墙，开播自动置顶，开播展示实时画面封面、未播展示柔光主播头像。
- 录制页默认「左实右虚」渐隐长条，支持右上角一键切换 2 列宫格；支持跳过本场、停止或恢复录制与单房间独立配置。

**看播与回放**
- 直连服务端代理流实时看播，通过原生 SSE 长连接接收弹幕并支持筛选醒目留言。
- 支持自适应横竖屏沉浸全屏、省流纯音频后台听播、往期录播倍速拖动与安卓系统画中画悬浮小窗（PiP）。

**队列与运维**
- 实时跟踪转码、弹幕压制与 B站分 P 投稿进度，支持异常断点重试、一键清理缓存及投稿完成后直达稿件。
- 自动监测磁盘剩余空间、异常任务与账号有效期；支持 B站客户端本机续期（附扫码兜底）与斗鱼扫码绑定刷新。

**移动端体验**
- 支持同 Wi-Fi 下自动发现局域网服务端，以及通过系统分享或复制链接快速添加直播间。
- 内置云雾 / 暖杏 / 薄荷三套纯浅色主题，支持主播开播提醒、应用内自动检测更新与一键覆盖安装。

## 安装与连接

1. **下载安装**：前往 [Releases](https://github.com/2211739979/biliLive-monitor/releases/latest)
   - **Android**：下载 `biliLive-monitor-v*-arm64.apk` 直接安装，后续在应用内即可自动提示并覆盖更新。
   - **iOS**：下载 `biliLive-monitor-v*-ios-unsigned.ipa`，使用 AltStore、TrollStore 或 Sideloadly 自签安装。
2. **连接服务端**：填写 `biliLive-tools` 后端地址（默认端口为 `18010`，不是 `3000` 网页端端口）与访问密码（网页版登录密码 / Docker 环境变量 `BILILIVE_TOOLS_PASSKEY`）。

## 本地构建

环境要求：Flutter 3.x（Dart `>= 3.10`）。

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

## 致谢与协议

服务端录制、压制、弹幕与投稿能力由 [renmu123/biliLive-tools](https://github.com/renmu123/biliLive-tools) 提供，本项目以 [MIT License](./LICENSE) 开源。
