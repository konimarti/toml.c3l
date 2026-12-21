module toml::parser @private;

import std::io;
import std::collections::object @public;
import toml;

const int MAX_NESTING = 100;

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

// array = array-open [ array-values ] ws-comment-newline array-close
// array-open = 0x5B ; [
// array-close = 0x5D ; ]
// array-values = ws-comment-newline val ws-comment newline array-sep array-values
// array-values = ws-comment-newline val ws-comment-newline [ array-sep ]
// array-sep = 0x2C ; ,
fn Object*? TomlParser.array(&self)
{
	// array-open
	self.accept('[');

	Object* arr = object::new_obj(self.allocator);
	defer catch arr.free();
	object::object_init_array_if_needed(arr);

	while LOOP: (1)
	{
		self.skip_ws_comment_newline()!;

		if (self.accept(']')) break LOOP;

		arr.push_object(self.value()!);

		self.skip_ws_comment_newline()!;

		switch (self.peek())
		{
			case ',': self.advance(); continue;
			case ']': self.advance(); break LOOP;
			default: return toml::SYNTAX~;
		}
	}

	return arr;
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
