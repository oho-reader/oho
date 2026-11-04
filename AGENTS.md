# Oho

## 产品定位

- Oho 是面向 Android 和 iOS 的通用漫画阅读器，本身不提供漫画内容。
- 应用提供阅读与管理框架；用户导入漫画源（source），以获取对应网站的内容。
- 来自不同 source 的数据在应用内统一展示，并由应用提供统一的本地收藏、下载和阅读历史管理。
- 漫画源、开发模板与文档独立维护于 `D:/Projects/oho-sources`；开发或修改 source 契约时参阅该仓库的 `docs/source-api.md` 与 `template.js`。

## 架构

```text
lib/
├── app/                          # 启动、资源组装与释放、应用根及顶层壳
├── domain/                       # 纯 Dart 应用模型、约束、行为与读取协议
├── data/
│   ├── repositories/             # 数据入口、业务协调与相关后台流程
│   ├── services/                 # 数据库、文件、网络、源运行时及平台能力
│   │   └── database/             # AppDatabase、schema、迁移、事务及 Store
│   └── models/                   # 必要的外部交互模型
├── ui/
│   ├── <feature>/                # page.dart、view_model.dart 及内聚的展示文件
│   ├── core/                     # 跨功能共享展示组件与展示状态
│   └── navigation.dart           # 页面路由与导航编排
└── utils/                        # 无业务归属、无状态、无外部资源生命周期的纯 helper
```

### 依赖与职责

- `domain` 仅依赖 Dart SDK 和 domain 内部文件，保持与 Flutter、Drift、Riverpod、data、UI 解耦。
- 数据库访问遵循 `Repository -> Store -> AppDatabase`。Repository 不直接使用 Drift DSL、表或事务对象；数据库记录仅在 data 内映射，UI 使用 domain 模型。
- Store 按完整数据操作聚合，可跨表；相关数据库修改在一个事务内完成，文件与网络操作在事务外协调。
- Repository 可以显式依赖其他 Repository，依赖图保持无环。Service 仅依赖底层能力，不通过回调或 provider 绕回 Repository。
- Repository 与 Service 使用构造注入。`app/providers.dart` 保留资源注入锚点和数据能力工厂；页面 ViewModel provider 随功能放置。
- 保留 Riverpod。ViewModel 组合数据、维护展示状态并调用 Repository，不持有 `BuildContext`、创建 Widget 或执行导航；View 负责布局、手势、焦点、滚动、动画、导航及反馈。简单订阅使用轻量 provider。
- `ui/core` 不反向依赖具体页面。跨页面漫画订阅归 `ui/core/comics/state.dart`，收藏与阅读进度装饰归 `annotations.dart`，收藏编辑流程归 `ui/favorites`。
- 资源由创建者最终释放，借用者只清理自身监听与状态。应用共享一个数据库连接；保持默认 provider 与应用 override 的所有权区别、lazy 创建及异步迟到结果释放。
- 阅读章节图片缓存由 reader ViewModel 持有，逐页 View 借用；阅读退出在 `route.completed` 后等待全部进度写入 flush。
- 业务目录使用职责文件名，简单功能可直接单文件；按内聚职责拆合，避免纯转发层、机械的 abstract/Impl 配对和全仓 barrel。
- Imported 指目录或压缩包导入，Downloaded 指已完成发布的下载，Local 指可包含两者的本机范围。

## 规则

目前是早期开发阶段，遵守：

- 不做向后兼容，更新后旧数据失效
- 严禁更新各种版本号，包括漫画源版本
