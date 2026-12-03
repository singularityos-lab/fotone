const std = @import("std");

extern fn fotone_authn_message(c_int) ?[*:0]const u8;
extern fn fotone_authn_valid_pin([*:0]const u8, [*:0]const u8, u64) bool;

test "statuses map to messages" {
    try std.testing.expect(fotone_authn_message(4) != null);
    try std.testing.expect(fotone_authn_message(11) == null);
    try std.testing.expect(fotone_authn_message(99) == null);
}

test "a new pin must match and be long enough" {
    try std.testing.expect(fotone_authn_valid_pin("1234", "1234", 0));
    try std.testing.expect(!fotone_authn_valid_pin("1234", "1235", 0));
    try std.testing.expect(!fotone_authn_valid_pin("123", "123", 0));
    try std.testing.expect(!fotone_authn_valid_pin("123456", "123456", 8));
}
