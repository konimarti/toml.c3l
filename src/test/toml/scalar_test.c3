module toml::scalar_test;

import toml;
import std::io;
import std::math;
import std::collections::object;

const fault[*] PUBLIC_FAULTS = { toml::SYNTAX, toml::DUPLICATE_KEY, toml::INVALID_UTF8, toml::OUT_OF_RANGE };

fn Object* value_of(Object* data, String key) @local => data.get(key)!!;

fn Object* parse_ok(String input, Allocator allocator) @local
{
	TomlParseError error;
	Object*? data = toml::parse(allocator, input, &error);
	if (catch err = data) test::@check(false, "%s: line %d column %d: %s", input, error.line, error.column, err);
	return data!!;
}

fn void check_syntax(String input) @local => check_fault(input, toml::SYNTAX);

fn void check_valid(String input) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object*? data = toml::parse(&tracker, input);
	test::@check(@ok(data), "%s", input);
	if (try data) data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void check_fault(String input, fault expected) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	TomlParseError error;
	Object*? data = toml::parse(&tracker, input, &error);
	if (catch err = data)
	{
		test::@check(err == expected, "%s: got %s", input, err);
		test::eq(tracker.allocation_count(), (sz)0);
		return;
	}
	data.free();
	test::@check(false, "expected a fault for %s", input);
}

fn void test_bare_values() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object* data = parse_ok(
		"t = true\nf = false\ni = -17\nh = 0xDEAD_beef\no = 0o755\nb = 0b1101\nfl = 6.626e-34\nu = 224_617.445_991\nz = +inf\n",
		&tracker);
	test::eq(value_of(data, "t").b, true);
	test::eq(value_of(data, "f").b, false);
	test::eq((long)value_of(data, "i").i, -17L);
	test::eq((long)value_of(data, "h").i, 0xDEADBEEFL);
	test::eq((long)value_of(data, "o").i, 493L);
	test::eq((long)value_of(data, "b").i, 13L);
	test::eq((double)value_of(data, "fl").f, 6.626e-34);
	test::eq((double)value_of(data, "u").f, 224617.445991);
	test::@check(math::is_inf((double)value_of(data, "z").f));
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_date_time_text() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object* data = parse_ok(
		"a = 1979-05-27 \nb = 1979-05-27 07:32:00 # c\nc = [1979-05-27 , 07:32:00\t, 1979-05-27T07:32:00Z ]\n"
		"d = {e = 1979-05-27 }\n",
		&tracker);
	test::eq(value_of(data, "a").s, (String)"1979-05-27");
	test::eq(value_of(data, "b").s, (String)"1979-05-27 07:32:00");
	Object* c = value_of(data, "c");
	test::eq(c.get_string_at(0)!!, (String)"1979-05-27");
	test::eq(c.get_string_at(1)!!, (String)"07:32:00");
	test::eq(c.get_string_at(2)!!, (String)"1979-05-27T07:32:00Z");
	test::eq(value_of(data, "d").get_string("e")!!, (String)"1979-05-27");
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_malformed_bare_values() @test
{
	foreach (token : (String[]){
		"1.", ".5", "1.e5", "01.5", "1__0", "_1", "1_", "0x_1", "+0x1", "1e", "1e+", "1e_5", "1_.5", "1._5",
		"01", "+01", "00", "0x", "0o8", "0b2", "0X1F", "1.5.5", "INF", "nan1", "inf1", "truex", "True", "tru", "falsey",
		"1979-5-27", "1979-05-27T", "1979-05-27 07", "07:32", "12:00:00.", "1979-13-01", "1979-02-30", "25:00:00",
		"07:60:00", "1979-05-27T07:32:00+24:00", "x", "-", "+", "1-2", "1:2",
	})
	{
		check_syntax(string::tformat("a = %s", token));
		check_syntax(string::tformat("a = [%s]", token));
		check_syntax(string::tformat("a = {b = %s}", token));
	}
	check_syntax("a = ");
	check_syntax("a =");
}

fn void test_date_time_control_bytes() @test
{
	foreach (token : (String[]){ "1979-05-27\v", "1979-05-27\f", "07:32:00\v", "07:32:00\f", "1979-05-27T07:32:00Z\f" })
	{
		check_syntax(string::tformat("a = %s", token));
		check_syntax(string::tformat("a = [%s]", token));
		check_syntax(string::tformat("a = {b = %s}", token));
	}
}

fn void test_long_integer() @test
{
	char[] doc = mem::new_array(char, 1_000_004);
	defer free(doc);
	doc[:4] = ((char[])"a = ")[..];
	doc[4..] = '1';
	check_fault((String)doc, toml::OUT_OF_RANGE);
}

fn void test_float_out_of_range() @test
{
	char[] doc = mem::new_array(char, 1_000_006);
	defer free(doc);
	doc[:4] = ((char[])"a = ")[..];
	doc[4..^3] = '1';
	doc[^2..] = ((char[])".0")[..];
	check_fault((String)doc, toml::OUT_OF_RANGE);
}

fn void test_long_float_parses() @test
{
	char[] doc = mem::new_array(char, 1_000_006);
	defer free(doc);
	doc[:6] = ((char[])"a = 0.")[..];
	doc[6..] = '1';
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object* data = parse_ok((String)doc, &tracker);
	test::@check(math::abs((double)value_of(data, "a").f - 1.0 / 9) < 1e-12);
	data.free();

	char[] separated = mem::new_array(char, 6 + 2_000_000);
	defer free(separated);
	separated[:6] = ((char[])"a = 0.")[..];
	for (usz i = 6; i < separated.len; i += 2)
	{
		separated[i] = '1';
		separated[i + 1] = '_';
	}
	separated[^1] = '1';
	data = parse_ok((String)separated, &tracker);
	test::@check(math::abs((double)value_of(data, "a").f - 1.0 / 9) < 1e-12);
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_float_with_separators() @test
{
	char[] doc = mem::new_array(char, 6 + 10_000);
	defer free(doc);
	doc[:6] = ((char[])"a = 0.")[..];
	for (usz i = 6; i < doc.len; i += 2)
	{
		doc[i] = '1';
		doc[i + 1] = '_';
	}
	doc[^1] = '1';
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object* data = parse_ok((String)doc, &tracker);
	test::@check(math::abs((double)value_of(data, "a").f - 1.0 / 9) < 1e-12);
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_fault_column() @test
{
	String[3] inputs = { "a = 01", "a = [1, 2x]", "a = {b = 1.}" };
	sz[3] columns = { 5, 9, 10 };
	foreach (i, input : inputs)
	{
		TomlParseError error;
		Object*? data = toml::parse(mem, input, &error);
		test::@check(@catch(data) == toml::SYNTAX);
		test::eq(error.line, (sz)1);
		test::eq(error.column, columns[i]);
	}
}

const String ALL_FORMS = "t = true\nf = false\ni = [-17, +0, 1_000]\nh = 0xDEAD_beef\no = 0o755\nb = 0b1101\n"
	"fl = {x = 6.626e-34, y = -2E+2, z = 224_617.445_991}\nn = [inf, -inf, nan]\n"
	"d = [1979-05-27, 07:32:00.5, 1979-05-27 07:32:00, 1979-05-27T07:32:00-08:00, 1979-05-27 07:32:00Z]\n";

fn void test_every_prefix() @test
{
	for (usz length = 0; length <= ALL_FORMS.len; length++)
	{
		TrackingAllocator tracker;
		tracker.init(mem);
		defer tracker.free();
		Object*? data = toml::parse(&tracker, ALL_FORMS[:length]);
		if (catch err = data)
		{
			bool known = false;
			foreach (f : PUBLIC_FAULTS) known = known || f == err;
			test::@check(known, "prefix %d: %s", length, err);
		}
		else
		{
			data.free();
		}
		test::eq(tracker.allocation_count(), (sz)0);
	}
}

fn void test_integer_limits() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object* data = parse_ok(
		"max = 9223372036854775807\nmin = -9223372036854775808\nhex = 0x7fffffffffffffff\nzero = -0\n", &tracker);
	test::eq((long)value_of(data, "max").i, long::max);
	test::eq((long)value_of(data, "min").i, long::min);
	test::eq((long)value_of(data, "hex").i, long::max);
	test::eq((long)value_of(data, "zero").i, 0L);
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_integer_overflow() @test
{
	foreach (token : (String[]){
		"9223372036854775808", "-9223372036854775809", "18446744073709551615", "18446744073709551616",
		"0x8000000000000000", "0xffffffffffffffff", "0o1777777777777777777777", "0b1111111111111111111111111111111111111111111111111111111111111111",
		"340282366920938463463374607431768211456", "999999999999999999999999999999999999999",
		"0o1000000000000000000000", "0b10000000000000000000000000000000000000000000000000000000000000000", "1e400", "-1e400", "-6e991",
	})
	{
		check_fault(string::tformat("a = %s", token), toml::OUT_OF_RANGE);
	}
}

fn void test_number_limits_parse() @test
{
	foreach (token : (String[]){ "9223372036854775807", "-9223372036854775808", "1.7976931348623157e308", "1e-400" })
	{
		check_valid(string::tformat("a = %s", token));
	}
}
