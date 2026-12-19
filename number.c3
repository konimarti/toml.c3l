module toml::parser @private;

import std::core::ascii;
import std::collections::object;

import std::io; // debugging
import std::math;

import toml::time;

// integer = dec-int / hex-int / oct-int / bin-int
// minus = 0x2D
// plus = 0x2B
// underscore = 0x5F
// hex-prefix = 0x
// oct-prefix = 0o
// bin-prefix = 0b
//
// dec-int = [ minus / plus ] unsigned-dec-int
// unsigned-dec-int = DIGIT / digit1-9 1*( DIGIT / underscore DIGIT )
//
// hex-int = hex-prefix HEXDIG *( HEXDIG / underscore HEXDIG )
// oct-int = oct-prefix digit0-7 *( digit0-7 / underscore digit0-7 )
// bin-int = bin-prefix digit0-1 *( digit0-1 / underscore digit0-1 )
//
// float = float-int-part ( exp / frac [ exp ] )
// float = special-float
//
// float-int-part = dec-int
// frac = decimal-point zero-prefixable-int
// decimal-point = 0x2E ; .
// zero-prefixable-int = DIGIT *( DIGIT / underscore DIGIT )
//
// exp = "e" float-exp-par
// float-exp-part = [ minux / plus ] zero-prefixable-int
//
// special-float = [ minus / plus ] ( inf / nan )

enum TokenType
{
	INTEGER,
	FLOAT,
	DATETIME
}

struct Token
{
	TokenType type;
	DString s;
	bool has_sign;
}

fn Object*? TomlParser.number_or_datetime(&self) => @pool()
{
	Token tok = {
		.type = TokenType.INTEGER,
		.s = dstring::temp(),
		.has_sign = self.peek() == '+' || self.peek() == '-'
	};

	self.integer(&tok)!;

	String str = tok.s.str_view();

	if (tok.type == INTEGER || tok.type == FLOAT)
	{
		// Leading zeros
		if (tok.has_sign)
		{
			if (str.len >= 3 && str[1] == '0' && ascii::is_digit(str[2]))
			{
				return INVALID_LEADING_ZERO~;
			}
		}
		else
		{
			if (str.len >= 2 && str[0] == '0' && ascii::is_digit(str[1]))
			{
				return INVALID_LEADING_ZERO~;
			}
		}
	}

	switch (tok.type)
	{
		case INTEGER:
			int128? value = str.to_int128();
			if (catch value) return INVALID_NUMBER~;
			return object::new_int(self.allocator, value);
		case FLOAT:
			double? value = str.to_double();
			if (catch value) return INVALID_NUMBER~;
			return object::new_float(self.allocator, value);
		case DATETIME:
			if (try dt = toml::time::parse(str) && dt.valid_ranges())
			{
				return object::new_string(self.allocator, str);
			}
			return INVALID_DATETIME~;
		default:
			return parser::INVALID_TOKEN_TYPE~;
	}
}

<*
 Checks if the char is surrounded by two appropriate digits; applies to '_' and
 '.'
 @param [&in] p
*>
fn bool valid_surround(TomlParser *p, char c, Accept is_valid = &ascii::is_digit) @local
{
	String str @noinit;
	sz i, n;

	str = p.input;
	i = p.pos;
	n = str.len;

	assert(str[i] == c);

	if (i < 1 || i + 1 >= n) return false;
	if (is_valid(str[i - 1]) && is_valid(str[i + 1])) return true;
	return false;
}

fn void? TomlParser.integer(&self, Token *tok)
{
	switch (self.peek())
	{
		case '_':
			if (!valid_surround(self, self.peek())) return INVALID_UNDERSCORE~;
			self.advance()!;
			self.integer(tok)!;
		case '+':
		case '0'..'9':
			tok.s.append_char(self.advance()!);
			self.integer(tok)!;
		case 'x':
			if (tok.has_sign) return UNSIGNED_WITH_SIGN~;
			tok.s.append_char(self.advance()!);
			self.hex_int(tok.s)!;
		case 'o':
			if (tok.has_sign) return UNSIGNED_WITH_SIGN~;
			tok.s.append_char(self.advance()!);
			self.oct_int(tok.s)!;
		case 'b':
			if (tok.has_sign) return UNSIGNED_WITH_SIGN~;
			tok.s.append_char(self.advance()!);
			self.bin_int(tok.s)!;
		case 'n':
		case 'i':
		case 'e':
		case 'E':
		case '.':
			self.parse_float(tok)!;
		case 't':
		case 'T':
		case ':':
			self.date_time(tok)!;
		case '-':
			// Either int or date_time
			tok.s.append_char(self.advance()!);
			if (tok.s.len() > 4)
			{
				self.date_time(tok)!;
			}
			else
			{
				self.integer(tok)!;
			}
	}

	return;
}

// float = float-int-part ( exp / frac [ exp ] )
// float = special-float
//
// float-int-part = dec-int
// frac = decimal-point zero-prefixable-int
// decimal-point = 0x2E ; .
// zero-prefixable-int = DIGIT *( DIGIT / underscore DIGIT )
//
// exp = "e" float-exp-par
// float-exp-part = [ minux / plus ] zero-prefixable-int
//
// special-float = [ minus / plus ] ( inf / nan )
//
fn void? TomlParser.parse_float(&self, Token *tok)
{
	tok.type = FLOAT;

	// at this point, dec-int part already parsed in tok.s
	switch (self.peek())
	{
		case '_':
			if (!valid_surround(self, self.peek())) return INVALID_UNDERSCORE~;
			self.advance()!;
		case '.':
		case '+':
		case '-':
		case 'e':
		case 'E':
		case '0'..'9':
			if (self.peek() == '.' && !valid_surround(self, self.peek())) return INVALID_UNDERSCORE~;
			tok.s.append_char(self.advance()!);
		case 'n':
			if (self.accept_word("nan")) tok.s.append_string("nan");
			return;
		case 'i':
			if (self.accept_word("inf")) tok.s.append_string("infinity");
			return;
		default:
			return;
	}
	self.parse_float(tok)!;
}

fn void? TomlParser.date_time(&self, Token *tok)
{
	tok.type = DATETIME;
	switch (self.peek())
	{
		case '0'..'9':
		case 't':
		case 'T':
		case 'z':
		case 'Z':
		case ' ':
		case '.':
		case ':':
		case '+':
		case '-':
			tok.s.append_char(self.advance()!);
			self.date_time(tok)!;
		default:
			return;
	}
}

alias Accept = fn bool(char);

fn void? TomlParser.parse_int(&self, DString s, Accept accept)
{
	char c;

	while LOOP: (1)
	{
		c = self.peek();
		switch
		{
			case accept(c):
				s.append_char(self.advance()!);
			case c == '_':
				if (!valid_surround(self, c, accept)) return INVALID_UNDERSCORE~;
				self.advance()!;
			default:
				break LOOP;
		}
	}
}

fn void? TomlParser.hex_int(&self, DString s) => self.parse_int(s, &ascii::is_xdigit)!;
fn void? TomlParser.oct_int(&self, DString s) => self.parse_int(s, &ascii::is_odigit)!;
fn void? TomlParser.bin_int(&self, DString s) => self.parse_int(s, &ascii::is_bdigit)!;

