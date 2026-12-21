module toml::parser @private;

import toml;

struct TomlCursor
{
	String input;
	sz pos;
}

fn void TomlCursor.init(&self, String input)
{
	*self = { .input = input, .pos = 0 };
}

fn bool TomlCursor.at_end(&self, sz offset = 0) => self.pos + offset >= self.input.len;


fn char TomlCursor.peek_at(&self, sz offset) => self.at_end(offset) ? '\0' : self.input[self.pos + offset];
fn char TomlCursor.peek(&self) @inline => self.peek_at(0);

<*
 @require !self.at_end() : "advance past end of input"
*>
fn char TomlCursor.advance(&self)
{
	return self.input[self.pos++];
}

fn bool TomlCursor.accept(&self, char c)
{
	if (self.peek() != c) return false;
	self.advance();
	return true;
}

fn void? TomlCursor.expect(&self, char c)
{
	if (!self.accept(c)) return toml::SYNTAX~;
}

fn sz TomlCursor.mark(&self) => self.pos;

<*
 @require mark <= self.pos
*>
fn void TomlCursor.rewind(&self, sz mark)
{
	self.pos = mark;
}

<*
 @require mark <= self.pos
*>
fn String TomlCursor.since(&self, sz mark) @inline => self.input[mark:self.pos - mark];

fn String TomlCursor.remaining(&self) @inline => self.input[self.pos..];

const TOML_ERROR_WINDOW = toml::TOML_ERROR_LEN / 2;

fn TomlParseError TomlCursor.capture_error(&self, fault code)
{
	sz line = 1;
	sz line_start = 0;
	foreach (i, c : self.input[:self.pos])
	{
		if (c != '\n') continue;
		line++;
		line_start = i + 1;
	}
	TomlParseError err = { .code = code, .line = line, .column = self.pos - line_start + 1 };

	sz line_end = self.input.len - 1;
	if (try idx = self.input[line_start..].index_of_char('\n')) line_end = line_start + idx;

	sz display_start = line_start;
	if (self.pos > TOML_ERROR_WINDOW && self.pos - TOML_ERROR_WINDOW > line_start)
	{
		display_start = self.pos - TOML_ERROR_WINDOW;
	}

	sz display_end = line_end;
	if (self.pos + TOML_ERROR_WINDOW < line_end) display_end = self.pos + TOML_ERROR_WINDOW;

	String slice = self.input[display_start..display_end].trim_right();
	err.snippet_len = slice.len > toml::TOML_ERROR_LEN ? toml::TOML_ERROR_LEN : slice.len;
	for (sz i = 0; i < err.snippet_len; i++)
	{
		err.snippet[i] = slice[i];
	}
	err.caret_offset = self.pos - display_start;

	return err;
}
