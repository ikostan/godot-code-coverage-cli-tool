class_name InstrumentationLogicalStatement
extends RefCounted
## One logical statement: a line plus its backslash continuations.
## [InstrumentationBlockTracker] uses it to find unbalanced brackets, one-line
## compound statements and the block the statement opens.
## [InstrumentationLineClassifier] uses it to read the keyword, the initializer and
## the accessors of each simple statement.

const BLOCK_KEYWORDS: Array[String] = [
	"if", "elif", "else", "for", "while", "match", "class", "func"
]
const WORD_CHARACTERS := "abcdefghijklmnopqrstuvwxyz0123456789_"
const CLOSING_BRACKETS := {")": "(", "]": "[", "}": "{"}
## The whole text of a statement that Godot allows directly in a class body, where
## nothing runs it: `pass`, or one string literal used as a comment. The contents
## of a string are blanked, so only its quotes are left.
const FILLERS: Array[String] = ["pass", '""', "''", '""""""', "''''''"]
## Words that can follow a complete expression, so none of them is a lambda's name.
const OPERATOR_WORDS: Array[String] = ["and", "or", "not", "in", "is", "as", "if", "else"]

## First and last line with code (1-based), or 0 for an empty statement.
var first_line: int = 0
var last_line: int = 0
## Line of the first closing bracket that has no opener, or 0.
var unmatched_bracket_line: int = 0

var _tokens: Array[Token] = []
var _open_brackets: Array[Token] = []


class Token:
	extends RefCounted
	# A word, or any other single character that is not whitespace.
	var text: String
	var line: int
	# Number of brackets around the token. A bracket is outside itself.
	var depth: int

	func _init(token_text: String, token_line: int, token_depth: int) -> void:
		text = token_text
		line = token_line
		depth = token_depth


func is_empty() -> bool:
	return first_line == 0


## Adds the [member InstrumentationLineState.code] of the next line, without its
## continuation backslash.
func append(code: String, line: int) -> void:
	if is_empty():
		first_line = line
	last_line = line
	var pos := 0
	while pos < code.length():
		var text := _read_token(code, pos)
		pos += text.length()
		if not text.strip_edges().is_empty():
			_add_token(text, line)


## Line of the outermost bracket that is still open, or 0.
func open_bracket_line() -> int:
	return 0 if _open_brackets.is_empty() else _open_brackets[0].line


## Line of the first keyword header (see [constant BLOCK_KEYWORDS]) with its body
## on the same logical line, or 0. The line is the one with the header's colon.
## Match patterns and property accessors are left to the classifier.
func one_line_compound_line() -> int:
	var starts := simple_statement_starts()
	for start in starts:
		var colon := _find_header_colon(start)
		# After a semicolon even a header with an indented body is refused: the
		# line would be both a header and a separate statement.
		if colon != -1 and (colon != _tokens.size() - 1 or start != 0):
			return _tokens[colon].line
	if starts.size() > 1 and _find_lambda_header() != -1:
		return _tokens[-1].line
	return 0


## Line of the first lambda with its body on its header line, or 0.
func one_line_lambda_line() -> int:
	var earliest_line := 0
	for colon in _find_lambda_colons():
		if colon != _tokens.size() - 1:
			var line := _tokens[colon].line
			earliest_line = line if earliest_line == 0 else mini(earliest_line, line)
	return earliest_line


## True for a `func` declaration without a name or without a body, such as an
## abstract function.
func is_incomplete_function() -> bool:
	for start in simple_statement_starts():
		var keyword := _find_keyword(start)
		if _text(keyword) != "func":
			continue
		if _find_header_colon(start) == -1:
			return true
		if not _text(keyword + 1).is_valid_unicode_identifier():
			return true
	return false


## Returns the scope whose body starts on the next line, or null. Only valid when
## none of the checks above found a problem.
func create_opened_scope(class_names: PackedStringArray) -> InstrumentationBlockScope:
	if _tokens.is_empty() or _tokens[-1].text != ":":
		return null
	var kind := InstrumentationBlockScope.Kind.BLOCK
	var name := ""
	var keyword := _find_keyword(0)
	if _text(keyword) == "class":
		kind = InstrumentationBlockScope.Kind.CLASS
		name = _text(keyword + 1)
	elif _text(keyword) == "func":
		kind = (
			InstrumentationBlockScope.Kind.STATIC_FUNC
			if _text(keyword - 1) == "static"
			else InstrumentationBlockScope.Kind.FUNC
		)
		name = _text(keyword + 1)
	elif _find_header_colon(0) == -1 and _find_lambda_header() != -1:
		kind = InstrumentationBlockScope.Kind.LAMBDA
	return InstrumentationBlockScope.new(kind, name, class_names, first_line, last_line)


## Token index where each semicolon-separated simple statement starts. Pass one to
## the methods below.
func simple_statement_starts() -> Array[int]:
	var starts: Array[int] = []
	var at_start := true
	for index in _tokens.size():
		var is_separator := _tokens[index].text == ";" and _tokens[index].depth == 0
		if at_start and not is_separator:
			starts.append(index)
		at_start = is_separator
	return starts


## First token of the simple statement after any annotations and `static`, or ""
## when it has only annotations. For a string literal, also a raw one, this is its
## quote.
func keyword_at(start: int) -> String:
	var index := _find_keyword(start)
	if _text(index) == "r" and _text(index + 1) in ['"', "'"]:
		index += 1
	var text := _text(index)
	return "" if text == ";" else text


## True when the simple statement at [param start], after any annotations, is one
## of [constant FILLERS] and nothing else. A string can be raw.
func is_filler(start: int) -> bool:
	var index := _find_keyword(start)
	if _text(index) == "r" and _text(index + 1) in ['"', "'"]:
		index += 1
	var text := ""
	while index < _tokens.size() and not (_tokens[index].text == ";" and _tokens[index].depth == 0):
		text += _tokens[index].text
		index += 1
	return FILLERS.has(text)


## Line of the token that [method keyword_at] returns. Only valid when there is one.
func keyword_line_at(start: int) -> int:
	return _tokens[_find_keyword(start)].line


## True for a `var` declaration with an initializer.
func has_initializer(start: int) -> bool:
	return _find("=", _find_keyword(start)) != -1


## True for a `var` declaration with `get` or `set`, on the same line or in an
## indented block. Not valid for a statement that opens a lambda, because the
## lambda's colon looks the same.
func has_accessors(start: int) -> bool:
	var keyword := _find_keyword(start)
	var colon := _find(":", keyword)
	if colon == keyword + 2:
		# This colon starts the type or is part of `:=`, unless accessors follow it.
		if _text(colon + 1) in ["", ";", "get", "set"]:
			return true
		colon = _find(":", colon + 1)
	return colon != -1


func _add_token(text: String, line: int) -> void:
	if CLOSING_BRACKETS.has(text):
		if _open_brackets.is_empty() or _open_brackets[-1].text != CLOSING_BRACKETS[text]:
			if unmatched_bracket_line == 0:
				unmatched_bracket_line = line
			return
		_open_brackets.pop_back()
	var token := Token.new(text, line, _open_brackets.size())
	_tokens.append(token)
	if CLOSING_BRACKETS.values().has(text):
		_open_brackets.append(token)


# Index of the first token after any annotations and `static`.
func _find_keyword(start: int) -> int:
	var index := start
	while _text(index) == "@":
		index += 2
		if _text(index) == "(":
			index = _find(")", index) + 1
			if index == 0:
				return _tokens.size()
	return index + 1 if _text(index) == "static" else index


# Index of the colon that starts the body of a keyword header, or -1.
func _find_header_colon(start: int) -> int:
	var index := _find_keyword(start)
	if not BLOCK_KEYWORDS.has(_text(index)):
		return -1
	if _text(index) == "for":
		# Skip the type hint in `for item: Type in items:`.
		index = _find("in", index)
	return -1 if index == -1 else _find(":", index)


# Index of the colon of a lambda header that ends the statement, or -1.
func _find_lambda_header() -> int:
	var last := _tokens.size() - 1
	return last if _find_lambda_colons().has(last) else -1


# Index of the colon after each lambda header.
func _find_lambda_colons() -> Array[int]:
	var colons: Array[int] = []
	var declarations: Array[int] = []
	for start in simple_statement_starts():
		declarations.append(_find_keyword(start))
	for index in _tokens.size():
		if _is_lambda(index) and not declarations.has(index):
			var colon := _find(":", index)
			if colon != -1:
				colons.append(colon)
	return colons


# True for a `func` followed by its parameter list, with or without a name. A node
# named func (`$func`, `%func`) never is, because Godot does not allow a call there.
func _is_lambda(index: int) -> bool:
	if _text(index) != "func":
		return false
	var has_name := (
		_text(index + 1).is_valid_unicode_identifier() and not OPERATOR_WORDS.has(_text(index + 1))
	)
	return _text(index + 2 if has_name else index + 1) == "("


# Index of the next `text` at the same depth as token `from` and inside the same
# brackets, or -1.
func _find(text: String, from: int) -> int:
	var depth := _tokens[from].depth
	for index in range(from, _tokens.size()):
		if _tokens[index].depth < depth:
			return -1
		if _tokens[index].depth == depth and _tokens[index].text == ";":
			return -1
		if _tokens[index].depth == depth and _tokens[index].text == text:
			return index
	return -1


func _text(index: int) -> String:
	return _tokens[index].text if index >= 0 and index < _tokens.size() else ""


static func _read_token(code: String, from: int) -> String:
	var end := from
	while end < code.length() and _is_word_character(code.unicode_at(end)):
		end += 1
	return code.substr(from, maxi(end - from, 1))


static func _is_word_character(code_point: int) -> bool:
	# Every non-ASCII character counts, because GDScript allows Unicode names.
	return code_point > 127 or WORD_CHARACTERS.contains(String.chr(code_point).to_lower())
