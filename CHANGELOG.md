# 更新日志（CHANGELOG）

本文件记录**内核 API 契约**（`core/api_version.gd` 的 `ApiVersion.CURRENT`）的变更，
以及每条变更下**插件作者需要做什么**。内核自身版本（`kernel.gd` 的 `CORE_VERSION`）与
API 契约版本是两个概念，语义见 [API 契约版本](framework/docs/api-version.md)。

格式参考 Keep a Changelog（精简版）；版本号遵循 semver。新版本置顶。

---

## [2.1.0] - 2026-11-28

### 新增（向后兼容）

- `plugin.json` 的 `dependencies` 支持对象形式版本范围：

  ```json
  "dependencies": [
    { "id": "control_panel_base", "version": ">=1.2.0 <2.0.0" }
  ]
  ```

  - 范围语法与 `api_version` **完全相同**（含裸版本简写）；
  - 校验对象是**依赖插件 `plugin.json` 的 `version`**，不是内核 `api_version`；
  - 不满足 → 与「缺少依赖」同一路径阻塞（无半加载），原因
    `依赖版本不兼容: control_panel_base 需要 >=1.2.0 <2.0.0，实际 1.0.0`；
  - 依赖清单未声明 `version` → 同样阻塞，原因写作 `实际 (未声明)`；
  - 扫描阶段（进 `get_blocked_plugins()`，模组管理可见）与唯一加载入口
    （热重载 / 补加载兜底）都会校验。
  - **字符串形式语义不变**：`["control_panel_base"]` 仍只校验 id 存在性。

文档：[插件开发指南 §5](framework/docs/插件开发指南.md)、
[API 契约版本](framework/docs/api-version.md)。
测试：`tests/test_dependency_version.gd`（14 项断言）。

### 插件作者需要做什么

- **无需改动**：现有插件的 `dependencies` 为空数组或字符串数组，行为完全不变；
  `api_version` 声明 `>=2.0.0 <3.0.0` 或裸 `2.0.0` 都与 2.1.0 兼容。
- **按需采用**：确实需要「依赖某插件的某个版本」时，把对应字符串条目改成对象形式，
  推荐写显式上下界（如 `>=1.2.0 <2.0.0`）。
- **清单自检**：被依赖的插件必须在 `plugin.json` 里写 `version`，否则带版本范围的依赖
  会被阻塞（原因写 `实际 (未声明)`）——这正是让「版本漂移」可见的机制。

---

## [2.0.0] - 2026-11-15

### 基线

- 「一切皆插件」契约：内核只提供 `EventBus` / `DataService` / `SceneDirector` /
  `PluginRegistry` / `FileWatcher` / `PluginManager` 六服务，以及 `Plugin` /
  `PluginScene` 契约；内核不认识任何具体插件。
- `plugin.json` 必填 `id` / `version` / `api_version`，`api_version` 为范围声明，
  不兼容即**硬阻塞**（不执行 `on_load`，无半加载）。
- 能力声明 `provides.scenes` / `provides.panels`；事件名常量 `EventCatalog`（含 payload
  契约）与数据字段契约 `DataKeys` / `DataSchema`。
- 依赖 `dependencies` 强制解析：缺失 / 环形依赖阻塞不加载；热重载按拓扑序级联。

### 插件作者需要做什么

- 插件必须声明 `api_version`（推荐 `>=2.0.0 <3.0.0`），否则阻塞不加载。
- 事件名用 `EventCatalog` 常量、数据字段用 `DataKeys` 常量，禁止裸字符串。
- 服务只从 `PluginContext` / `Plugin` 基类 getter 获取，禁止硬编码 `/root/Kernel`。
- 资源（纹理 / 字体 / 着色器）必须自携带，核心不提供共享资源。