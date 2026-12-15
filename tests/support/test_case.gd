extends RefCounted
##Base for every tests/test_*.gd, a fresh one runs each test_ method
#checks collect problems instead of stopping, so one run shows every failure


var tree: SceneTree = null ##for awaiting frames in async tests
var context: Dictionary = {} ##run-wide flags, like update_golden

var _error_watch: RefCounted = null
var _problems: PackedStringArray = PackedStringArray()
var _check_count: int = 0
var _expected_errors: PackedStringArray = PackedStringArray()


#region setup & init
func setup(test_tree: SceneTree, run_context: Dictionary, error_watch: RefCounted) -> void:
	tree = test_tree
	context = run_context
	_error_watch = error_watch
	
	if _error_watch != null:
		_error_watch.take_errors() #anything logged between tests isn't ours

#endregion


#region public APIs
func check(condition: bool, message: String) -> bool:
	_check_count += 1
	
	if not condition:
		_problems.append(message)
	
	return condition

func check_equal(actual: Variant, expected: Variant, what: String) -> bool:
	return check(typeof(actual) == typeof(expected) and actual == expected, "%s: expected %s, got %s" % [what, _short(expected), _short(actual)])

##The next error containing text is part of the test, and it has to show up
func expect_error(text: String) -> void:
	_expected_errors.append(text)

##Problems from this test, empty if it passed
func finish() -> PackedStringArray:
	if _error_watch != null:
		_check_logged_errors(_error_watch.take_errors())
	
	if _check_count == 0 and _problems.is_empty():
		_problems.append("made no checks, it may have stopped on a script error")
	
	return _problems

#endregion


#region private methods
#each expected text has to match an error, and every error has to be expected
func _check_logged_errors(errors: PackedStringArray) -> void:
	var unmatched: PackedStringArray = _expected_errors.duplicate()
	
	for error: String in errors:
		var matched_index: int = -1
		
		for index: int in unmatched.size():
			if not error.begins_with("script error") and error.contains(unmatched[index]):
				matched_index = index
				break
		
		if matched_index >= 0:
			unmatched.remove_at(matched_index)
		
		else:
			_problems.append("unexpected " + error)
	
	for text: String in unmatched:
		_problems.append("expected an error containing \"%s\", none was logged" % text)

#endregion


#region helpers
func _short(value: Variant) -> String:
	var text: String = var_to_str(value)
	return text if text.length() <= 120 else text.left(117) + "..."

#endregion
