module toml;

import std::io;
import std::collections::object @public;

import toml::parser @public;

<*
 Parse a TOML document into a dynamic tree. Free it with `Object.free`.
 @param allocator : "The allocator for the tree"
 @param error : "Receives the position of the first error"
*>
fn Object*? parse(Allocator allocator, String s, TomlParseError* error = null)
{
	TomlParser p;
	p.init(s, allocator);
	Object*? root = p.toml();
	if (catch err = root)
	{
		if (error != null) *error = p.capture_error(err);
		return err~;
	}
	return root;
}

<*
 Parse a TOML document into a tree on `tmem`.
*>
fn Object*? tparse(String s, TomlParseError* error = null) => parse(tmem, s, error);

<*
 Read an InStream fully and parse it. The read buffer is freed before returning.
*>
fn Object*? load(Allocator allocator, InStream s, TomlParseError* error = null)
{
	ByteWriter writer;
	writer.init(allocator);
	defer (void)writer.destroy();
	io::copy_to(s, &writer)!;
	return parse(allocator, writer.str_view(), error);
}

<*
 Read an InStream fully and parse it into a tree on `tmem`.
*>
fn Object*? tload(InStream s, TomlParseError* error = null) => load(tmem, s, error);

<*
 Look up a value by dotted keys, e.g. `fruit.color`.
 @return? NOT_FOUND
*>
fn Object*? get(Object* root, String dotted_keys) => @pool()
{
	String[] keys = dotted_keys.tsplit(".", 0);
	Object* value = root;
	foreach (key : keys)
	{
		if (!value.is_keyable()) return NOT_FOUND~;
		value = value.get(key)!;
	}
	return value;
}
