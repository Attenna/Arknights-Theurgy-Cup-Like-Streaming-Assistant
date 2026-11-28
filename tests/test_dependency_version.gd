# tests/test_dependency_version.gd
# 依赖版本范围契约测试（api_version 2.1.0）：
# - 字符串形式 dependencies 语义不变（只校验存在性）；
# - 对象形式 {id, version} 满足范围 → 正常加载；
# - 对象形式不兼容 → 扫描阶段阻塞（原因可读），直接加载路径也拒绝（无半加载）；
# - 依赖清单未声明 version → 同样阻塞，原因写明「(未声明)」。
# 用独立 PluginManager 实例（_kernel 为 null）跑扫描 / 加载，避免污染真实内核的加载序。

extends TestCase

const ROOT := "res://plugins/_depver_test"

func run() -> bool:
	_cleanup()
	DirAccess.make_dir_recursive_absolute(ROOT)
	_test_string_form_regression()
	_test_object_form_satisfied()
	_test_object_form_incompatible()
	_test_object_form_missing_version()
	_cleanup()
	return summary("test_dependency_version")

# ── 用例 ─────────────────────────────────────────────────────────────────────

## 字符串形式依赖：即使依赖版本很低也不阻塞（保持旧语义）。
func _test_string_form_regression() -> void:
	_write("s_dep", {"id": "s_dep", "version": "1.0.0", "api_version": "2.0.0", "dependencies": []})
	_write("s_child", {"id": "s_child", "version": "1.0.0", "api_version": "2.0.0",
		"dependencies": ["s_dep"]})
	var pm := _resolve(["s_dep", "s_child"])
	eq(_blocked_reasons(pm).size(), 0, "字符串形式：无阻塞")
	ok(pm._load_order.has("s_child"), "字符串形式：依赖方进入加载序")
	var fresh := _load_all(["s_dep", "s_child"])
	ok(fresh.is_loaded("s_dep") and fresh.is_loaded("s_child"), "字符串形式：两者均加载成功")

## 对象形式满足范围：正常加载。
func _test_object_form_satisfied() -> void:
	_write("o_dep", {"id": "o_dep", "version": "1.2.0", "api_version": "2.0.0", "dependencies": []})
	_write("o_child", {"id": "o_child", "version": "1.0.0", "api_version": "2.0.0",
		"dependencies": [{"id": "o_dep", "version": ">=1.0.0 <2.0.0"}]})
	var pm := _resolve(["o_dep", "o_child"])
	eq(_blocked_reasons(pm).size(), 0, "对象形式满足：无阻塞")
	ok(pm._load_order.has("o_child"), "对象形式满足：依赖方进入加载序")
	var fresh := _load_all(["o_dep", "o_child"])
	ok(fresh.is_loaded("o_child"), "对象形式满足：依赖方加载成功")

## 对象形式不兼容：扫描阶段阻塞 + 唯一加载入口拒绝（无半加载）。
func _test_object_form_incompatible() -> void:
	_write("x_dep", {"id": "x_dep", "version": "1.0.0", "api_version": "2.0.0", "dependencies": []})
	_write("x_child", {"id": "x_child", "version": "1.0.0", "api_version": "2.0.0",
		"dependencies": [{"id": "x_dep", "version": ">=2.0.0"}]})
	var pm := _resolve(["x_dep", "x_child"])
	var reasons := _blocked_reasons(pm)
	ok(reasons.has("x_child"), "对象形式不兼容：依赖方被阻塞")
	var reason := str(reasons.get("x_child", ""))
	ok(reason.begins_with("依赖版本不兼容: x_dep 需要 >=2.0.0，实际 1.0.0"), "原因可读（含需求与实际版本）")
	ok(not pm._load_order.has("x_child"), "被阻塞者不进入加载序")
	ok(pm._load_order.has("x_dep"), "依赖自身仍进入加载序")
	# 直接加载路径（等价于热重载 / 补加载）：依赖已就绪但版本不符 → 拒绝且不留半加载态
	var fresh := _load_all(["x_dep"])
	ok(fresh.is_loaded("x_dep"), "直接加载：依赖已就绪")
	var loaded: bool = fresh._load_plugin(ROOT.path_join("x_child"), fresh._read_manifest(ROOT.path_join("x_child")), ROOT, true)
	ok(not loaded, "直接加载：版本不兼容被拒绝")
	ok(not fresh.is_loaded("x_child"), "直接加载：未产生半加载状态")

## 依赖清单未声明 version：按不兼容阻塞（原因写明「(未声明)」）。
func _test_object_form_missing_version() -> void:
	_write("m_dep", {"id": "m_dep", "api_version": "2.0.0", "dependencies": []})
	_write("m_child", {"id": "m_child", "version": "1.0.0", "api_version": "2.0.0",
		"dependencies": [{"id": "m_dep", "version": ">=1.0.0"}]})
	var pm := _resolve(["m_dep", "m_child"])
	var reason := str(_blocked_reasons(pm).get("m_child", ""))
	eq(reason, "依赖版本不兼容: m_dep 需要 >=1.0.0，实际 (未声明)", "依赖未声明 version 时原因写明 (未声明)")

# ── 辅助 ─────────────────────────────────────────────────────────────────────

func _write(dir_name: String, manifest: Dictionary) -> void:
	var dir := ROOT.path_join(dir_name)
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(dir.path_join("plugin.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest, "    "))
	file.close()

## 用独立管理器跑「扫描 → 依赖解析」，返回该管理器（状态可用于断言）。
func _resolve(dir_names: Array) -> PluginManager:
	var pm := PluginManager.new()
	var manifests: Array = []
	for dir_name in dir_names:
		var res_dir := ROOT.path_join(str(dir_name))
		manifests.append({"res_dir": res_dir, "manifest": pm._read_manifest(res_dir), "origin": ROOT})
	pm._resolve_load_order(manifests)
	return pm

## 按给定目录直接加载（依赖先加载），返回管理器；用于验证唯一加载入口的兜底校验。
func _load_all(dir_names: Array) -> PluginManager:
	var pm := PluginManager.new()
	for dir_name in dir_names:
		var res_dir := ROOT.path_join(str(dir_name))
		pm._load_plugin(res_dir, pm._read_manifest(res_dir), ROOT)
	return pm

## id -> 阻塞原因。
func _blocked_reasons(pm: PluginManager) -> Dictionary:
	var result: Dictionary = {}
	for entry in pm.get_blocked_plugins():
		result[str(entry.get("id", ""))] = str(entry.get("reason", ""))
	return result

func _cleanup() -> void:
	var dir := DirAccess.open(ROOT)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var path := ROOT.path_join(entry)
			if dir.current_is_dir():
				for name in ["plugin.json"]:
					DirAccess.remove_absolute(path.path_join(name))
				DirAccess.remove_absolute(path)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ROOT)