module tomltest;

import std::io, toml;
import std::collections::object;

fn void main() => @pool()
{
	String s = `
	# toml comment
	title = "TOML example"
	[database]
	ports = [8000, 8001, 8002]`;

	Object* cfg = toml::tparse(s)!!;

	io::printfn("title: %s", toml::get(cfg, "title")!!);
	io::printfn("ports: %s", toml::get(cfg, "database.ports")!!);
}
