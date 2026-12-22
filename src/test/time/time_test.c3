module toml::time_test;

import toml::time;

import std::io;
import std::time;

fn void test_parse_date_time() @test
{
	String s = "1996-12-19 16:39:57-08:00";
	TomlDateTime toml_dt = time::parse(s)!!;

	@pool()
	{
		String r = string::tformat("%s", toml_dt);
		assert(s == r, "got: '%s', want: '%s'", r, s);
	};

	DateTime dt = toml_dt.date_time()!!;
	assert(dt.year == 1996);
	assert(dt.month.ordinal + 1 == 12);
	assert(dt.day == 19);
	assert(dt.hour == 16);
	assert(dt.min == 39);
	assert(dt.sec == 57);
}

fn void test_parse_utc() @test
{
	String s = "1996-12-19 16:39:57Z";
	TomlDateTime toml_dt = time::parse(s)!!;

	@pool()
	{
		String r = string::tformat("%s", toml_dt);
		assert(s == r, "got: '%s', want: '%s'", r, s);
	};

	DateTime dt = toml_dt.date_time()!!;
	assert(dt.year == 1996);
	assert(dt.month.ordinal + 1 == 12);
	assert(dt.day == 19);
	assert(dt.hour == 16);
	assert(dt.min == 39);
	assert(dt.sec == 57);
}

fn void test_parse_utc_frac() @test
{
	String s = "1996-12-19 16:39:57.123456Z";
	TomlDateTime toml_dt = time::parse(s)!!;

	@pool()
	{
		String r = string::tformat("%s", toml_dt);
		assert(s == r, "got: '%s', want: '%s'", r, s);
	};

	DateTime dt = toml_dt.date_time()!!;
	assert(dt.usec == 123456, "got: %d", dt.usec);
}

fn void test_parse_date_only() @test
{
	String s = "1996-12-19";
	TomlDateTime toml_dt = time::parse(s)!!;

	@pool()
	{
		String r = string::tformat("%s", toml_dt);
		assert(s == r, "got: '%s', want: '%s'", r, s);
	};

	DateTime dt = toml_dt.date_time()!!;
	assert(dt.year == 1996);
	assert(dt.month.ordinal + 1 == 12);
	assert(dt.day == 19);
	assert(dt.hour == 0);
	assert(dt.min == 0);
	assert(dt.sec == 0);
}

fn void test_parse_time_only() @test
{
	String s = "16:39:57.999999";
	TomlDateTime toml_dt = time::parse(s)!!;

	@pool()
	{
		String r = string::tformat("%s", toml_dt);
		assert(s == r, "got: '%s', want: '%s'", r, s);
	};

	DateTime dt = toml_dt.date_time()!!;
	assert(dt.year == 0);
	assert(dt.month == JANUARY);
	assert(dt.day == 1);
	assert(dt.hour == 16);
	assert(dt.min == 39);
	assert(dt.sec == 57, "got: %d, but want: %d", dt.sec, 57);
	assert(dt.usec == 999999);
}

fn void test_is_date_time() @test
{
	String[*] no = { "abc", "a-b-c", "a:b", "1999", "16.40",
		"12345-01-01", "00-11-22", "1990-333-23", "1990-02-123" };
	foreach (t : no) assert(!@ok(time::parse(t)), "parsing '%s' should fail", t);

	String[*] yes = { "2002-02-10", "15:12:12" };
	foreach (t : yes) assert(@ok(time::parse(t)), "parsing '%s' should work", t);
}

fn void test_parse_rejects_malformed() @test
{
	String[*] bad = {
		"1979-05-27T", "1979-05-27T07:32", "1979-05-27 07:32:00+01", "1979-05-27 07:32:00+0100",
		"07:32:00.", "07:32:00Z", "1979-5-27", "1979-05-27x", "1979-05-27T07:32:00Zx",
	};
	foreach (t : bad) assert(!@ok(time::parse(t)), "parsing '%s' should fail", t);
}

fn void test_parse_fraction() @test
{
	TomlDateTime dt = time::parse("07:32:00.1234567891")!!;
	assert(dt.nanosecond == 123456789, "got: %d", dt.nanosecond);
	dt = time::parse("07:32:00.5")!!;
	assert(dt.nanosecond == 500000000, "got: %d", dt.nanosecond);
}

fn void test_parse_rejects_out_of_range() @test
{
	String[*] bad = {
		"1979-02-30", "1979-02-29", "1900-02-29", "1979-04-31", "1979-13-01", "1979-00-10", "1979-05-00",
		"25:00:00", "07:60:00", "07:32:61", "1979-05-27T07:32:00+24:00", "1979-05-27T07:32:00-23:60",
	};
	foreach (t : bad) assert(!@ok(time::parse(t)), "parsing '%s' should fail", t);
}

fn void test_parse_accepts_limits() @test
{
	String[*] good = {
		"2000-02-29", "1976-02-29", "1979-04-30", "1979-12-31", "23:59:59", "07:32:60",
		"1979-05-27T07:32:00+23:59", "1979-05-27T07:32:00-00:00", "1979-05-27t07:32:00z", "0000-01-01", "9999-12-31",
	};
	foreach (t : good) assert(@ok(time::parse(t)), "parsing '%s' should work", t);
}

fn void test_parse_trims() @test
{
	assert(@ok(time::parse(" 1979-05-27 \n")));
	assert(@ok(time::parse("\t07:32:00\r\n")));
}

fn void check_instant(String text, int hour, int min, DateTime utc) @local
{
	DateTime dt = time::parse(text)!!.date_time()!!;
	assert(dt.hour == hour && dt.min == min, "%s: got %d:%d", text, dt.hour, dt.min);
	assert(dt.time == utc.time, "%s: wrong instant", text);
}

fn void test_offset_keeps_fields_and_instant() @test
{
	check_instant("1979-05-27T07:32:00-07:00", 7, 32, datetime::at(1979, MAY, 27, 14, 32, 0, 0));
	check_instant("1979-05-27T07:32:00+05:30", 7, 32, datetime::at(1979, MAY, 27, 2, 2, 0, 0));
	check_instant("1979-05-27T07:32:00Z", 7, 32, datetime::at(1979, MAY, 27, 7, 32, 0, 0));
	check_instant("1979-05-27T07:32:00+14:00", 7, 32, datetime::at(1979, MAY, 26, 17, 32, 0, 0));
	check_instant("1979-05-27T07:32:00-12:00", 7, 32, datetime::at(1979, MAY, 27, 19, 32, 0, 0));
}

fn void test_offset_out_of_range_faults() @test
{
	String[3] inputs = { "1979-05-27T07:32:00+23:00", "1979-05-27T07:32:00-12:30", "1979-05-27T07:32:00+14:01" };
	foreach (text : inputs)
	{
		test::@check(@catch(time::parse(text)!!.date_time()) == types::VALUE_OUT_OF_RANGE, "%s", text);
	}
}

fn void test_local_forms_unchanged() @test
{
	DateTime local = time::parse("1979-05-27T07:32:00")!!.date_time()!!;
	assert(local.hour == 7 && local.min == 32 && local.time == datetime::at(1979, MAY, 27, 7, 32, 0, 0).time);
	DateTime date = time::parse("1979-05-27")!!.date_time()!!;
	assert(date.hour == 0 && date.day == 27);
	DateTime clock = time::parse("07:32:00")!!.date_time()!!;
	assert(clock.hour == 7 && clock.min == 32);
}

fn void test_leap_second_faults() @test
{
	String[2] inputs = { "07:32:60", "1979-05-27T07:32:60Z" };
	foreach (text : inputs)
	{
		test::@check(@ok(time::parse(text)), "%s", text);
		test::@check(@catch(time::parse(text)!!.date_time()) == types::VALUE_OUT_OF_RANGE, "%s", text);
	}
}
