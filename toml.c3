module toml;

import std::io;
import std::collections::object @public;

import toml::parser @public;

faultdef INVALID_INPUT_FORMAT;

<* Bytes of the offending line kept in TomlParseError.snippet. *>
const TOML_ERROR_LEN = 80;

struct TomlParseError
{
	fault code;
	sz line;
	sz column;
	char[TOML_ERROR_LEN] snippet;
	sz snippet_len;
	sz caret_offset;
}

struct TomlData
{
	Allocator allocator;
	Object* table;
}

fn Object*? TomlData.get(&self, String dotted_keys) @operator([]) => @pool()
{
	String[] keys = dotted_keys.tsplit(".", 0);
	Object* value = self.table;
	foreach (key : keys)
	{
		value = value.get(key)!;
	}
	return value;
}

fn void TomlData.free(&self)
{
	if (self.table)
	{
		self.table.free();
		self.table = null;
	}
}

fn TomlData? from_file(String filename, Allocator allocator = mem, TomlParseError *error = null)
{
	File f = file::open(filename, "r")!;
	defer (void)f.close();
	return from_stream(&f, allocator, error)!;
}

fn TomlData? from_stream(InStream reader, Allocator allocator = mem, TomlParseError *error = null) => @pool()
{
	ByteWriter writer;
	io::copy_to(reader, writer.tinit())!;
	return from_string(writer.str_view(), allocator, error);
}

fn TomlData? from_string(String s, Allocator allocator = mem, TomlParseError *error = null)
{
	TomlParser p;
	p.init(s, allocator);
	Object*? table = p.toml();
	if (catch err = table)
	{
		if (error != null) *error = p.capture_error(err);
		return err~;
	}
	return {
		.table     = table,
		.allocator = allocator
	};
}

macro TomlData? parse(input, Allocator allocator = mem, TomlParseError *error = null)
{
	$switch $Typeof(input):
		$case InStream:
			return from_stream(input, allocator, error);
		$case DString:
			return from_string(input.str_view(), allocator, error);
		$case String:
			return from_string(input, allocator, error);
		$case char[]:
			return from_string((String)input[..], allocator, error);
		$default:
			return INVALID_INPUT_FORMAT~;
	$endswitch
}
macro TomlData? tparse(input, TomlParseError *error = null) => load(input, tmem, error);

fn Type? decode(TomlData toml_data) <Type>
{
	return toml_decode_to_type(Type, toml_data.table);
}
