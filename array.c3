module toml::parser @private;

import std::io;
import std::collections::object @public;

// array = array-open [ array-values ] ws-comment-newline array-close
// array-open = 0x5B ; [
// array-close = 0x5D ; ]
// array-values = ws-comment-newline val ws-comment newline array-sep array-values
// array-values = ws-comment-newline val ws-comment-newline [ array-sep ]
// array-sep = 0x2C ; ,
fn Object*? TomlParser.array(&self)
{
	// array-open
	self.accept('[');

	Object* arr = object::new_obj(self.allocator);
	defer catch arr.free();
	object::object_init_array_if_needed(arr);

	while LOOP: (1)
	{
		self.skip_ws_comment_newline()!;

		if (self.accept(']')) break LOOP;

		arr.push_object(self.value()!);

		self.skip_ws_comment_newline()!;

		switch (self.peek())
		{
			case ',': self.advance()!; continue;
			case ']': self.advance()!; break LOOP;
			default: return toml::SYNTAX~;
		}
	}

	return arr;
}
