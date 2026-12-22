# res://tests/compile_shaders.gd
# 强制编译仓库内全部 .gdshader 文件（依据 godot-shaders 技能 Pattern 4）。
# load() 本身是惰性的，调用 get_shader_uniform_list() 才会触发 Godot 着色器编译器。
extends SceneTree

func _initialize() -> void:
	var paths := _find("res://", "gdshader")
	if paths.is_empty():
		push_error("compile_shaders: no .gdshader files found")
		quit(1)
		return
	var ok_cnt := 0
	for path in paths:
		print("compiling ", path)
		var shader := load(path) as Shader
		if shader == null:
			push_error("compile_shaders: failed to load %s" % path)
			quit(1)
			return
		var uniforms := shader.get_shader_uniform_list()
		if uniforms.is_empty():
			push_error("compile_shaders: empty uniform list (possible compile error) for %s" % path)
			quit(1)
			return
		ok_cnt += 1
	print("SHADERS_COMPILED count=%d" % ok_cnt)
	quit(0)

func _find(dir: String, ext: String) -> PackedStringArray:
	var found := PackedStringArray()
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == ext:
			found.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with(".") and sub != "server_rust" and sub != "ue5_mmoarpg":
			found.append_array(_find(dir.path_join(sub), ext))
	return found
