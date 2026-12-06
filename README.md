# 黑白影视

自用的短剧/影视客户端构建，基于 [小果影视（guoapp）](https://github.com/Xanerix/guoapp) 改造，遵循 GPL-3.0。

- **内置站源**：红果、黄果视频、黄果 AI、剧果（模块代码来自 [guoapp-modules](https://github.com/guoapp-modules) 与官方安装包内的红果模块，各自保留原许可证，其中红果为 GPL-3.0-only）
- **包名**：`app.heibai.duanju`（不会覆盖官方版，可与官方版共存）
- **构建**：GitHub Actions 出 Android（arm64-v8a / armeabi-v7a / x86_64）与 Windows 包

## 说明

本项目只做界面与运行时的定制，**不提供、不存储、不分发任何音视频内容**；所有内容均来自第三方站点，使用责任由使用者自负。

原项目改编自 [fish2018](https://github.com/fish2018) 的源码，界面与运行时归原作者所有，本项目按 GPL-3.0 开源。

## 与官方版的差别

| 项 | 官方版 | 本构建 |
| --- | --- | --- |
| 名称 / 图标 | 小果影视 | 黑白影视 |
| 包名 | com.guoapp.app | app.heibai.duanju |
| 内置站源 | 红果 | 黄果视频 / 黄果 AI / 剧果 |
| 签名 | 官方证书 | 本项目自有证书 |
