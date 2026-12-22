module toml::error_test;

import toml;
import std::io;
import std::collections::object;

fn void check(String input, fault expected) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();

	TomlParseError error;
	Object*? data = toml::parse(&tracker, input, &error);
	if (catch err = data)
	{
		test::eq(err, expected);
		test::eq(error.code, expected);
		test::eq(tracker.allocation_count(), (sz)0);
		return;
	}
	data.free();
	test::@check(false, "expected a fault for %s", input);
}

fn void test_syntax_fault() @test
{
	check("a", toml::SYNTAX);
	check("a = ", toml::SYNTAX);
	check("a = \"open", toml::SYNTAX);
	check("a = [1 2]", toml::SYNTAX);
	check("[t", toml::SYNTAX);
	check("a = 01", toml::SYNTAX);
	check("a = 2021-13-01", toml::SYNTAX);
	check("a = 9223372036854775808999999999999999999999999999", toml::OUT_OF_RANGE);
}

fn void test_impossible_date_time() @test
{
	check("a = 1979-04-31", toml::SYNTAX);
	check("a = 1979-02-29", toml::SYNTAX);
	check("a = 1979-05-27T07:32:00+24:00", toml::SYNTAX);
	check("a = 1979-05-27T07:32:00-23:60", toml::SYNTAX);
}

fn void test_duplicate_key_fault() @test
{
	check("a = 1\na = 2", toml::DUPLICATE_KEY);
	check("[t]\n[t]", toml::DUPLICATE_KEY);
	check("a = {b = 1}\n[a.c]", toml::DUPLICATE_KEY);
}

fn void test_invalid_utf8_fault() @test
{
	char[] bad_string = { 'a', ' ', '=', ' ', '"', 0xFF, '"' };
	char[] bad_comment = { '#', ' ', 0xC3, '\n' };
	check((String)bad_string, toml::INVALID_UTF8);
	check((String)bad_comment, toml::INVALID_UTF8);
	check("a = \"\\uD800\"", toml::INVALID_UTF8);
	check("a = \"\x01\"", toml::SYNTAX);
}

fn void test_lone_continuation_byte() @test
{
	char[] in_comment = { '#', ' ', 0x80, '\n' };
	char[] in_trailing_comment = { 'a', ' ', '=', ' ', '1', ' ', '#', 0xBF };
	char[] in_basic = { 'a', ' ', '=', ' ', '"', 0x80, '"' };
	char[] in_literal = { 'a', ' ', '=', ' ', '\'', 0xBF, '\'' };
	check((String)in_comment, toml::INVALID_UTF8);
	check((String)in_trailing_comment, toml::INVALID_UTF8);
	check((String)in_basic, toml::INVALID_UTF8);
	check((String)in_literal, toml::INVALID_UTF8);
}

fn void test_escape_at_end_of_input() @test
{
	check("a = \"x\\", toml::SYNTAX);
	check("a = \"\\", toml::SYNTAX);
	check("a = \"\\u00", toml::SYNTAX);
	check("a = \"\\U0000", toml::SYNTAX);
	check("a = \"\"\"x\\", toml::SYNTAX);
	check("a = \"\"\"x\\u00", toml::SYNTAX);
}

fn void test_unicode_escape_out_of_range() @test
{
	check("a = \"\\U00110000\"", toml::INVALID_UTF8);
	check("a = \"\\U80000000\"", toml::INVALID_UTF8);
	check("a = \"\\UFFFFFFFF\"", toml::INVALID_UTF8);
}

fn void test_every_string_prefix() @test
{
	String doc = "a = \"x\\ty\\u00e9\\U000003B4\"\nb = \"\"\"l1\\\n  l2\\u00e9\"\"\"\nc = 'lit'\n";
	for (usz length = 0; length <= doc.len; length++)
	{
		TrackingAllocator tracker;
		tracker.init(mem);
		defer tracker.free();
		Object*? data = toml::parse(&tracker, doc[:length]);
		if (catch err = data)
		{
			test::@check(err == toml::SYNTAX || err == toml::INVALID_UTF8, "prefix %d: %s", length, err);
		}
		else
		{
			data.free();
		}
		test::eq(tracker.allocation_count(), (sz)0);
	}
}
