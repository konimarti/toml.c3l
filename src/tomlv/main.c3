module tomlv;

import std::io;
import toml;
import std::collections::object;

const String USAGE = `
usage: tomlv [-h] [-j]

Validate TOML config files read from stdin.

options:
  -h       show this help message
  -j       print as tagged JSON to stdout
`;

fn int main(String[] args)
{
	bool json;
	foreach (arg : args)
	{
		switch (arg)
		{
			case "-h":
				io::printn(USAGE);
				return 0;
			case "-j":
				json = true;
		}
	}

	TomlParseError error;
	Object*? td = toml::load(mem, io::stdin(), &error);
	if (catch err = td)
	{
		print_diagnostic(error);
		io::eprintfn("  Invalid TOML: %s", err);
		return 1;
	}
	defer td.free();

	if (json)
	{
		TaggedJson json_doc = { .table = td };
		io::printn(json_doc);
	}
	else
	{
		io::eprintn("\n  TOML file is valid.\n");
	}

	return 0;
}

fn void print_diagnostic(TomlParseError error)
{
	io::eprintfn("  Line %d, Col %d:", error.line, error.column);
	io::eprintn((String)error.snippet[:error.snippet_len]);
	io::eprintfn("%*s^", error.caret_offset, "");
}
