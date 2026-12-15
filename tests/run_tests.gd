extends SceneTree
##Runs every tests/test_*.gd headless, quits with 1 if anything failed
#godot --headless --path . --script res://tests/run_tests.gd
#user args after --: --update-golden rewrites the golden worlds, --only=<text> runs matching tests


const TEST_DIR: String = "res://tests"
const TEST_PREFIX: String = "test_"
const ERROR_WATCH_SOURCE: String = "res://tests/support/error_watch.gd.in" ##plain text to Godot, see _start_error_watch()


var _error_watch: RefCounted = null ##null on Godot 4.4, which has no Logger to hook


#region setup & init
func _initialize() -> void:
	_run.call_deferred()

#endregion


#region private methods
func _run() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	var only: String = ""
	
	for arg: String in user_args:
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	
	_start_error_watch()
	print("ViviWorldGen tests on Godot %s, %s" % [Engine.get_version_info().string, OS.get_name()])
	
	if _error_watch == null:
		print("(no Logger on this Godot, script errors only show up in the output)")
	
	var context: Dictionary = {"update_golden": user_args.has("--update-golden")}
	var passed: int = 0
	var failures: PackedStringArray = PackedStringArray()
	var started_usec: int = Time.get_ticks_usec()
	
	for path: String in _test_files():
		var script: GDScript = load(path)
		
		for method: Dictionary in script.get_script_method_list():
			var test_name: String = method.name
			
			if not test_name.begins_with(TEST_PREFIX) or (not only.is_empty() and not (path.get_file() + ":" + test_name).contains(only)):
				continue
			
			var case: RefCounted = script.new()
			case.setup(self, context, _error_watch)
			var test_start_usec: int = Time.get_ticks_usec()
			await case.call(test_name)
			var problems: PackedStringArray = case.finish()
			var label: String = "%s:%s" % [path.get_file().get_basename(), test_name]
			var elapsed_ms: float = float(Time.get_ticks_usec() - test_start_usec) / 1000.0
			
			if problems.is_empty():
				passed += 1
				print("  ok    %s (%.0f ms)" % [label, elapsed_ms])
			
			else:
				failures.append(label)
				print("  FAIL  %s" % label)
				
				for problem: String in problems:
					print("        " + problem)
	
	var total_seconds: float = float(Time.get_ticks_usec() - started_usec) / 1000000.0
	print("\n%d passed, %d failed in %.1f s" % [passed, failures.size(), total_seconds])
	
	if passed + failures.size() == 0:
		print("no tests ran")
		failures.append("none")
	
	_stop_error_watch()
	quit(1 if not failures.is_empty() else 0)

#sorted so every platform runs them in the same order
func _test_files() -> PackedStringArray:
	var files: PackedStringArray = PackedStringArray()
	
	for file: String in DirAccess.get_files_at(TEST_DIR):
		if file.begins_with(TEST_PREFIX) and file.get_extension() == "gd":
			files.append(TEST_DIR.path_join(file))
	
	files.sort()
	return files

#compiled from source here, as a .gd file 4.4 would show a parse error whenever it scans the project
func _start_error_watch() -> void:
	if not ClassDB.class_exists(&"Logger"):
		return
	
	var script: GDScript = GDScript.new()
	script.source_code = FileAccess.get_file_as_string(ERROR_WATCH_SOURCE)
	
	if script.reload() != OK:
		push_error("can't compile " + ERROR_WATCH_SOURCE)
		return
	
	_error_watch = script.new()
	OS.call(&"add_logger", _error_watch)

func _stop_error_watch() -> void:
	if _error_watch != null:
		OS.call(&"remove_logger", _error_watch)

#endregion
