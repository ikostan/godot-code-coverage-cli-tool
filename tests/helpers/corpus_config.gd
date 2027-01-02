extends RefCounted
## The seed corpus configuration (Contract §13.3), shared by the test suites:
## the corpus defaults, overridden by an entry's config.json.

const DEFAULTS = {
	"enable_instrumentation": true,
	"include_non_executable": true,
	"emit_function_metadata": true,
	"hit_recorder_expression": "__coverage_hit({line})",
}


## The defaults with [param overrides] applied. Does not check the keys.
static func merged(overrides: Dictionary) -> Dictionary:
	var values := DEFAULTS.duplicate()
	values.merge(overrides, true)
	return values


## The contents of the config.json of [param entry_dir], or {} if it has none.
static func overrides_of(entry_dir: String) -> Dictionary:
	var path := entry_dir + "/config.json"
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


## The keys of [param values] that are not InstrumentationConfig fields.
static func unknown_keys(values: Dictionary) -> Array:
	var fields: Array = []
	for property in InstrumentationConfig.new().get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			fields.append(property.name)
	return values.keys().filter(func(key): return not fields.has(key))


## An InstrumentationConfig from the defaults and [param overrides], or null when
## [param overrides] has an unknown key.
static func build(overrides: Dictionary) -> InstrumentationConfig:
	if not unknown_keys(overrides).is_empty():
		return null
	var config := InstrumentationConfig.new()
	var values := merged(overrides)
	for key in values:
		config.set(key, values[key])
	return config
