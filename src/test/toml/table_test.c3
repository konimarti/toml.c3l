module toml::table_test;

import toml;
import std::collections::object;

fn void check_table(String input, fault expected) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object*? data = toml::parse(&tracker, input);
	if (catch err = data)
	{
		test::@check(err == expected, "%s: got %s", input, err);
	}
	else
	{
		data.free();
		test::@check(false, "expected a fault for %s", input);
	}
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void check_valid(String input) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Object*? data = toml::parse(&tracker, input);
	if (catch err = data)
	{
		test::@check(false, "%s: got %s", input, err);
		return;
	}
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_header_over_a_value() @test
{
	check_table("a = 1\n[a]", toml::DUPLICATE_KEY);
	check_table("a = \"s\"\n[a]", toml::DUPLICATE_KEY);
	check_table("a = [1]\n[a]", toml::DUPLICATE_KEY);
	check_table("a = {}\n[a]", toml::DUPLICATE_KEY);
	check_table("[t]\na = 1\n[t.a]", toml::DUPLICATE_KEY);
	check_valid("a = 1\n[b]");
}

fn void test_path_through_a_non_table() @test
{
	check_table("a = [1]\n[a.b]", toml::DUPLICATE_KEY);
	check_table("a = [[1]]\n[a.b]", toml::DUPLICATE_KEY);
	check_table("a = [{}]\n[a.b]", toml::DUPLICATE_KEY);
	check_table("a = [1]\n[a.b.c]", toml::DUPLICATE_KEY);
	check_table("a = 1\n[a.b]", toml::DUPLICATE_KEY);
	check_table("a = [1]\na.b = 2", toml::DUPLICATE_KEY);
	check_table("a = [1]\na.b.c = 2", toml::DUPLICATE_KEY);
	check_table("a = 1\na.b = 2", toml::DUPLICATE_KEY);
	check_table("a = {b = [1]}\n[a.b.c]", toml::DUPLICATE_KEY);
	check_valid("[[a]]\n[a.b]\n[[a]]\n[a.b]");
}

fn void test_get_through_a_non_table() @test
{
	Object* data = toml::parse(mem, "a = 1\nb = [1, 2]\nc = \"s\"\n[t]\nd = {e = 1}\n")!!;
	defer data.free();
	test::@check(@catch(toml::get(data, "a.x")) == NOT_FOUND);
	test::@check(@catch(toml::get(data, "b.x")) == NOT_FOUND);
	test::@check(@catch(toml::get(data, "c.x.y")) == NOT_FOUND);
	test::@check(@catch(toml::get(data, "t.d.e.x")) == NOT_FOUND);
	test::@check(@catch(toml::get(data, "t.missing")) == NOT_FOUND);
	test::@check(@ok(toml::get(data, "t.d.e")));
}

fn void test_header_rules() @test
{
	check_valid("[a.b]\n[a]");
	check_valid("[a]\n[a.b]");
	check_valid("a.b = 1\n[a.c]");
	check_valid("[[a]]\n[a.b]\n[[a]]\n[a.b]");
	check_table("[a]\n[a]", toml::DUPLICATE_KEY);
	check_table("a.b = 1\n[a]", toml::DUPLICATE_KEY);
	check_table("a = {}\n[a]", toml::DUPLICATE_KEY);
	check_table("[[a]]\n[a]", toml::DUPLICATE_KEY);
	check_table("a = {b = {}}\n[a.b]", toml::DUPLICATE_KEY);
	check_table("a = {b = {}}\n[a.c]", toml::DUPLICATE_KEY);
	check_table("[[a]]\n[a.b]\n[a.b]", toml::DUPLICATE_KEY);
	check_table("[[a]]\nb = 1\n[a.b]", toml::DUPLICATE_KEY);
	check_table("[[a]]\nb.c = 1\n[a.b]", toml::DUPLICATE_KEY);
}

fn void test_array_of_tables_rules() @test
{
	check_valid("[[a]]\n[[a]]");
	check_valid("[[a.b]]\nx = 1\n[[a.b]]\nx = 2");
	check_table("[a]\n[[a]]", toml::SYNTAX);
	check_table("a.b = 1\n[[a]]", toml::SYNTAX);
	check_table("a = {}\n[[a]]", toml::SYNTAX);
	check_table("a = 1\n[[a]]", toml::SYNTAX);
	check_table("a = [1]\n[[a]]", toml::SYNTAX);
	check_table("a = [{}]\n[[a]]", toml::SYNTAX);
}

fn void test_dotted_key_rules() @test
{
	check_valid("a.b = 1\na.c = 2");
	check_valid("[a.b]\n[x]");
	check_valid("[a]\nb.c = 1\n[a.d]");
	check_table("a = {}\na.b = 1", toml::DUPLICATE_KEY);
	check_table("a = {b = 1}\na.c = 2", toml::DUPLICATE_KEY);
	check_table("a = 1\na.b = 2", toml::DUPLICATE_KEY);
	check_table("a = 1\na = 2", toml::DUPLICATE_KEY);
	check_table("[x.a]\n[x]\na.b = 1", toml::SYNTAX);
	check_table("[a.b]\n[a]\nb.c = 1", toml::SYNTAX);
}

fn void test_trailing_dot_in_a_key() @test
{
	check_table("a. = 1", toml::SYNTAX);
	check_table("a.b. = 1", toml::SYNTAX);
	check_table("a..b = 1", toml::SYNTAX);
	check_table("[a.]", toml::SYNTAX);
	check_table("[[a.]]", toml::SYNTAX);
	check_table("a = {b. = 1}", toml::SYNTAX);
	check_valid("a . b = 1\n[x . y]");
}

fn void test_dotted_key_through_an_array_of_tables() @test
{
	check_table("[[a.b]]\n[a]\nb.c.d = 1", toml::DUPLICATE_KEY);
	check_table("[[a.b]]\n[a]\nb.c = 1", toml::DUPLICATE_KEY);
	check_valid("[[a]]\nb.c.d = 1\n[[a]]\nb.c.d = 2");
}

fn String path_of(int parts) @local
{
	DString text;
	text.tinit();
	for (int i = 0; i < parts; i++)
	{
		if (i > 0) text.append(".");
		text.append("a");
	}
	return text.str_view();
}

fn void test_key_path_limit() @test
{
	@pool()
	{
		check_valid(string::tformat("%s = 1", path_of(100)));
		check_table(string::tformat("%s = 1", path_of(101)), toml::SYNTAX);
		check_valid(string::tformat("[%s]", path_of(100)));
		check_table(string::tformat("[%s]", path_of(101)), toml::SYNTAX);
		check_table(string::tformat("[[%s]]", path_of(101)), toml::SYNTAX);
		check_table(string::tformat("%s = 1", path_of(20_000)), toml::SYNTAX);
		check_table(string::tformat("[%s]", path_of(20_000)), toml::SYNTAX);
	};
}

fn void test_key_path_counts_towards_nesting() @test
{
	@pool()
	{
		check_valid(string::tformat("a = {%s = 1}", path_of(99)));
		check_table(string::tformat("a = {%s = 1}", path_of(101)), toml::SYNTAX);
		check_table(string::tformat("a = {%s = {%s = {%s = 1}}}", path_of(50), path_of(50), path_of(50)), toml::SYNTAX);
		check_table(string::tformat("a = [{%s = 1}]", path_of(100)), toml::SYNTAX);
	};
}
