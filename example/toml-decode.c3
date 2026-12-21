module tomltest;
import std::io, toml, std::collections;

struct Fruit
{
	String name;
	int    color;
	double price;
	int    items;
	bool   fresh;
}

struct TomlConfig
{
	String title;
	Fruit  fruit;
}

fn void main()
{
	String s = `
	title = "TOML example"

	[fruit]
	name = "apple"
	color = 0xbeef
	price = 3.14566437474
	items = 5
	fresh = true`;

	Object* toml = toml::parse(mem, s)!!;
	defer toml.free();

	TomlConfig my_config = object::unmarshal{TomlConfig}(mem, toml)!!;
	defer object::recursively_free{TomlConfig}(mem, &my_config);

	io::printn(my_config);
}
