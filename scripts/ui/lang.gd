class_name Lang
extends RefCounted
## Languages. The game is written in Portuguese (Brazil); the English texts
## are in resources/i18n/en.json (Portuguese text -> English text), kept
## complete by tools/i18n.py.
##
## Labels, buttons, tabs and menus translate their own text. A text built
## from values goes through Lang.fmt, which translates the template first.
## Messages that travel over the network go as a template plus values
## (Lang.pack), so that each player reads them in their own language.

const LANGUAGES := {"pt_BR": "Português (Brasil)", "en": "English"}
const EN_PATH := "res://resources/i18n/en.json"
## Starts a packed message. A control character: it cannot be typed in chat.
const PACK_MARK := "\u001e"
const MAX_PACK := 2000

static var _en: Translation = null
static var _en_added := false
static var current := "pt_BR"


## Switches the language of the whole game. The English table is only added
## while English is in use: the engine falls back to it otherwise.
static func apply(code: String) -> void:
	if not LANGUAGES.has(code):
		code = "pt_BR"
	current = code
	if code == "en":
		if _en == null:
			_en = load_table(EN_PATH, "en")
		if _en != null and not _en_added:
			TranslationServer.add_translation(_en)
			_en_added = true
	elif _en_added:
		TranslationServer.remove_translation(_en)
		_en_added = false
	TranslationServer.set_locale(code)


static func load_table(path: String, locale: String) -> Translation:
	if not FileAccess.file_exists(path):
		push_warning("Lang: %s not found" % path)
		return null
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary:
		push_warning("Lang: %s is not a JSON object" % path)
		return null
	var t := Translation.new()
	t.locale = locale
	for k in d:
		t.add_message(str(k), str(d[k]))
	return t


## The text in the current language (the text itself if it has no translation).
static func t(text: String) -> String:
	return String(TranslationServer.translate(text))


## A text built from a template and values. Values are shown as they are,
## except an Array, which is a translatable piece: [text] or
## [template, values...] (the name of a creature, a nested message).
static func fmt(template: String, args: Array = []) -> String:
	var vals := []
	for a in args:
		if a is Array:
			vals.append(fmt(str(a[0]), a.slice(1)) if not a.is_empty() else "")
		else:
			vals.append(a)
	var tt := t(template)
	if vals.is_empty():
		return tt
	if _slots(tt) != vals.size():
		tt = template   # a broken translation must not break the message
		if _slots(tt) != vals.size():
			return tt   # nor a call with the wrong number of values
	return tt % vals


## How many values a template takes.
static func _slots(template: String) -> int:
	return template.count("%") - template.count("%%") * 2


## A message to send to other players: they read it in their own language.
static func pack(template: String, args: Array = []) -> String:
	return PACK_MARK + JSON.stringify([template, args])


## A message received from another player or the host: packed messages are
## put together in this player's language, plain ones are translated if
## they are a known text.
static func unpack(text: String) -> String:
	if not text.begins_with(PACK_MARK):
		return t(text)
	if text.length() > MAX_PACK:
		return ""
	var json := JSON.new()   # an instance: a broken message is not logged as an engine error
	if json.parse(text.substr(PACK_MARK.length())) != OK:
		return ""
	var d = json.data
	if not d is Array or d.size() != 2 or not d[0] is String or not d[1] is Array:
		return ""
	return fmt(d[0], _whole_numbers(d[1]))


## JSON brings every number back as a float: 3.0 would show as "3.0".
static func _whole_numbers(a: Array) -> Array:
	var out := []
	for v in a:
		if v is float and v == floorf(v) and absf(v) < 1e15:
			out.append(int(v))
		elif v is Array:
			out.append(_whole_numbers(v))
		else:
			out.append(v)
	return out
