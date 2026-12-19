module toml::leak_test;

import toml;
import std::io;

// Invalid documents that fail after a value was built but before it was
// attached to the tree.
const String[*] INVALID = {
	"a = [1 2]",
	"a = [1, [2, x]]",
	"a = [[1, 2], [3, \"x\"",
	"a = {b = 1",
	"a = {b = 1, b = 2}",
	"a = {b = [1 2]}",
	"a = 1\na = 2",
	"a = {b = 1}\na.c = [1]",
	"a = [1]\na = [2]",
	"a = [{b = [1, 2], c = {d = 1, d = 2}}]",
	"a = [{b = {c = [1, {d = 2,}]}}]",
	"x = 1\ny = [1, 2]\nz = {k = \"v\"}\nbad = [1 2",
	"[t]\na = 1\n[t]\nb = [1]",
	"[[t]]\na = [1]\n[t]\n",
	"a.b = [1, 2]\na.b = 3",
	"a = \"unclosed",
	"a = 1979-13-45",
	"a = [\"x\", 'y', 1979-05-27, 07:32:00, {k = 1 2}]",
};

fn void expect_no_leak(String input) @local
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();

	TomlData? data = toml::from_string(input, &tracker);
	if (try data)
	{
		data.free();
		test::@check(false, "expected a fault for %s", input);
		return;
	}
	test::@check(tracker.allocation_count() == 0, "%d live allocations after a fault for %s", tracker.allocation_count(), input);
}

fn void test_no_leak_on_invalid_input() @test
{
	foreach (input : INVALID) expect_no_leak(input);
}

fn void test_valid_document_frees_completely() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();

	String input = "a = 1\n[t]\nb = [1, 2, {c = \"x\"}]\n[[u]]\nd = 1979-05-27\n";
	TomlData data = toml::from_string(input, &tracker)!!;
	test::@check(tracker.allocation_count() > 0, "a parsed document owns allocations");
	data.free();
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}
