# res://tests/test_context.gd
# Zero-dependency headless test assertion context for Project Star Squad.
# Never uses bare GDScript assert() so headless runs always reach quit() cleanly.
class_name TestContext
extends RefCounted

var passed: int = 0
var failed: int = 0
var current_suite: String = ""
var failure_messages: Array[String] = []


func set_suite(suite_name: String) -> void:
	current_suite = suite_name


func expect_true(condition: bool, label: String) -> bool:
	if condition:
		_record_pass(label)
		return true
	record_failure(label, "expected true, got false")
	return false


func expect_false(condition: bool, label: String) -> bool:
	if not condition:
		_record_pass(label)
		return true
	record_failure(label, "expected false, got true")
	return false


func expect_eq(actual: Variant, expected: Variant, label: String) -> bool:
	if actual == expected:
		_record_pass(label)
		return true
	record_failure(label, "expected %s (%s), got %s (%s)" % [
		str(expected), type_string(typeof(expected)), str(actual), type_string(typeof(actual))
	])
	return false


func expect_ne(actual: Variant, unexpected: Variant, label: String) -> bool:
	if actual != unexpected:
		_record_pass(label)
		return true
	record_failure(label, "expected value != %s, got %s" % [str(unexpected), str(actual)])
	return false


func expect_in_range(value: float, min_val: float, max_val: float, label: String) -> bool:
	if value >= min_val and value <= max_val:
		_record_pass(label)
		return true
	record_failure(label, "expected %.6f to be in [%.6f, %.6f]" % [value, min_val, max_val])
	return false


func expect_has_key(dict: Dictionary, key: Variant, label: String) -> bool:
	if dict.has(key):
		_record_pass(label)
		return true
	record_failure(label, "dictionary missing expected key '%s' (keys: %s)" % [str(key), str(dict.keys())])
	return false


func record_failure(label: String, detail: String = "") -> void:
	failed += 1
	var prefix: String = "[%s] " % current_suite if not current_suite.is_empty() else ""
	var line: String = "[FAIL] %s%s" % [prefix, label]
	if not detail.is_empty():
		line += " -- %s" % detail
	failure_messages.append(line)
	print(line)


func _record_pass(label: String) -> void:
	passed += 1
	var prefix: String = "[%s] " % current_suite if not current_suite.is_empty() else ""
	print("[PASS] %s%s" % [prefix, label])
