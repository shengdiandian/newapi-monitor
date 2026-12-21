# NewAPI 桌面悬浮条

实时查看 NewAPI 最近一分钟的请求数（RPM）和 Token 数（TPM）。macOS 支持状态栏和悬浮窗，Windows 支持悬浮窗。

## macOS 显示模式

- 右键悬浮窗，选择「显示模式 → 状态栏显示」，顶部菜单栏会显示 `RPM 1,234 TPM 1,234,567,890`（示例）。
- 点击状态栏的数字，选择「显示模式 → 悬浮窗显示」即可切回。两种模式只显示一个，重启后保留上次选择。
- 两种模式均显示完整数字，不使用 K、M、B 缩写。鼠标悬停查看排行；状态栏出现 `!` 表示刷新失败，点击可查看原因。
- 如果文字被系统收进 `>>`：按住键盘 `⌘`（Command）拖动菜单栏中的 RPM/TPM 文字，把它移到靠近时钟的一侧，macOS 会记住位置；也可以在「系统设置 → 菜单栏 / 控制中心」里关闭不常用的图标腾出空间。菜单栏空间实在不够时，使用「悬浮窗显示」即可不受影响。

## 功能

- 圆角悬浮条，显示 `RPM` 和 `TPM`
- 始终置顶，可跨桌面显示
- 按住悬浮条任意位置拖动，位置会自动记住
- 鼠标悬浮显示最近 60 秒的“用户使用排行”和“模型排行”，数值为完整 Token 数，悬浮期间每 5 秒刷新
- 排行只拉取最近 60 秒第一页 100 条日志，不翻页
- 每 2 秒请求一次 NewAPI 的 `/api/log/stat`
- 右键菜单：站点切换、站点管理、尺寸、样式、始终置顶、所有桌面显示、立即刷新、退出
- macOS 站点管理：名称、地址、令牌均支持 `⌘V` 粘贴、`⌘A` 全选和中文右键菜单，名称与地址还支持 `⌘C` 复制、`⌘X` 剪切。

## 安装包产物

- `dist/NewAPI-Monitor-1.1.1-macOS-12.0-universal.dmg`：最低系统为 macOS 12.0，适用于 Intel 和 Apple 芯片。打开安装包，将 NewAPI Monitor 拖到 Applications（应用程序）后启动。脚本使用本地签名，未经 Apple 公证。
- `dist/NewAPI-Monitor-win-x64.zip`：Windows x64 免安装版，解压后运行 `NewAPI Monitor.exe`

Windows 版使用 Electron 实现同款悬浮条、右键菜单、多站点管理和悬浮排行功能。

## 配置

在「管理站点…」中填写站点名称、HTTPS 地址和管理员访问令牌。配置文件 `~/.config/newapi-widget/config.json` 含明文令牌，请勿上传到仓库或贴到问题反馈中。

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

macOS 版在没有可用配置时，会尝试从本机的 `newapi-admin` 插件导入已有站点和令牌，并保存到上述文件。

## 开源许可

使用 [MIT 许可证](LICENSE)，允许使用、修改和商业分发，分发时请保留版权与许可声明。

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
