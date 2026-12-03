const std = @import("std");

extern fn fotone_webview_parse_vcard([*]u16, [*]u8, usize, [*]const u8, usize, [*]u8) usize;

test "vcards give the fields forms ask for" {
    var offsets: [20]u16 = @splat(0);
    var buffer: [2048]u8 = undefined;
    var scratch: [1024]u8 = undefined;
    const raw = "BEGIN:VCARD\r\nVERSION:3.0\r\nN:Rossi;Anna;;;\r\nitem1.EMAIL;TYPE=INTERNET:anna@example.org\r\nTEL;TYPE=CELL:+39 333 1234\r\nORG:Esempio\\, Srl;Ricerca\r\nADR;TYPE=HOME:;;Via Roma 1;Milano;MI;20100;Ital\r\n ia\r\nEND:VCARD\r\n";
    const used = fotone_webview_parse_vcard(&offsets, &buffer, 0, raw.ptr, raw.len, &scratch);
    const expected = [_][]const u8{
        "Anna Rossi",
        "Anna",
        "Rossi",
        "anna@example.org",
        "+39 333 1234",
        "Esempio, Srl",
        "Via Roma 1",
        "Milano",
        "20100",
        "Italia",
    };
    for (expected, 0..) |value, index| {
        const start = offsets[index * 2];
        const end = start + offsets[index * 2 + 1];
        try std.testing.expect(end <= used and used <= buffer.len);
        try std.testing.expectEqualStrings(value, buffer[start..end]);
    }
}
