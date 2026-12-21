module toml::parser @private;

import toml::time;

enum ScalarType : char
{
	BOOLEAN,
	INTEGER,
	FLOAT,
	DATETIME,
}

struct Scalar
{
	ScalarType type;
	union
	{
		bool boolean;
		long integer;
		double float64;
		TomlDateTime datetime;
	}
}

const char UNDERSCORE = '_';

fn bool is_value_end(char c)
{
	switch (c)
	{
		case '\0':
		case ' ':
		case '\t':
		case '\r':
		case '\n':
		case ',':
		case ']':
		case '}':
		case '#':
			return true;
		default:
			return false;
	}
}

fn bool has_date_shape(String token)
{
	return token.len == 10 && token[4] == '-' && token[7] == '-';
}

// a space may replace the "T": 1979-05-27 07:32:00
fn bool space_starts_time(TomlCursor* cursor, String token)
{
	return has_date_shape(token)
		&& cursor.peek() == ' '
		&& cursor.peek_at(1).is_digit()
		&& cursor.peek_at(2).is_digit()
		&& cursor.peek_at(3) == ':';
}

fn String scan_bare_value(TomlCursor* cursor)
{
	sz start = cursor.mark();
	while (true)
	{
		while (!is_value_end(cursor.peek())) cursor.advance();
		if (!space_starts_time(cursor, cursor.since(start))) break;
		cursor.advance();
	}
	return cursor.since(start);
}

<* On a fault the cursor is back on the first byte of the token. *>
fn Scalar? read_bare_value(TomlCursor* cursor)
{
	sz start = cursor.mark();
	Scalar? value = classify(scan_bare_value(cursor));
	if (catch err = value)
	{
		cursor.rewind(start);
		return err~;
	}
	return value;
}

fn Scalar? classify(String token)
{
	switch (token)
	{
		case "true": return { .type = BOOLEAN, .boolean = true };
		case "false": return { .type = BOOLEAN, .boolean = false };
		case "inf":
		case "+inf": return { .type = FLOAT, .float64 = double::inf };
		case "-inf": return { .type = FLOAT, .float64 = -double::inf };
		case "nan":
		case "+nan":
		case "-nan": return { .type = FLOAT, .float64 = double::nan };
	}
	if (looks_like_datetime(token)) return { .type = DATETIME, .datetime = parse_datetime(token)! };
	if (token.starts_with("0x")) return { .type = INTEGER, .integer = prefixed_integer(token, 16)! };
	if (token.starts_with("0o")) return { .type = INTEGER, .integer = prefixed_integer(token, 8)! };
	if (token.starts_with("0b")) return { .type = INTEGER, .integer = prefixed_integer(token, 2)! };
	if (looks_like_float(token)) return { .type = FLOAT, .float64 = decimal_float(token)! };
	return { .type = INTEGER, .integer = decimal_integer(token)! };
}

fn bool looks_like_datetime(String token)
{
	if (token.len < 5 || !token[0].is_digit() || !token[1].is_digit()) return false;
	if (token[2] == ':') return true;
	return token[2].is_digit() && token[3].is_digit() && token[4] == '-';
}

fn bool looks_like_float(String token)
{
	foreach (c : token)
	{
		if (c == '.' || c == 'e' || c == 'E') return true;
	}
	return false;
}

fn uint? digit_value(char c, uint radix)
{
	uint value;
	switch (c)
	{
		case '0'..'9': value = c - '0';
		case 'a'..'f': value = c - 'a' + 10;
		case 'A'..'F': value = c - 'A' + 10;
		default: return toml::SYNTAX~;
	}
	if (value >= radix) return toml::SYNTAX~;
	return value;
}

// DIGIT *( DIGIT / "_" DIGIT )
fn void? check_digit_group(String digits, uint radix)
{
	bool after_digit = false;
	foreach (c : digits)
	{
		if (c == UNDERSCORE)
		{
			if (!after_digit) return toml::SYNTAX~;
			after_digit = false;
			continue;
		}
		digit_value(c, radix)!;
		after_digit = true;
	}
	if (!after_digit) return toml::SYNTAX~;
}

fn ulong? digit_group_value(String digits, uint radix)
{
	check_digit_group(digits, radix)!;
	ulong value = 0;
	foreach (c : digits)
	{
		if (c == UNDERSCORE) continue;
		uint digit = digit_value(c, radix)!!;
		if (value > (ulong::max - digit) / radix) return toml::SYNTAX~;
		value = value * radix + digit;
	}
	return value;
}

fn void? check_no_leading_zero(String digits)
{
	if (digits.len > 1 && digits[0] == '0') return toml::SYNTAX~;
}

fn usz sign_length(String token)
{
	if (token.len > 0 && (token[0] == '+' || token[0] == '-')) return 1;
	return 0;
}

fn long? prefixed_integer(String token, uint radix)
{
	ulong magnitude = digit_group_value(token[2..], radix)!;
	if (magnitude > long::max) return toml::SYNTAX~;
	return (long)magnitude;
}

fn long? decimal_integer(String token)
{
	usz sign = sign_length(token);
	String digits = token[sign..];
	check_no_leading_zero(digits)!;
	ulong magnitude = digit_group_value(digits, 10)!;
	if (sign > 0 && token[0] == '-')
	{
		// long::min has no positive counterpart: check its magnitude, negate in ulong
		if (magnitude > (ulong)long::max + 1) return toml::SYNTAX~;
		return (long)(0 - magnitude);
	}
	if (magnitude > long::max) return toml::SYNTAX~;
	return (long)magnitude;
}

fn String scan_digit_group(TomlCursor* cursor)
{
	sz start = cursor.mark();
	while (cursor.peek().is_digit() || cursor.peek() == UNDERSCORE) cursor.advance();
	return cursor.since(start);
}

// to_double alone would also accept "1." and ".5"
fn void? check_float_shape(String token)
{
	TomlCursor cursor;
	cursor.init(token);
	if (!cursor.accept('+')) cursor.accept('-');

	String integer_part = scan_digit_group(&cursor);
	check_no_leading_zero(integer_part)!;
	check_digit_group(integer_part, 10)!;

	if (cursor.accept('.')) check_digit_group(scan_digit_group(&cursor), 10)!;

	if (cursor.accept('e') || cursor.accept('E'))
	{
		if (!cursor.accept('+')) cursor.accept('-');
		check_digit_group(scan_digit_group(&cursor), 10)!;
	}
	if (!cursor.at_end()) return toml::SYNTAX~;
}

fn double? to_double_or_syntax(String text)
{
	double? value = text.to_double();
	if (catch value) return toml::SYNTAX~;
	return value;
}

fn double? decimal_float(String token)
{
	check_float_shape(token)!;
	if (!token.contains("_")) return to_double_or_syntax(token);

	@pool()
	{
		return to_double_or_syntax(token.treplace("_", ""));
	};
}
