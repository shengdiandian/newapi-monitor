# NewAPI 桌面悬浮条

macOS 原生悬浮小组件，实时显示 NewAPI 的 RPM 和 TPM。

## 功能

- 圆角悬浮条，显示 `RPM` 和 `TPM`
- 始终置顶，可跨桌面显示
- 按住悬浮条任意位置拖动，位置会自动记住
- 鼠标悬浮显示最近 60 秒的“用户使用排行”和“模型排行”，数值为完整 Token 数，悬浮期间每 5 秒刷新
- 排行只拉取最近 60 秒第一页 100 条日志，不翻页
- 每 2 秒请求一次 NewAPI 的 `/api/log/stat`
- 右键菜单：站点切换、站点管理、尺寸、样式、始终置顶、所有桌面显示、立即刷新、退出

## 安装包产物

- `dist/NewAPI-Monitor-macOS-universal.dmg`：macOS 通用版，支持 Apple Silicon（arm64）和 Intel（x86_64）
- `dist/NewAPI-Monitor-win-x64.zip`：Windows x64 免安装版，解压后运行 `NewAPI Monitor.exe`

Windows 版使用 Electron 实现同款悬浮条、右键菜单、多站点管理和悬浮排行功能。

## 配置

配置文件：`~/.config/newapi-widget/config.json`

多站点格式：

```json
{
  "sites": [
    {
      "id": "site-1",
      "name": "我的站点",
      "url": "https://你的NewAPI地址",
      "token": "管理员访问令牌"
    }
  ],
  "activeSiteId": "site-1",
  "style": "system",
  "size": "ultra",
  "alwaysOnTop": true,
  "showOnAllSpaces": true
}
```

也可以直接复用 Claude 插件保存的连接配置。

## 重新编译

macOS 通用 DMG：

```bash
bash build.sh
```

Windows 免安装包：

```bash
cd electron
npm install
npx electron-packager . "NewAPI Monitor" --platform=win32 --arch=x64 --electron-version=45.8.2 --out=../dist --overwrite --asar --prune=true --ignore='node_modules'
ditto -c -k --sequesterRsrc --keepParent "../dist/NewAPI Monitor-win32-x64" "../dist/NewAPI-Monitor-win-x64.zip"
```
