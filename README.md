## TOML parser for C3

A [TOML v1.0.0](https://toml.io/en/v1.0.0) parser and validator for the [C3
programming language](http://c3-lang.org).

* Returns the standard `std::collections::object::Object*` tree, the same type
  as `std::encoding::json`, and unmarshals into structs with `object::unmarshal`
  ([example below](#decoding-into-structs)).
* Precise errors: line, column and a source snippet through an optional `TomlParseError*`; the library never prints.
* Safe on untrusted input: stops at the first error, frees partial results, and limits nesting to 100 levels.
* Passes [toml-test](https://github.com/toml-lang/toml-test/) v2.2.0 (valid and invalid decoder tests); datetimes are returned as strings.
* Includes a command-line TOML validator tool `tomlv` for syntax checking.

Requires [c3c](https://github.com/c3lang/c3c) v0.8.5 or newer. Use an earlier
release of this library for older compiler versions.

### Usage

TOML is parsed from a `String` or an `InStream` (e.g. `File`) into an
`Object*`; free it with `Object.free`.

```c3
Object* config = toml::parse(mem, s)!;          // from a String
Object* config = toml::load(mem, in)!;          // from an InStream
Object* config = toml::tparse(s)!;              // on tmem
Object* config = toml::tload(in)!;              // on tmem
```

A file is read with `file::open` and `toml::load`:

```c3
File f = file::open("test.toml", "rb")!;
defer (void)f.close();
Object* config = toml::load(mem, &f)!;
defer config.free();
```

All four take an optional `TomlParseError*` that receives the error code,
line, column and a bounded snippet when parsing fails.

`toml::get(config, "fruit.color")` looks a value up with dotted keys and
returns an `Object*`. It faults with `NOT_FOUND` if a key is missing or a
part of the path is not a table. For keys that contain a dot, chain
`Object.get`: `config.get("a")!.get("b.c")!`.

### Error handling

The library itself never prints anything; it stops parsing at the first
error and returns a fault. Pass a `TomlParseError*` to `parse` or `load`
to get the error's line, column and a bounded source snippet back.
The fault is `toml::SYNTAX`, `toml::DUPLICATE_KEY`, `toml::INVALID_UTF8` or
`toml::OUT_OF_RANGE` (a number does not fit a 64-bit integer or a double).
The `tomlv` CLI tool uses this to render a diagnostic:

```sh
$ echo "\"a quoted key without a value\"" | build/tomlv
  Line 1, Col 31:
"a quoted key without a value"
                              ^
  Invalid TOML: toml::SYNTAX
```

### Decoding into Structs

Use `object::unmarshal` from `std::collections::object`:

```c3
Object* root = toml::parse(mem, s)!!;
defer root.free();
MyConfig my_config = object::unmarshal{MyConfig}(mem, root)!!;
```

* Fields match by member name.
* A type mismatch gives `encoding::MALFORMED_DATA`.
* Integers are cast to the field type without a range check.
* `String` and slice fields (`String[]`, `int[]`) are allocated with the given
  allocator; free them with `object::recursively_free{MyConfig}(mem, &my_config)`.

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

import std::io, std::collections::object, toml;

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
// Output:
// title: "TOML example"
// ports: [8000,8001,8002]
```

#### Parse TOML and decode to struct

```c3
module tomltest;

import std::io, std::collections::object, toml;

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

	Object* root = toml::parse(mem, s)!!;
	defer root.free();

	TomlConfig my_config = object::unmarshal{TomlConfig}(mem, root)!!;
	defer object::recursively_free{TomlConfig}(mem, &my_config);

	io::printn(my_config);
}
// Output:
// { title: TOML example, fruit: { name: apple, color: 48879, price: 1.320000, fresh: true } }
```
