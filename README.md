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

## 配置

配置文件：`~/.config/newapi-widget/config.json`

```json
{
  "url": "https://你的NewAPI地址",
  "token": "管理员访问令牌"
}
```

也可以直接复用 Claude 插件保存的连接配置。

## 重新编译

```bash
bash build.sh
```

生成的应用位于 `~/Desktop/NewAPI Monitor.app`。
