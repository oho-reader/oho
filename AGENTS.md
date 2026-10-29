# Oho

## 产品定位

- Oho 是面向 Android 和 iOS 的通用漫画阅读器，本身不提供漫画内容。
- 应用提供阅读与管理框架；用户导入漫画源（source），以获取对应网站的内容。
- 来自不同 source 的数据在应用内统一展示，并由应用提供统一的本地收藏、下载和阅读历史管理。
- 漫画源、开发模板与文档独立维护于 `D:/Projects/oho-sources`；开发或修改 source 契约时参阅该仓库的 `docs/source-api.md` 与 `template.js`。

## 架构

```text
lib/
├── app/                          # 启动、依赖组装、导航与应用壳
├── ui/
│   ├── shared/                   # 复用的 Widget
│   └── <feature>/
│       ├── <feature>_page.dart    # 布局、交互与渲染
│       └── <feature>_controller.dart # 按需存在；通过 Riverpod 管理展示状态、订阅数据与协调操作
├── models/                       # 按业务概念组织数据类型、getter、查询与业务操作，作为上层访问数据库的入口
├── database/                     # schema、初始化、统一迁移与事务；应用共享一个由依赖注入提供的 DB 实例
├── services/
│   └── <service>/                # 封装独立能力，即使只有一个文件也保留子目录
└── utils/                        # 无业务归属、无状态、无外部资源生命周期的通用 helper
```

## 规则

- 目前是开发阶段，不做向后兼容，更新后旧数据失效
- 严禁添加或恢复依赖真实 JSF 引擎、`JsfSourceRuntime` 或 JSF 原生动态库的测试，包括按平台跳过或仅在移动端运行的此类测试。漫画源测试必须通过 `SourceRuntime` 注入可跨平台运行的 fake，不得启动真实 JS 引擎。
