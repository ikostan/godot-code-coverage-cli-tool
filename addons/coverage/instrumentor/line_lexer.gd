class_name InstrumentationLineLexer
extends RefCounted
## Removes the comment and blanks the string contents of one source line, so that
## brackets, `:`, `\` and `#` inside them are not mistaken for code.
##
## Every string form is read the same way: a backslash always skips the next
## character. That includes raw strings, where Godot keeps the backslash in the
## value but still does not end the string at `\"`. Prefixes (r, &, ^, $, %) stay
## in the code.

## See [member InstrumentationLineState.code].
var code: String = ""
## Delimiter of a string that is still open at the end of the line, or "".
var open_string: String = ""
## True when the line ends with a continuation backslash.
var is_continued: bool = false


func _init(line: String) -> void:
	var pos := 0
	while pos < line.length():
		var character := line[pos]
		if character == "#":
			return
		if character != '"' and character != "'":
			code += character
			pos += 1
			continue
		var triple := character.repeat(3)
		var delimiter := triple if line.substr(pos, 3) == triple else character
		var content := pos + delimiter.length()
		var end := _find_string_end(line, content, delimiter)
		if end == -1:
			code += delimiter
			open_string = delimiter
			return
		code += delimiter + " ".repeat(end - content) + delimiter
		pos = end + delimiter.length()
	is_continued = code.ends_with("\\")


## True when a string left open on the line before [param from] (0-based index)
## is closed on that line or a later one.
static func is_closed_later(lines: PackedStringArray, from: int, delimiter: String) -> bool:
	for index in range(from, lines.size()):
		if _find_string_end(lines[index], 0, delimiter) != -1:
			return true
	return false


## False for a blank or comment-only line.
func has_code() -> bool:
	return not code.strip_edges().is_empty()


# Returns the position of the closing delimiter, or -1.
static func _find_string_end(line: String, from: int, delimiter: String) -> int:
	var pos := from
	while pos < line.length():
		if line[pos] == "\\":
			pos += 2
		elif line.substr(pos, delimiter.length()) == delimiter:
			return pos
		else:
			pos += 1
	return -1
