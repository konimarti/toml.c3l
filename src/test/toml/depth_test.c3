module toml::depth_test;

import toml;
import std::collections::object;

const int LIMIT = 100;

fn String nest(String open, String close, int depth, String inner = "1") @local
{
	DString text;
	text.tinit();
	text.append("a = ");
	for (int i = 0; i < depth; i++) text.append(open);
	text.append(inner);
	for (int i = 0; i < depth; i++) text.append(close);
	return text.str_view();
}

fn String nest_mixed(int depth) @local
{
	DString text;
	text.tinit();
	text.append("a = ");
	for (int i = 0; i < depth; i++) text.append(i % 2 == 0 ? "[" : "{b=");
	text.append("1");
	for (int i = depth - 1; i >= 0; i--) text.append(i % 2 == 0 ? "]" : "}");
	return text.str_view();
}

fn void check_depth(String input, bool allowed) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	TomlParseError error;
	Object*? data = toml::parse(&tracker, input, &error);
	if (catch err = data)
	{
		test::@check(!allowed, "depth within the limit faulted: %s", err);
		test::@check(err == toml::SYNTAX, "got %s", err);
	}
	else
	{
		test::@check(allowed, "depth over the limit parsed");
		data.free();
	}
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_nesting_limit() @test
{
	@pool()
	{
		check_depth(nest("[", "]", LIMIT, ""), true);
		check_depth(nest("[", "]", LIMIT + 1, ""), false);
		check_depth(nest("{a=", "}", LIMIT), true);
		check_depth(nest("{a=", "}", LIMIT + 1), false);
		check_depth(nest_mixed(LIMIT), true);
		check_depth(nest_mixed(LIMIT + 1), false);
	};
}

fn void test_deep_nesting_faults() @test
{
	@pool()
	{
		check_depth(nest("[", "]", 100_000, ""), false);
		check_depth(nest("{a=", "}", 100_000), false);
		check_depth(nest_mixed(100_000), false);
		check_depth(nest("[", "", 100_000, ""), false);
	};
}
