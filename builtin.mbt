///|
/// Original signatures. Container branches require the inner discriminator
/// before emitting any metadata. See README for the format references.
pub let signatures : String =
  #|0 string \x89PNG\r\n\x1a\n PNG image
  #|!:mime image/png
  #|!:ext png
  #|>12 string IHDR
  #|>>16 ubelong x %u
  #|>>>&0 ubelong x \bx%u
  #|0 string \xff\xd8\xff JPEG image
  #|!:mime image/jpeg
  #|!:ext jpg/jpeg/jpe
  #|0 string GIF87a GIF image (87a)
  #|!:mime image/gif
  #|!:ext gif
  #|0 string GIF89a GIF image (89a)
  #|!:mime image/gif
  #|!:ext gif
  #|0 string RIFF
  #|>8 string WEBP WebP image
  #|!:mime image/webp
  #|!:ext webp
  #|>8 string WAVE WAVE audio
  #|!:mime audio/wav
  #|!:ext wav
  #|>8 string AVI\  AVI video
  #|!:mime video/x-msvideo
  #|!:ext avi
  #|0 string %PDF- PDF document
  #|!:mime application/pdf
  #|!:ext pdf
  #|0 string PK\003\004 ZIP archive
  #|!:mime application/zip
  #|!:ext zip
  #|0 string PK\005\006 Empty ZIP archive
  #|!:mime application/zip
  #|!:ext zip
  #|0 string \x1f\x8b gzip stream
  #|!:mime application/gzip
  #|!:ext gz
  #|0 string \x28\xb5\x2f\xfd Zstandard frame
  #|!:mime application/zstd
  #|!:ext zst
  #|0 string \xfd7zXZ\0 XZ stream
  #|!:mime application/x-xz
  #|!:ext xz
  #|0 string 7z\xbc\xaf\x27\x1c 7-Zip archive
  #|!:mime application/x-7z-compressed
  #|!:ext 7z
  #|0 string Rar!\x1a\x07
  #|>&0 byte 0 RAR 1.5-4.x archive
  #|!:mime application/vnd.rar
  #|!:ext rar
  #|>&0 string \x01\0 RAR 5 archive
  #|!:mime application/vnd.rar
  #|!:ext rar
  #|0 string BZh
  #|>&0 byte >48
  #|>>3 byte <58 bzip2 stream (block size %c00 kB)
  #|!:mime application/x-bzip2
  #|!:ext bz2
  #|0 string \x04\x22\x4d\x18 LZ4 frame
  #|!:mime application/x-lz4
  #|!:ext lz4
  #|257 string ustar TAR archive
  #|!:mime application/x-tar
  #|!:ext tar
  #|0 string \x7fELF ELF object
  #|!:mime application/x-elf
  #|!:ext elf
  #|>4 byte 1 (32-bit)
  #|>4 byte 2 (64-bit)
  #|0 belong 0xfeedface Mach-O 32-bit
  #|!:mime application/x-mach-binary
  #|!:ext macho
  #|0 lelong 0xfeedface Mach-O 32-bit
  #|!:mime application/x-mach-binary
  #|!:ext macho
  #|0 belong 0xfeedfacf Mach-O 64-bit
  #|!:mime application/x-mach-binary
  #|!:ext macho
  #|0 lelong 0xfeedfacf Mach-O 64-bit
  #|!:mime application/x-mach-binary
  #|!:ext macho
  #|0 string MZ
  #|>(0x3c.l) string PE\0\0 Windows PE executable
  #|!:mime application/vnd.microsoft.portable-executable
  #|!:ext exe/dll
  #|0 string \0asm WebAssembly module
  #|!:mime application/wasm
  #|!:ext wasm
  #|0 string SQLite\ format\ 3\0 SQLite 3 database
  #|!:mime application/vnd.sqlite3
  #|!:ext sqlite/sqlite3/db
  #|0 string ID3 MP3 audio with ID3
  #|!:mime audio/mpeg
  #|!:ext mp3
  #|# Require the entire frame header and reject reserved version, bit rate,
  #|# sample rate and emphasis codes before reporting untagged Layer III.
  #|0 ubeshort&0xffe6 0xffe2
  #|>1 ubyte&0x18 !0x08
  #|>>2 ubyte&0xf0 !0xf0
  #|>>>2 ubyte&0x0c !0x0c
  #|>>>>3 ubyte&3 !2 MPEG Layer III audio
  #|!:mime audio/mpeg
  #|!:ext mp3
  #|0 string fLaC FLAC audio
  #|!:mime audio/flac
  #|!:ext flac
  #|0 string OggS Ogg stream
  #|!:mime application/ogg
  #|!:ext ogg
  #|4 string ftyp
  #|>8 string avif AVIF image
  #|!:mime image/avif
  #|!:ext avif
  #|>8 string heic HEIC image
  #|!:mime image/heic
  #|!:ext heic
  #|>8 string qt\ \  QuickTime movie
  #|!:mime video/quicktime
  #|!:ext mov
  #|>8 string M4A\  MPEG-4 audio
  #|!:mime audio/mp4
  #|!:ext m4a
  #|>0 default x MP4 video
  #|!:mime video/mp4
  #|!:ext mp4
  #|0 string \xef\xbb\xbf UTF-8 text (BOM)
  #|!:mime text/plain
  #|!:ext txt
  #|0 string \xff\xfe UTF-16LE text
  #|!:mime text/plain
  #|!:ext txt
  #|0 string \xfe\xff UTF-16BE text
  #|!:mime text/plain
  #|!:ext txt
  #|0 string \xff\xfe\0\0 UTF-32LE text
  #|!:mime text/plain
  #|!:ext txt
  #|0 string \0\0\xfe\xff UTF-32BE text
  #|!:mime text/plain
  #|!:ext txt

///|
/// Built-in signatures plus a UTF-8 fallback for unmatched printable data.
pub fn builtin() -> Engine {
  build(signatures, true) catch {
    _ => abort("invalid built-in signature database")
  }
}
