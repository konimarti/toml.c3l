module tomlv;

import std::io;
import std::collections::object;
import toml;
import toml::time;

<*
 The toml-test tagged JSON form of a parsed document; a null table prints as `{}`.
*>
struct TaggedJson (Printable)
{
	Object* table;
}

fn sz? TaggedJson.to_format(&self, Formatter* formatter) @dynamic
{
	Object* object = self.table;
	if (object == null) object = &object::NULL_OBJECT;
	return to_tagged_json(object, formatter);
}

fn String tescape_json(String s)
{
	DString buf = dstring::temp();
	foreach (c : s.to_temp_utf32()!!)
	{
		switch (c)
		{
			case '"':  buf.append_char('\\'); buf.append_char('"');
			case '\b': buf.append_char('\\'); buf.append_char('b');
			case '\n': buf.append_char('\\'); buf.append_char('n');
			case '\f': buf.append_char('\\'); buf.append_char('f');
			case '\r': buf.append_char('\\'); buf.append_char('r');
			case '\t': buf.append_char('\\'); buf.append_char('t');
			case '/':  buf.append_char('\\'); buf.append_char('/');
			case '\\': buf.append_char('\\'); buf.append_char('\\');
			default:
				// Encode to utf
				if (c <= 0x08 || (c >= 0x0A && c <= 0x1F) || c == 0x7F)
				{
					// Needs to be encoded
					Char16[2] tmp;
					Char16 *p = &tmp[0];
					conv::char32_to_utf16_unsafe(c, &p);
					buf.append_string(`\u`);
					buf.append_string(string::tformat("%04x", tmp[0]));
					if (tmp[1] > 0)
					{
						buf.append_string(`\u`);
						buf.append_string(string::tformat("%04x", tmp[1]));
					}
				}
				else
				{
					buf.append_char32(c);
				}
		}
	}
	return buf.str_view();
}

fn sz? to_tagged_json(Object *self, Formatter* formatter) => @pool()
{
	if (self.is_array()) return array_to_tagged_json(self, formatter);
	if (self.is_map()) return map_to_tagged_json(self, formatter);
	switch (self.type)
	{
		case void:
			return formatter.printf("{}")!;
		case void*:
			return formatter.printf("null")!;
		case String:
			if (try toml_date_time = time::parse(self.s))
			{
				switch (toml_date_time.kind)
				{
					case DATE_ONLY: return formatter.printf(`{"type":"date-local","value":"%s"}`, self.s)!;
					case TIME_ONLY: return formatter.printf(`{"type":"time-local","value":"%s"}`, self.s)!;
					case LOCAL_DATE_TIME: return formatter.printf(`{"type":"datetime-local","value":"%s"}`, self.s)!;
					case OFFSET_DATE_TIME: return formatter.printf(`{"type":"datetime","value":"%s"}`, self.s)!;
				}
			}
			else
			{
				return formatter.printf(`{"type":"string","value":"%s"}`, tescape_json(self.s))!;
			}
		case bool:
			return formatter.printf(`{"type":"bool","value":"%s"}`, self.b ? "true" : "false")!;
		default:
			switch (self.type.kind)
			{
				case SIGNED_INT:
					return formatter.printf(`{"type":"integer","value":"%d"}`, (int128)self.i)!;
				case UNSIGNED_INT:
					return formatter.printf(`{"type":"integer","value":"%d"}`, (uint128)self.i)!;
				case FLOAT:
					return formatter.printf(`{"type":"float","value":"%.16e"}`, (double)self.f)!;
				case ENUM:
					return formatter.printf("%d", self.i)!;
				default:
					return formatter.printf("<>")!;
			}
	}
}

fn sz? array_to_tagged_json(Object* self, Formatter* formatter)
{
	sz n = formatter.printf("[")!;
	foreach (i, element : self.array)
	{
		if (i > 0) n += formatter.printf(",")!;
		n += to_tagged_json(element, formatter)!;
	}
	n += formatter.printf("]")!;
	return n;
}

fn sz? map_to_tagged_json(Object* self, Formatter* formatter)
{
	sz n = formatter.printf("{")!;
	@stack_mem(1024; Allocator mem)
	{
		foreach (i, key : self.map.keys(mem))
		{
			if (i > 0) n += formatter.printf(",")!;
			n += formatter.printf(`"%s":`, tescape_json(key))!;
			n += to_tagged_json(self.map.get(key), formatter)!;
		}
	};
	n += formatter.printf("}")!;
	return n;
}
