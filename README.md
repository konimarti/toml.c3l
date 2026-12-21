## TOML parser for C3

A [TOML v1.0.0](https://toml.io/en/v1.0.0) parser and validator for the [C3
programming language](http://c3-lang.org).

* Implements the full TOML v1.0.0 specification.
* Decodes TOML data into structs ([example below](#parse-toml-and-decode-to-struct)).
* Fully passes the official [toml-test suite](https://github.com/toml-lang/toml-test/).
* Includes a command-line TOML validator tool `tomlv` for syntax checking.

Requires [c3c](https://github.com/c3lang/c3c) v0.8.5 or newer. Use an earlier
release of this library for older compiler versions.

### Usage

TOML configuration files can be parsed from a `String`, an `InStream` (e.g.
`File`), or directly from a file path.

Read data from `String s`:
```
TomlData config = toml::from_string(s)!;
```

Read data from `InStream in`:
```
TomlData config = toml::from_stream(in)!;
```

Read data directly from a file path:
```
TomlData config = toml::from_file("test.toml")!;
```

The `toml::from_*` functions accept two additional, optional arguments: a
memory allocator (default `mem`) and an output pointer that receives a
`TomlParseError` (code, line/column, and a bounded snippet) when parsing
fails.

To access a configuration value, use `TomlData.get` (or the `[]` operator) with
dotted-key notation.

For example, given:
```cpp
[fruit]
color = 0x3AA832
```
you can read the hex value with:
`config.get("fruit.color");`
or: `config["fruit.color"];`

Both return a pointer of type `std::collections::Object*`.

### Error handling

The library itself never prints anything; it stops parsing at the first
error and returns a fault. Pass a `TomlParseError*` to any `toml::from_*`
function to get the error's line, column and a bounded source snippet back.
The fault is `toml::SYNTAX`, `toml::DUPLICATE_KEY` or `toml::INVALID_UTF8`.
The `tomlv` CLI tool uses this to render a diagnostic:

```sh
$ echo "\"a quoted key without a value\"" | build/tomlv
  Line 1, Col 31:
"a quoted key without a value"
                              ^
  Invalid TOML: toml::SYNTAX
```

### Decoding into Structs

Parsed TOML data can be directly decoded into a user-defined struct `MyStruct`using
`toml::decode{MyStruct}`:

```c3
TomlData toml = toml::from_string(s)!!;
MyConfig my_config = toml::decode{MyConfig}(toml)!!;
```

Decoding into arrays is currently only implemented for fixed-sized arrays of
type `Object*`.

For a more detailed example, see below.

### Installation

Add the library as a submodule to your C3 project:

```
git submodule add http://github.com/konimarti/toml.c3l lib
```

Then update your `project.json` to include:

```json
{
    "dependency-search-paths": [ "lib" ],
    "dependencies": [ "toml" ]
}
```

Adjust `dependency-search-paths` if you keep the submodule in a different
directory.

### Running tests

To verify correctness, use the official TOML test suite:

```sh
go install github.com/toml-lang/toml-test/v2/cmd/toml-test@v2.2.0
c3c build tomlv
toml-test test -toml=1.0 -decoder="build/tomlv -j"
```

### Examples

#### Parse TOML from String

```c3
module app;

import std::io, toml;

fn void main() => @pool()
{	
    String s = `
    # toml comment
    title = "TOML example"
    [database]
    ports = [8000, 8001, 8002]`;

    TomlData cfg = toml::from_string(s, tmem)!!;

	io::printfn("title: %s", cfg.get("title")!!);
	io::printfn("ports: %s", cfg.get("database.ports")!!);
}
// Output:
// title: "TOML example"
// ports: [8000,8001,8002]

```

#### Parse TOML and decode to struct

```c3
module tomltest;

import std::io, toml;

struct Fruit
{
	String name;
	int    color;
	double price;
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
	price = 1.32
	fresh = true`;

	TomlData toml = toml::from_string(s)!!;
	defer toml.free();

	TomlConfig my_config = toml::decode{TomlConfig}(toml);

	io::printn(my_config);
}
// Output:
// { title: TOML example, fruit: { name: apple, color: 48879, price: 1.320000, fresh: true } }
```
