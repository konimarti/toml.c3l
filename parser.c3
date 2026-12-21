module toml::parser @private;

import toml;
import std::collections::object;

struct TomlParser
{
	inline TomlCursor cursor;
	Allocator allocator;
	Object* current_table;
	TableStates tables;
	int depth;
}

fn TomlParser* TomlParser.init(&self, String s, Allocator allocator)
{
	*self = { .allocator = allocator };
	self.cursor.init(s);
	return self;
}

fn bool is_ws(char c) => (c == 0x20 || c == 0x09);

// newline =  x0A     ; LF
// newline =/ x0D.0A  ; CRLF
// fn bool is_newline(char c) => (c == 0x0A || c == 0x0D);
fn bool is_lf(char c) => c == 0x0A;

// if CR, then a LF must follow!
fn bool is_cr(char c) => c == 0x0D;

// Lead or continuation byte; scan_unicode validates the whole sequence.
fn bool non_ascii(char c) => (c >= 0x80);

// Note that the specs says that 0x7f should be allowed as non-eol; but the
// tomltest suite records it as invalid; follow the testsuite.
fn bool non_eol(char c)
{
	return (c == 0x09 || (c >= 0x20 && c < 0x7F) || non_ascii(c));
}

fn bool is_unquoted_key(char c)
{
	return (c.is_alpha() || c.is_digit() || c == '-' || c == '_');
}

fn void? TomlParser.skip_ws(&self)
{
	while (is_ws(self.peek())) self.advance();
}

// comment = comment-start-symbol *non-eol
// comment-start-symboel = #
// non-eol =  0x09 / 0x20 - 0x7f / non-ascii
// non-ascii = 0x80 - D7FF/ 0xE000 - 10FFFF
fn void? TomlParser.skip_comment(&self)
{
	if (!self.accept('#')) return;

	char c;
	while (non_eol(c = self.peek()))
	{
		// non-ascii
		if (non_ascii(c))
		{
			self.scan_unicode()!;
		}
		// non-eol
		else
		{
			self.advance();
		}
	}
}

// sw-comment-newline = *( wschar / [comment ] newline )
fn void? TomlParser.skip_ws_comment_newline(&self)
{
	while LOOP: (1)
	{
		char c = self.peek();
		switch
		{
			case is_ws(c):
				self.skip_ws()!;
			case c == '#':
				self.skip_comment()!;
			case is_lf(c):
				self.advance();
			case is_cr(c):
				self.advance();
				if (!is_lf(self.peek())) return toml::SYNTAX~;
				self.advance();
			default:
				break LOOP;
		}
	}
}

// expression =  ws [ comment ]
// expression =/ ws keyval ws [ comment ]
// expression =/ ws table ws [ comment ]
fn void? TomlParser.expression(&self, Object *obj)
{
	self.skip_ws()!;
	self.skip_comment()!;

	if (self.peek() == '[')
	{
		self.current_table = self.table(obj)!;
	}
	else
	{
		self.keyval(self.current_table)!;
	}


	self.skip_ws()!;
	self.skip_comment()!;
}

// toml = expression *( newline expression )
// newline =  0x0A
// newline =/ 0x0D.0x0A
fn Object*? TomlParser.toml(&self) => @pool()
{
	Object* root = object::new_obj(self.allocator);
	defer catch root.free();

	self.current_table = root;

	self.tables.tinit();

	int max_lines = int::max;
	while LOOP: (max_lines--)
	{
		self.expression(root)!;

		if (self.accept('\r'))
		{
			if (self.at_end() || self.peek() != '\n')
			{
				return toml::SYNTAX~;
			}
		}

		if (!self.accept('\n'))
		{
			if (self.at_end()) break LOOP;
			return toml::SYNTAX~;
		}
	}
	return root;
}
