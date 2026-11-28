# 记账本（Flutter 版）

由 `jizhang-app`（React + Vite PWA）重构而来的纯本地记账应用，支持 **Windows** 与 **Android** 双端运行。无服务端、无账号、无网络请求，所有数据保存在本机应用目录，与原网页版 **v4 JSON 备份格式 100% 互通**。

## 功能概览

- **账单**：月度收支概览、搜索与筛选（全部/支出/收入/转账）、快捷模板一键记账、自然语言智能速记（如 `午饭 35 微信`）、自定义数字键盘与四类流水（支出 / 收入 / 转账 / 余额校准）。
- **统计**：
  - **收支**：分类环形占比图、单分类 6 个月趋势、时段对比（月/季/年）、近 6 个月收支柱状图、每日支出热力图、固定支出识别、年度总结、月度小结。
  - **资产负债**：净资产 / 总资产 / 总负债概览、近 6 个月资产负债曲线、账户资产负债明细。
  - **还款**：还款日历（按日筛选、到期提醒与一键记还款）、还款进度与计划设置（含年利率与目标月份反推月供）、还款预测曲线。
- **预算**：月度总预算与分类预算、每日可用预算与连续超支提示、复制上月预算、周期账单规则（支持锚定日与自动/确认入账）。
- **我的**：净资产总览、账户与分类管理（支持归档/恢复/安全删除）、余额校准、成就徽章（15 枚）与连续记账统计、浅色/深色/跟随系统主题、CSV 导出与 JSON 完整备份/恢复。

## 目录结构

```text
lib/
├── main.dart                     应用入口（绑定本机文件存储）
├── app.dart                      根容器（桌面端 560px 居中单栏、数据损坏只读横幅、生命周期落盘）
├── core/
│   ├── models.dart               不可变数据模型与 v4 JSON 序列化
│   ├── stats.dart                纯计算模块（汇总、趋势、资产负债、预算、热力图、还款预测、智能解析、周期推进）
│   ├── storage.dart              种子数据、校验迁移（normalizeData）、CSV/JSON 导出、损坏保护异常
│   ├── file_storage.dart         本机应用目录持久化与原子写盘（含损坏文件备份）
│   ├── persistence.dart          400ms 防抖写入器与退出前 flush
│   ├── insights.dart             连续记账、问候语、15 枚成就徽章、月度小结
│   ├── store.dart                全局 AppStore（ChangeNotifier + InheritedNotifier）
│   ├── file_io.dart              跨平台文件导出与备份选择（file_picker）
│   ├── icon_set.dart             68 个线性图标定义与旧 emoji 迁移表
│   ├── utils.dart                整数分格式化、金额解析与日期工具
│   └── version.dart              版本号（与 pubspec.yaml 同步）
├── theme/app_theme.dart          浅色/深色设计令牌（ThemeExtension）与 CSS 渐变换算
├── widgets/
│   ├── app_icons.dart            68 个手绘 SVG 线性图标与品牌标志
│   ├── common_ui.dart            弹层基座（Sheet / Dialog / Confirm）、Toast、切换器、金额输入等
│   ├── charts.dart               自绘 CustomPainter 图表（环形图、柱状图、资产折线、还款预测）
│   └── tab_bar.dart              底部导航与居中悬浮记账按钮
└── pages/                        四大主页面与各业务弹层
```

## 核心设计约束

1. **金额一律使用整数「分」**：存储、汇总、比较全部采用 `int`，仅在展示层通过 `utils.dart` 格式化。
2. **四种流水语义隔离**：仅 `expense` / `income` 计入收支统计；`transfer` 与 `adjust` 不计入收支但影响账户余额。
3. **零静默丢数据**：读取到损坏 JSON 时抛出 `DataCorruptedException`，自动备份原文至 `jizhang.data.v1.corrupt` 并进入只读保护模式，阻止后续自动覆盖；写入失败时持续展示告警横幅；所有清空/重置/恢复操作均需二次确认。
4. **单次遍历性能保证**：全账户余额与预算列表分别复用 `balanceMap` 与 `spentByCategory` 一次遍历结果。

## 常用命令

```bash
# 安装依赖
flutter pub get

# 静态检查与全量测试
flutter analyze
flutter test

# 本地运行
flutter run -d windows
flutter run -d android

# 发布构建
flutter build windows --release
flutter build apk --release
```
