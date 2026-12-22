module toml;

faultdef
	<* The input does not match the TOML grammar. *>
	SYNTAX,
	<* A key or table is defined twice, or an inline table is extended after its definition. *>
	DUPLICATE_KEY,
	<* Invalid UTF-8, or a character TOML does not allow. *>
	INVALID_UTF8,
	<* A number does not fit a 64-bit integer or a double. *>
	OUT_OF_RANGE;

<* Bytes of the offending line kept in TomlParseError.snippet. *>
const TOML_ERROR_LEN = 80;

struct TomlParseError
{
	fault code;
	sz line;
	sz column;
	char[TOML_ERROR_LEN] snippet;
	sz snippet_len;
	sz caret_offset;
}
