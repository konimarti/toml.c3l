module toml::parser @private;

import toml;
import std::collections::object;
import std::collections::list;
import std::collections::map;

alias StringList = List {String};
// keyed by table address; a fault ends the parse, so no entry is read after its table is freed
alias TableStates = HashMap {uptr, TableState};

bitstruct TableState : char
{
	bool header;
	bool dotted;
	bool inline_table;
	bool array_table;
}

fn TableState TomlParser.state_of(&self, Object* table)
{
	return self.tables.get((uptr)table) ?? {};
}

fn void TomlParser.add_state(&self, Object* table, TableState state)
{
	*self.tables.get_or_create_ref((uptr)table) |= state;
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
