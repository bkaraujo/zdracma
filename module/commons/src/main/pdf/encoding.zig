//! From the codes and glyph names of the fonts to Unicode.
const std = @import("std");

/// The codes 0x80 to 0x9F of WinAnsi; the others are those of Latin-1.
const high = [32]u21{
    0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD, 0x017D, 0xFFFD,
    0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0xFFFD, 0x017E, 0x0178,
};

pub fn winAnsi(code: u8) u21 {
    return if (code >= 0x80 and code < 0xA0) high[code - 0x80] else code;
}

/// The characters of the glyph names longer than one letter, which a font may use in `/Differences`.
const glyphs = std.StaticStringMap(u21).initComptime(.{
    .{ "AE", 0x00C6 }, .{ "Aacute", 0x00C1 }, .{ "Acircumflex", 0x00C2 }, .{ "Adieresis", 0x00C4 }, .{ "Agrave", 0x00C0 },
    .{ "Aring", 0x00C5 }, .{ "Atilde", 0x00C3 }, .{ "Cacute", 0x0106 }, .{ "Ccedilla", 0x00C7 }, .{ "Ccircumflex", 0x0108 },
    .{ "Eacute", 0x00C9 }, .{ "Ecircumflex", 0x00CA }, .{ "Edieresis", 0x00CB }, .{ "Egrave", 0x00C8 }, .{ "Eth", 0x00D0 },
    .{ "Euro", 0x20AC }, .{ "Gcedilla", 0x0122 }, .{ "Gcircumflex", 0x011C }, .{ "Hcircumflex", 0x0124 }, .{ "Iacute", 0x00CD },
    .{ "Icircumflex", 0x00CE }, .{ "Idieresis", 0x00CF }, .{ "Igrave", 0x00CC }, .{ "Itilde", 0x0128 }, .{ "Jcircumflex", 0x0134 },
    .{ "Kcedilla", 0x0136 }, .{ "Lacute", 0x0139 }, .{ "Lcedilla", 0x013B }, .{ "Nacute", 0x0143 }, .{ "Ncedilla", 0x0145 },
    .{ "Ntilde", 0x00D1 }, .{ "OE", 0x0152 }, .{ "Oacute", 0x00D3 }, .{ "Ocircumflex", 0x00D4 }, .{ "Odieresis", 0x00D6 },
    .{ "Ograve", 0x00D2 }, .{ "Oslash", 0x00D8 }, .{ "Otilde", 0x00D5 }, .{ "Racute", 0x0154 }, .{ "Rcedilla", 0x0156 },
    .{ "Sacute", 0x015A }, .{ "Scedilla", 0x015E }, .{ "Scircumflex", 0x015C }, .{ "Tcedilla", 0x0162 }, .{ "Thorn", 0x00DE },
    .{ "Uacute", 0x00DA }, .{ "Ucircumflex", 0x00DB }, .{ "Udieresis", 0x00DC }, .{ "Ugrave", 0x00D9 }, .{ "Uring", 0x016E },
    .{ "Utilde", 0x0168 }, .{ "Wcircumflex", 0x0174 }, .{ "Yacute", 0x00DD }, .{ "Ycircumflex", 0x0176 }, .{ "Ydieresis", 0x0178 },
    .{ "Zacute", 0x0179 }, .{ "aacute", 0x00E1 }, .{ "acircumflex", 0x00E2 }, .{ "acute", 0x00B4 }, .{ "adieresis", 0x00E4 },
    .{ "ae", 0x00E6 }, .{ "agrave", 0x00E0 }, .{ "ampersand", 0x0026 }, .{ "aring", 0x00E5 }, .{ "asciicircum", 0x005E },
    .{ "asciitilde", 0x007E }, .{ "asterisk", 0x002A }, .{ "at", 0x0040 }, .{ "atilde", 0x00E3 }, .{ "backslash", 0x005C },
    .{ "bar", 0x007C }, .{ "braceleft", 0x007B }, .{ "braceright", 0x007D }, .{ "bracketleft", 0x005B }, .{ "bracketright", 0x005D },
    .{ "brokenbar", 0x00A6 }, .{ "bullet", 0x2022 }, .{ "cacute", 0x0107 }, .{ "ccedilla", 0x00E7 }, .{ "ccircumflex", 0x0109 },
    .{ "cedilla", 0x00B8 }, .{ "cent", 0x00A2 }, .{ "circumflex", 0x02C6 }, .{ "colon", 0x003A }, .{ "comma", 0x002C },
    .{ "copyright", 0x00A9 }, .{ "currency", 0x00A4 }, .{ "dagger", 0x2020 }, .{ "daggerdbl", 0x2021 }, .{ "degree", 0x00B0 },
    .{ "dieresis", 0x00A8 }, .{ "divide", 0x00F7 }, .{ "dollar", 0x0024 }, .{ "eacute", 0x00E9 }, .{ "ecircumflex", 0x00EA },
    .{ "edieresis", 0x00EB }, .{ "egrave", 0x00E8 }, .{ "eight", 0x0038 }, .{ "ellipsis", 0x2026 }, .{ "emdash", 0x2014 },
    .{ "endash", 0x2013 }, .{ "equal", 0x003D }, .{ "eth", 0x00F0 }, .{ "exclam", 0x0021 }, .{ "exclamdown", 0x00A1 }, .{ "fi", 0xFB01 },
    .{ "five", 0x0035 }, .{ "fl", 0xFB02 }, .{ "florin", 0x0192 }, .{ "four", 0x0034 }, .{ "gcedilla", 0x0123 }, .{ "gcircumflex", 0x011D },
    .{ "germandbls", 0x00DF }, .{ "grave", 0x0060 }, .{ "greater", 0x003E }, .{ "guillemotleft", 0x00AB }, .{ "guillemotright", 0x00BB },
    .{ "guilsinglleft", 0x2039 }, .{ "guilsinglright", 0x203A }, .{ "hcircumflex", 0x0125 }, .{ "hyphen", 0x002D }, .{ "iacute", 0x00ED },
    .{ "icircumflex", 0x00EE }, .{ "idieresis", 0x00EF }, .{ "igrave", 0x00EC }, .{ "itilde", 0x0129 }, .{ "jcircumflex", 0x0135 },
    .{ "kcedilla", 0x0137 }, .{ "lacute", 0x013A }, .{ "lcedilla", 0x013C }, .{ "less", 0x003C }, .{ "logicalnot", 0x00AC },
    .{ "macron", 0x00AF }, .{ "minus", 0x2212 }, .{ "mu", 0x00B5 }, .{ "multiply", 0x00D7 }, .{ "nacute", 0x0144 }, .{ "ncedilla", 0x0146 },
    .{ "nine", 0x0039 }, .{ "ntilde", 0x00F1 }, .{ "numbersign", 0x0023 }, .{ "oacute", 0x00F3 }, .{ "ocircumflex", 0x00F4 },
    .{ "odieresis", 0x00F6 }, .{ "oe", 0x0153 }, .{ "ograve", 0x00F2 }, .{ "one", 0x0031 }, .{ "onehalf", 0x00BD },
    .{ "onequarter", 0x00BC }, .{ "onesuperior", 0x00B9 }, .{ "ordfeminine", 0x00AA }, .{ "ordmasculine", 0x00BA }, .{ "oslash", 0x00F8 },
    .{ "otilde", 0x00F5 }, .{ "paragraph", 0x00B6 }, .{ "parenleft", 0x0028 }, .{ "parenright", 0x0029 }, .{ "percent", 0x0025 },
    .{ "period", 0x002E }, .{ "periodcentered", 0x00B7 }, .{ "perthousand", 0x2030 }, .{ "plus", 0x002B }, .{ "plusminus", 0x00B1 },
    .{ "question", 0x003F }, .{ "questiondown", 0x00BF }, .{ "quotedbl", 0x0022 }, .{ "quotedblbase", 0x201E }, .{ "quotedblleft", 0x201C },
    .{ "quotedblright", 0x201D }, .{ "quoteleft", 0x2018 }, .{ "quoteright", 0x2019 }, .{ "quotesinglbase", 0x201A },
    .{ "quotesingle", 0x0027 }, .{ "racute", 0x0155 }, .{ "rcedilla", 0x0157 }, .{ "registered", 0x00AE }, .{ "sacute", 0x015B },
    .{ "scedilla", 0x015F }, .{ "scircumflex", 0x015D }, .{ "section", 0x00A7 }, .{ "semicolon", 0x003B }, .{ "seven", 0x0037 },
    .{ "six", 0x0036 }, .{ "slash", 0x002F }, .{ "space", 0x0020 }, .{ "sterling", 0x00A3 }, .{ "tcedilla", 0x0163 }, .{ "thorn", 0x00FE },
    .{ "three", 0x0033 }, .{ "threequarters", 0x00BE }, .{ "threesuperior", 0x00B3 }, .{ "tilde", 0x02DC }, .{ "trademark", 0x2122 },
    .{ "two", 0x0032 }, .{ "twosuperior", 0x00B2 }, .{ "uacute", 0x00FA }, .{ "ucircumflex", 0x00FB }, .{ "udieresis", 0x00FC },
    .{ "ugrave", 0x00F9 }, .{ "underscore", 0x005F }, .{ "uring", 0x016F }, .{ "utilde", 0x0169 }, .{ "wcircumflex", 0x0175 },
    .{ "yacute", 0x00FD }, .{ "ycircumflex", 0x0177 }, .{ "ydieresis", 0x00FF }, .{ "yen", 0x00A5 }, .{ "zacute", 0x017A },
    .{ "zero", 0x0030 },
});

/// The character of a glyph name: a letter is its own name; `uniXXXX` says it.
pub fn named(name: []const u8) ?u21 {
    if (name.len == 1) return name[0];
    if (name.len == 7 and std.mem.startsWith(u8, name, "uni")) return std.fmt.parseInt(u21, name[3..], 16) catch null;
    return glyphs.get(name);
}
