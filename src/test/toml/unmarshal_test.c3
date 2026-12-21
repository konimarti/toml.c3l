module toml::unmarshal_test;

import toml;

import std::io;
import std::encoding;
import std::math;
import std::collections::object;

const TOML_DOC = `
	# This is a TOML document

	title = "TOML Example"

	[owner]
	name = "Tom Preston-Werner"
	dob = 1979-05-27T07:32:00-08:00

	[database]
	items = 3
	enabled = true
	ports = [ 8000, 8001, 8002 ]
	#data = [ ["delta", "phi"], [3.14] ]
	temp_targets = { cpu = 79.5, _case = 72.0 }

	[servers]

	[servers.alpha]
	ip = "10.0.0.1"
	role = "frontend"

	[servers.beta]
	ip = "10.0.0.2"
	role = "backend"
`;

struct Server
{
	String ip;
	String role;
}

struct Servers
{
	Server alpha;
	Server beta;
}

struct Owner
{
	String name;
	String dob;
}

struct Targets
{
	double cpu;
	double _case;
}

struct Database
{
	int items;
	bool enabled;
	int[] ports;
	Targets temp_targets;
}

struct TomlDoc
{
	String title;
	Owner owner;
	Database database;
	Servers servers;
}

fn void test_unmarshal_toml_doc() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();

	Object* data = toml::parse(&tracker, TOML_DOC)!!;
	TomlDoc t = object::unmarshal{TomlDoc}(&tracker, data)!!;
	data.free();

	assert(t.title == "TOML Example");
	assert(t.owner.name == "Tom Preston-Werner");
	assert(t.owner.dob == "1979-05-27T07:32:00-08:00");

	assert(t.database.items == 3);
	assert(t.database.enabled == true);
	assert(t.database.ports == (int[]){ 8000, 8001, 8002 });

	assert(math::abs(t.database.temp_targets.cpu - 79.5) < math::FLOAT_EPSILON);
	assert(math::abs(t.database.temp_targets._case - 72.0) < math::FLOAT_EPSILON);

	assert(t.servers.alpha.ip == "10.0.0.1");
	assert(t.servers.alpha.role == "frontend");

	assert(t.servers.beta.ip == "10.0.0.2");
	assert(t.servers.beta.role == "backend");

	object::recursively_free{TomlDoc}(&tracker, &t);
	test::eq(tracker.allocation_count(), (sz)0);
}

struct Tags
{
	String[] names;
}

fn void test_unmarshal_string_array() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();

	Object* data = toml::parse(&tracker, "names = [\"a\", \"b\"]")!!;
	Tags tags = object::unmarshal{Tags}(&tracker, data)!!;
	data.free();
	assert(tags.names.len == 2);
	assert(tags.names[1] == "b");
	object::recursively_free{Tags}(&tracker, &tags);
	test::eq(tracker.allocation_count(), (sz)0);
}

fn void test_unmarshal_type_mismatch() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();

	Object* data = toml::parse(&tracker, "names = 1")!!;
	test::@check(@catch(object::unmarshal{Tags}(&tracker, data)) == encoding::MALFORMED_DATA);
	data.free();
	test::eq(tracker.allocation_count(), (sz)0);
}
