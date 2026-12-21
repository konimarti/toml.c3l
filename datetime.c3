module toml::parser @private;

import toml::time;

const int NANOSECOND_DIGITS = 9;

// date-time = date [ ( "T" / "t" / " " ) time [ offset ] ] / time
fn TomlDateTime? parse_datetime(String input) @public
{
	TomlCursor cursor;
	cursor.init(input);
	TomlDateTime result;

	// a time and a date both start with two digits, the next byte tells them apart
	int first_two = read_digits(&cursor, 2)!;
	if (cursor.peek() == ':')
	{
		result.kind = TIME_ONLY;
		result.hour = first_two;
		read_rest_of_time(&cursor, &result)!;
	}
	else
	{
		result.kind = DATE_ONLY;
		read_rest_of_date(&cursor, &result, first_two)!;
		if (cursor.accept('T') || cursor.accept('t') || cursor.accept(' '))
		{
			result.kind = LOCAL_DATE_TIME;
			result.hour = read_digits(&cursor, 2)!;
			read_rest_of_time(&cursor, &result)!;
			if (read_offset(&cursor, &result)!) result.kind = OFFSET_DATE_TIME;
		}
	}

	if (!cursor.at_end()) return toml::SYNTAX~;
	if (!in_range(&result)) return toml::SYNTAX~;
	return result;
}

fn int? read_digits(TomlCursor* cursor, int count)
{
	int value = 0;
	for (int i = 0; i < count; i++)
	{
		char c = cursor.peek();
		if (!c.is_digit()) return toml::SYNTAX~;
		value = value * 10 + (c - '0');
		cursor.advance();
	}
	return value;
}

fn void? read_rest_of_date(TomlCursor* cursor, TomlDateTime* result, int century)
{
	result.year = century * 100 + read_digits(cursor, 2)!;
	cursor.expect('-')!;
	result.month = read_digits(cursor, 2)!;
	cursor.expect('-')!;
	result.day = read_digits(cursor, 2)!;
}

fn void? read_rest_of_time(TomlCursor* cursor, TomlDateTime* result)
{
	cursor.expect(':')!;
	result.minute = read_digits(cursor, 2)!;
	cursor.expect(':')!;
	result.second = read_digits(cursor, 2)!;
	if (cursor.accept('.')) result.nanosecond = read_fraction(cursor)!;
}

fn int? read_fraction(TomlCursor* cursor)
{
	if (!cursor.peek().is_digit()) return toml::SYNTAX~;
	int value = 0;
	int kept = 0;
	while (cursor.peek().is_digit())
	{
		if (kept < NANOSECOND_DIGITS)
		{
			value = value * 10 + (cursor.peek() - '0');
			kept++;
		}
		cursor.advance();
	}
	for (; kept < NANOSECOND_DIGITS; kept++) value *= 10;
	return value;
}

// offset = "Z" / "z" / ( "+" / "-" ) HH ":" MM
fn bool? read_offset(TomlCursor* cursor, TomlDateTime* result)
{
	if (cursor.accept('Z') || cursor.accept('z'))
	{
		result.tz_utc = true;
		return true;
	}
	if (cursor.accept('+'))
	{
		result.offset_sign = 1;
	}
	else if (cursor.accept('-'))
	{
		result.offset_sign = -1;
	}
	else
	{
		return false;
	}
	result.offset_hour = read_digits(cursor, 2)!;
	cursor.expect(':')!;
	result.offset_minute = read_digits(cursor, 2)!;
	return true;
}

fn bool is_leap_year(int year) => (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

fn int days_in_month(int year, int month)
{
	switch (month)
	{
		case 2: return is_leap_year(year) ? 29 : 28;
		case 4:
		case 6:
		case 9:
		case 11: return 30;
		default: return 31;
	}
}

fn bool in_range(TomlDateTime* value)
{
	if (value.kind != TIME_ONLY)
	{
		if (value.month < 1 || value.month > 12) return false;
		if (value.day < 1 || value.day > days_in_month(value.year, value.month)) return false;
	}
	if (value.kind != DATE_ONLY)
	{
		if (value.hour > 23 || value.minute > 59 || value.second > 60) return false;
	}
	if (value.kind == OFFSET_DATE_TIME && !value.tz_utc)
	{
		if (value.offset_hour > 23 || value.offset_minute > 59) return false;
	}
	return true;
}
