# Fluenca Reader

Fluenca Reader 是从 Fluenca 主应用拆分出来的独立 Flutter 电子书阅读器。项目不依赖 `fluenca` 或 `fluenca_db`，可以单独构建和运行。

## 功能

- 从设备多选导入 EPUB、PDF、MOBI 文件
- 独立书架与应用内文件存储，按隔板陈列封面，显示格式和阅读进度
- EPUB 元数据、章节顺序和目录解析
- EPUB 3 navigation document 与 EPUB 2 NCX 目录支持
- EPUB 后台 isolate 解析及压缩包资源限制
- EPUB 图片（PNG、JPEG、GIF、WebP、BMP）与基本排版：标题、粗斜体、对齐、列表、引用、简单表格，以及常用 CSS 样式
- EPUB、MOBI 点按或滑动翻页、进度条跳转、文本选择和阅读进度保存
- EPUB、MOBI 字号、行距、字体和背景（深色、纸张、浅色）设置
- 无 DRM MOBI 6/7 元数据、PalmDOC 文本解压、pagebreak/filepos 章节、目录索引、图片与封面
- PDF 目录、文本选择与复制、缩放、页码跳转、页内链接、背景（深色、纸张、浅色）和阅读进度保存，书架显示首页作为封面
- 删除书籍、下拉刷新，与 Fluenca 一致的深色界面
- Android、iOS、macOS、Windows、Linux 工程配置

与语言学习数据相关的词汇、句子和长难句收藏没有迁入本项目；这些能力属于 Fluenca 主应用，而不是独立阅读器的核心依赖。

## 开发

项目的 Dart SDK 下限为 `3.10`（PDF 组件的要求）。

```bash
flutter pub get
flutter run
```

质量检查：

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
```

## 文件存储

导入的文件会复制到应用 Documents 目录下的 `ebooks` 文件夹。重名文件会以 `书名 (2).epub` 这样的形式保留副本。封面和书名缓存在其中的 `.metadata` 文件夹。阅读进度通过 `shared_preferences` 保存在设备本地。

默认拒绝超过 200 MB 的 EPUB 或 MOBI 文件。EPUB 解压后内容上限为 512 MB，压缩包最多包含 10,000 个条目；MOBI 解压后的文本上限为 100 MB，最多包含 10,000 条记录和 2,000 个章节。超过限制时会明确报错，不会截断正文。

MOBI 当前支持无压缩及 PalmDOC LZ77 压缩的无 DRM Mobipocket 6/7 文件；暂不支持带 DRM 的文件、Huff/CDIC 压缩和 Kindle KF8 专有排版。

## PDF 组件

PDF 阅读使用 [pdfrx](https://pub.dev/packages/pdfrx)（MIT 许可证），底层是 Google 的 PDFium。首次构建时会从 GitHub 下载对应平台的 PDFium，需要能访问 GitHub。

pdfrx 固定在 2.4.x：更新的版本改用独立的 `material_ui` 包和它自己的主题。暂不支持设有密码的 PDF。
