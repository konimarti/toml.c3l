module toml::cursor_test;

import toml;
import toml::parser @public;

fn void test_cursor_rewind() @test
{
	TomlCursor cursor;
	cursor.init("key = 1");
	sz start = cursor.mark();
	test::eq(cursor.advance(), 'k');
	test::eq(cursor.advance(), 'e');
	test::eq(cursor.since(start), (String)"ke");
	test::eq(cursor.remaining(), (String)"y = 1");
	cursor.rewind(start);
	test::eq(cursor.peek(), 'k');
	test::eq(cursor.since(start), (String)"");
}

fn void test_cursor_peek() @test
{
	TomlCursor cursor;
	cursor.init("ab");
	test::eq(cursor.peek_at(1), 'b');
	test::eq(cursor.peek_at(2), '\0');
	test::@check(cursor.accept('a'));
	test::@check(!cursor.accept('a'));
	test::@check(cursor.accept('b'));
	test::@check(cursor.at_end());
	test::eq(cursor.peek(), '\0');
	test::eq(cursor.remaining(), (String)"");
}

fn void test_cursor_error_position() @test
{
	TomlCursor cursor;
	cursor.init("a = 1\nbb = x\n");
	for (int i = 0; i < 11; i++) cursor.advance();
	TomlParseError error = cursor.capture_error(toml::SYNTAX);
	test::eq(error.line, (sz)2);
	test::eq(error.column, (sz)6);
	test::eq((String)error.snippet[:error.snippet_len], (String)"bb = x");
	test::eq(error.caret_offset, (sz)5);
}
