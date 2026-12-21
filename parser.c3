module toml::parser @private;

import toml;
import std::collections::object;
import std::collections::list;
import std::collections::map;

alias StringList = List {String};
// keyed by table address; a fault ends the parse, so no entry is read after its table is freed
alias TableStates = HashMap {uptr, TableState};

struct TomlCursor
{
	String input;
	sz pos;
}

fn void TomlCursor.init(&self, String input)
{
	*self = { .input = input, .pos = 0 };
}

fn bool TomlCursor.at_end(&self, sz offset = 0) => self.pos + offset >= self.input.len;


fn char TomlCursor.peek_at(&self, sz offset) => self.at_end(offset) ? '\0' : self.input[self.pos + offset];
fn char TomlCursor.peek(&self) @inline => self.peek_at(0);

<*
 @require !self.at_end() : "advance past end of input"
*>
fn char TomlCursor.advance(&self)
{
	return self.input[self.pos++];
}

fn bool TomlCursor.accept(&self, char c)
{
	if (self.peek() != c) return false;
	self.advance();
	return true;
}

fn void? TomlCursor.expect(&self, char c)
{
	if (!self.accept(c)) return toml::SYNTAX~;
}

fn sz TomlCursor.mark(&self) => self.pos;

<*
 @require mark <= self.pos
*>
fn void TomlCursor.rewind(&self, sz mark)
{
	self.pos = mark;
}

<*
 @require mark <= self.pos
*>
fn String TomlCursor.since(&self, sz mark) @inline => self.input[mark:self.pos - mark];

fn String TomlCursor.remaining(&self) @inline => self.input[self.pos..];

const TOML_ERROR_WINDOW = toml::TOML_ERROR_LEN / 2;

fn TomlParseError TomlCursor.capture_error(&self, fault code)
{
	sz line = 1;
	sz line_start = 0;
	foreach (i, c : self.input[:self.pos])
	{
		if (c != '\n') continue;
		line++;
		line_start = i + 1;
	}
	TomlParseError err = { .code = code, .line = line, .column = self.pos - line_start + 1 };

	sz line_end = self.input.len - 1;
	if (try idx = self.input[line_start..].index_of_char('\n')) line_end = line_start + idx;

	sz display_start = line_start;
	if (self.pos > TOML_ERROR_WINDOW && self.pos - TOML_ERROR_WINDOW > line_start)
	{
		display_start = self.pos - TOML_ERROR_WINDOW;
	}

	sz display_end = line_end;
	if (self.pos + TOML_ERROR_WINDOW < line_end) display_end = self.pos + TOML_ERROR_WINDOW;

	String slice = self.input[display_start..display_end].trim_right();
	err.snippet_len = slice.len > toml::TOML_ERROR_LEN ? toml::TOML_ERROR_LEN : slice.len;
	for (sz i = 0; i < err.snippet_len; i++)
	{
		err.snippet[i] = slice[i];
	}
	err.caret_offset = self.pos - display_start;

	return err;
}

const int MAX_NESTING = 100;

bitstruct TableState : char
{
	bool header;
	bool dotted;
	bool inline_table;
	bool array_table;
}

struct TomlParser
{
	inline TomlCursor cursor;
	Allocator allocator;
	Object* current_table;
	TableStates tables;
	int depth;
}

fn TableState TomlParser.state_of(&self, Object* table)
{
	return self.tables.get((uptr)table) ?? {};
}

fn void TomlParser.add_state(&self, Object* table, TableState state)
{
	*self.tables.get_or_create_ref((uptr)table) |= state;
}

fn TomlParser* TomlParser.init(&self, String s, Allocator allocator)
{
	*self = { .allocator = allocator };
	self.cursor.init(s);
	return self;
}

fn bool is_ws(char c) => (c == 0x20 || c == 0x09);

// newline =  x0A     ; LF
// newline =/ x0D.0A  ; CRLF
// fn bool is_newline(char c) => (c == 0x0A || c == 0x0D);
fn bool is_lf(char c) => c == 0x0A;

// if CR, then a LF must follow!
fn bool is_cr(char c) => c == 0x0D;

// incomplete implementation of non_ascii; you still not to verify that the
// actual codepoint is a scalar unicode
fn bool non_ascii(char c) => (c >= 0x80);

// Note that the specs says that 0x7f should be allowed as non-eol; but the
// tomltest suite records it as invalid; follow the testsuite.
fn bool non_eol(char c)
{
	return (c == 0x09 || (c >= 0x20 && c < 0x7F) || non_ascii(c));
}

fn bool is_unquoted_key(char c)
{
	return (c.is_alpha() || c.is_digit() || c == '-' || c == '_');
}

fn void? TomlParser.skip_ws(&self)
{
	while (is_ws(self.peek())) self.advance();
}

// comment = comment-start-symbol *non-eol
// comment-start-symboel = #
// non-eol =  0x09 / 0x20 - 0x7f / non-ascii
// non-ascii = 0x80 - D7FF/ 0xE000 - 10FFFF
fn void? TomlParser.skip_comment(&self)
{
	if (!self.accept('#')) return;

	char c;
	while (non_eol(c = self.peek()))
	{
		// non-ascii
		if (is_unicode(c))
		{
			Char32 codepoint = self.scan_unicode()!;
			if (!is_non_ascii(codepoint)) return toml::INVALID_UTF8~;
		}
		// non-eol
		else
		{
			self.advance();
		}
	}
}

// sw-comment-newline = *( wschar / [comment ] newline )
fn void? TomlParser.skip_ws_comment_newline(&self)
{
	while LOOP: (1)
	{
		char c = self.peek();
		switch
		{
			case is_ws(c):
				self.skip_ws()!;
			case c == '#':
				self.skip_comment()!;
			case is_lf(c):
				self.advance();
			case is_cr(c):
				self.advance();
				if (!is_lf(self.peek())) return toml::SYNTAX~;
				self.advance();
			default:
				break LOOP;
		}
	}
}

// inline-table = inline-table-open [ inline-table-keyvals ] inline-table-close
// inline-table-open = '{' ws
// inline-table-close = ws '}'
// inline-table-sep = ws ',' ws
// inline-table-keyvals = keyval [ inline-table-sep inline-table-keyvals ]
fn Object*? TomlParser.inline_table(&self)
{
	self.accept('{');

	self.skip_ws()!;

	if (self.peek() == ',') return toml::SYNTAX~;

	Object* table = object::new_obj(self.allocator);
	defer catch table.free();
	while INLINE_TABLE: (1)
	{
		self.keyval(table)!;

		// Read inline-table-sep
		self.skip_ws()!;

		if (self.accept(','))
		{
			self.skip_ws()!;
			switch (self.peek())
			{
				case ',':
				case '}':
					return toml::SYNTAX~;
			}
			continue;
		}

		break INLINE_TABLE;
	}

	if (!self.accept('}'))
	{
		return toml::SYNTAX~;
	}

	// Store inline table
	self.add_state(table, { .inline_table = true });

	return table;
}

fn void? TomlParser.enter_nested(&self)
{
	if (self.depth >= MAX_NESTING) return toml::SYNTAX~;
	self.depth++;
}

fn Object*? TomlParser.value(&self)
{
	switch (self.peek())
	{
		case '"':
		case '\'':
			return self.string()!;
		case '[':
			self.enter_nested()!;
			defer self.depth--;
			return self.array();
		case '{':
			self.enter_nested()!;
			defer self.depth--;
			return self.inline_table();
		default:
			return self.bare_value();
	}
}

<* A boolean, number or date-time. Date-times are stored as the text written in the document. *>
fn Object*? TomlParser.bare_value(&self)
{
	sz start = self.mark();
	Scalar scalar = read_bare_value(&self.cursor)!;
	switch (scalar.type)
	{
		case BOOLEAN: return object::new_bool(scalar.boolean);
		case INTEGER: return object::new_int(self.allocator, scalar.integer);
		case FLOAT: return object::new_float(self.allocator, scalar.float64);
		case DATETIME: return object::new_string(self.allocator, self.since(start));
	}
}

// key = simple-key / dotted-key
// simple-key = quoted-key / unquoted-key
//
// unquoted-key = 1*( ALPHA / DIGIT / 0x2d / 0x5F); A-Z / a-z / 0-9 / - / _
// quoted-key = basic-string / literal-string
// dotted-key = simple-key 1*( dot-sep simple-key )
//
// Returns true when keys were parsed.
fn bool? TomlParser.key(&self, StringList *list)
{
	String text;
	Object *s;

	while (1)
	{
		self.skip_ws()!;
		if (list.len() >= MAX_NESTING) return toml::SYNTAX~;

		if (self.accept('"'))
		{
			// quoted-key: basic-string
			s = self.basic_string()!;
			list.push(s.s.copy(list.allocator));
			s.free();
		}
		else if (self.accept('\''))
		{
			// quoted-key: literal-string
			s = self.literal_string()!;
			list.push(s.s.copy(list.allocator));
			s.free();
		}
		else
		{
			sz key_start = self.mark();

			// unquoted-key
			while (is_unquoted_key(self.peek())) self.advance();

			String key = self.since(key_start);
			if (key.len == 0) return list.is_empty() ? false : toml::SYNTAX~;

			list.push(key.copy(list.allocator));
		}

		self.skip_ws()!;

		if (!self.accept('.')) return !list.is_empty();
	}
}

fn void? TomlParser.insert(&self, Object *table, StringList k, Object* v)
{
	String key = k.pop()!;
	Object* target = self.create_table(k, table, false, true)!;
	if (!target.is_keyable())
	{
		return toml::DUPLICATE_KEY~;
	}
	if (target.has_key(key))
	{
		return toml::DUPLICATE_KEY~;
	}
	else if (self.state_of(target).inline_table)
	{
		return toml::DUPLICATE_KEY~;
	}
	else if (self.state_of(target).array_table)
	{
		return toml::DUPLICATE_KEY~;
	}
	target.set(key, v);
}

// keyval = key keyval-sep val
// keyval-sep = ws '=' ws
fn void? TomlParser.keyval(&self, Object *current_table) => @pool()
{
	StringList key;
	key.tinit(4);

	// parse key
	if (!self.key(&key)!) return;

	// consume ws '=' ws
	self.skip_ws()!;
	if (!self.accept('='))
	{
		return toml::SYNTAX~;
	}
	self.skip_ws()!;

	// every part of a dotted key is a table level
	int levels = (int)key.len() - 1;
	self.depth += levels;
	defer self.depth -= levels;
	if (self.depth > MAX_NESTING) return toml::SYNTAX~;

	// parse value
	Object* val = self.value()!;
	defer catch val.free();

	self.insert(current_table, key, val)!;
}

// A path goes through a table, or through the last element of an array of tables
fn Object*? TomlParser.enter(&self, Object* table)
{
	if (!table.is_keyable())
	{
		if (!self.state_of(table).array_table) return toml::DUPLICATE_KEY~;
		table = table.get_at(table.get_len() - 1);
	}
	if (self.state_of(table).inline_table) return toml::DUPLICATE_KEY~;
	return table;
}

// A header may only reopen what a path created: a table that no header or dotted key
// defined, or an array of tables for [[...]]
fn void? TomlParser.check_header_target(&self, Object* existing, bool array_of_table)
{
	TableState state = self.state_of(existing);
	if (array_of_table)
	{
		if (!state.array_table) return toml::SYNTAX~;
		return;
	}
	if (!existing.is_keyable() || state.header || state.dotted || state.inline_table || state.array_table)
	{
		return toml::DUPLICATE_KEY~;
	}
}

fn Object*? TomlParser.create_table(&self, StringList tables, Object *cur, bool array_of_table, bool save_implicit)
{
	foreach (i, table : tables)
	{
		if (save_implicit && self.state_of(cur).array_table) return toml::DUPLICATE_KEY~;
		cur = self.enter(cur)!;

		if (!save_implicit && i == tables.len() - 1 && cur.has_key(table))
		{
			self.check_header_target(cur.get(table)!!, array_of_table)!;
		}
		cur = cur.get_or_create_obj(table);

		if (save_implicit)
		{
			self.add_state(cur, { .dotted = true });

			if (self.state_of(cur).header)
			{
				return toml::SYNTAX~;
			}
		}
	}

	if (array_of_table)
	{
		if (!cur.is_indexable())
		{
			return toml::SYNTAX~;
		}

		if (cur.get_len() == 0)
		{
			self.add_state(cur, { .array_table = true });
		}

		cur.push_object(object::new_obj(self.allocator));

		return cur.get_at(cur.get_len() - 1);
	}

	return cur;
}

// table = std-table / array-table
//
// std-table = std-table-open key std-table-close
//
// std-table-open = '[' ws
// std-table-close = ws ']'
//
// array-table = array-table-open key array-table-close
//
// array-table-open = '[[' ws
// array-table-close = ws ']]' ws
fn Object*? TomlParser.table(&self, Object *obj) => @pool()
{
	self.accept('[');

	bool array_of_table = self.accept('[');

	self.skip_ws()!;

	StringList key;
	key.tinit(4);

	if (!self.key(&key)!)
	{
		return toml::SYNTAX~;
	}

	Object *cur = self.create_table(key, obj, array_of_table, false)!;

	self.skip_ws()!;

	if (!self.accept(']'))
	{
		return toml::SYNTAX~;
	}

	if (array_of_table && !self.accept(']'))
	{
		return toml::SYNTAX~;
	}

	if (!array_of_table) self.add_state(cur, { .header = true });

	return cur;
}

// expression =  ws [ comment ]
// expression =/ ws keyval ws [ comment ]
// expression =/ ws table ws [ comment ]
fn void? TomlParser.expression(&self, Object *obj)
{
	self.skip_ws()!;
	self.skip_comment()!;

	if (self.peek() == '[')
	{
		self.current_table = self.table(obj)!;
	}
	else
	{
		self.keyval(self.current_table)!;
	}


	self.skip_ws()!;
	self.skip_comment()!;
}

// toml = expression *( newline expression )
// newline =  0x0A
// newline =/ 0x0D.0x0A
fn Object*? TomlParser.toml(&self) => @pool()
{
	Object* root = object::new_obj(self.allocator);
	defer catch root.free();

	self.current_table = root;

	self.tables.tinit();

	int max_lines = int::max;
	while LOOP: (max_lines--)
	{
		self.expression(root)!;

		if (self.accept('\r'))
		{
			if (self.at_end() || self.peek() != '\n')
			{
				return toml::SYNTAX~;
			}
		}

		if (!self.accept('\n'))
		{
			if (self.at_end()) break LOOP;
			return toml::SYNTAX~;
		}
	}
	return root;
}
