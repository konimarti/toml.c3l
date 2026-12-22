module toml::time;

import std::time, std::io;
import toml::parser @public;

<* Parse a TomlDateTime from String; surrounding whitespace is ignored. *>
fn TomlDateTime? parse(String input) => parser::parse_datetime(input.trim());

enum TomlDateTimeKind
{
	DATE_ONLY,
	TIME_ONLY,
	LOCAL_DATE_TIME,
	OFFSET_DATE_TIME,
}

struct TomlDateTime (Printable)
{
	TomlDateTimeKind kind;
	int year, month, day;
	int hour, minute, second;
	int nanosecond;
	int offset_hour, offset_minute;
	int offset_sign;
	bool tz_utc;
}

const DATE_FMT @local      = "%04d-%02d-%02d";
const TIME_FMT @local      = "%02d:%02d:%02d";
const OFFSET_FMT @local    = "%02d:%02d";
const DATE_TIME_FMT @local = "%04d-%02d-%02d %02d:%02d:%02d";

fn int TomlDateTime.offset_seconds(&self) => self.offset_hour * 3600 + self.offset_minute * 60;
fn sz? TomlDateTime.to_format(&self, Formatter* f) @dynamic
{
	sz n;
	switch (self.kind)
	{
		case DATE_ONLY:
			n += f.printf(DATE_FMT, self.year, self.month, self.day)!;
		case LOCAL_DATE_TIME:
			n += f.printf(DATE_TIME_FMT, self.year, self.month, self.day, self.hour, self.minute, self.second)!;
			if (self.nanosecond > 0) n += f.printf(".%d", self.nanosecond / 1000)!;
		case OFFSET_DATE_TIME:
			n += f.printf(DATE_TIME_FMT, self.year, self.month, self.day, self.hour, self.minute, self.second)!;
			if (self.nanosecond > 0) n += f.printf(".%d", self.nanosecond / 1000)!;
			if (self.tz_utc)
			{
				n += f.print("Z")!;
			}
			else
			{
				int off_secs = self.offset_seconds();
				n += f.print(self.offset_sign < 0 ? "-" : "+")!;
				n += f.printf(OFFSET_FMT, self.offset_hour, self.offset_minute)!;
			}
		case TIME_ONLY:
			n += f.printf(TIME_FMT, self.hour, self.minute, self.second)!;
			if (self.nanosecond > 0) n += f.printf(".%d", self.nanosecond / 1000)!;
	}
	return n;
}

// Performs crude validation of the date time data
fn bool TomlDateTime.valid_ranges(&self)
{
	switch (self.kind)
	{
		case DATE_ONLY:
		case LOCAL_DATE_TIME:
		case OFFSET_DATE_TIME:
			if (self.year < 0 || self.year > 9999) return false;
			if (self.month < 1 || self.month > 12) return false;
			if (self.day < 1 || self.day > 31) return false;

			if (self.offset_hour < 0 || self.offset_hour > 24) return false;
			if (self.offset_minute < 0 || self.offset_minute > 60) return false;

			nextcase;
		case TIME_ONLY:
			if (self.hour < 0 || self.hour > 23) return false;
			if (self.minute < 0 || self.minute > 59) return false;
			if (self.second < 0 || self.second > 60) return false;
	}

	// Leap-year
	bool leap = (self.year % 4 == 0 && self.year % 100 != 0) ||
		(self.year % 400 == 0);

	// February checks
	if (self.month == 2 && self.day > (leap ? 29 : 28)) return false;


	return true;
}

const long YEAR_0_TO_EPOCH_SECONDS = -719528L * 86400L; // 0000-01-01 to 1970-01-01

<* Fields stay as written; for an offset date-time `time` is the UTC instant. Faults with VALUE_OUT_OF_RANGE for an offset outside -12:00..+14:00 and for second 60, the ranges of `DateTime`. *>
fn DateTime? TomlDateTime.date_time(&self)
{
	if (self.second == 60) return types::VALUE_OUT_OF_RANGE~;

	DateTime dt;
	switch (self.kind)
	{
		case DATE_ONLY:
		case LOCAL_DATE_TIME:
		case OFFSET_DATE_TIME:
			dt = datetime::at(
				self.year, Month::from_ordinal(self.month - 1), self.day,
				self.hour, self.minute, self.second, 0);
			dt.usec = self.nanosecond / 1000;
		case TIME_ONLY:
			// Year 0 lies before the epoch; libc timegm/gmtime_r fail there on macOS and
			// Windows, so fill the fields by hand (0000-01-01 is a Saturday).
			dt = {
				.usec = self.nanosecond / 1000,
				.sec = (char)self.second,
				.min = (char)self.minute,
				.hour = (char)self.hour,
				.day = 1,
				.month = JANUARY,
				.weekday = SATURDAY,
				.year = 0,
				.year_day = 0,
			};
			long seconds = YEAR_0_TO_EPOCH_SECONDS + self.hour * 3600L + self.minute * 60L + self.second;
			dt.time = (Time)(seconds * (long)time::SEC + dt.usec);
	}

	if (self.kind == OFFSET_DATE_TIME)
	{
		int gmt_offset = self.offset_sign * self.offset_seconds();
		if (gmt_offset < -12 * 3600 || gmt_offset > 14 * 3600) return types::VALUE_OUT_OF_RANGE~;
		dt = dt.with_gmt_offset(gmt_offset).date_time;
	}

	return dt;
}
