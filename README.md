# ByteOracle

用纯 MoonBit 将 `magic(5)` 规则编译成可复用的内存识别器。输入是 `Bytes`，输出包含描述、MIME、扩展名、Apple 标记、强度和规则行号。适用于上传内容分流、内存缓存分类和自定义二进制协议探测。

## 在本地运行

使用 [MoonBit 工具链](https://www.moonbitlang.com/download/)、Node.js 和本机 C 编译工具链（用于 MoonBit native 后端）。本项目在 `moonc v1.0.0-rc2` 和 `moon 0.1.20261207` 上验证。没有第三方运行时依赖。

```sh
moon run examples/identify
```

[示例](examples/identify/main.mbt) 先识别两个图片头，再加载一组自定义日志规则，输出全部匹配。

```text
PNG image | image/png | png | strength 110
WebP image | image/webp | webp | strength 71
Version two archive | application/x-log-v2 | log2 | strength 80
Archive v2.7 | application/x-log | log | strength 60
```

## 接入

在同一工作区的调用包 `moon.pkg` 中导入识别库。

```moonbit
import {
  "zmjknn/byteoracle",
}
```

以下函数演示在内置规则后追加一组版本识别规则。`LOG` 后面的两个字节分别是主版本和次版本。`&0` 从上一层实际读完的位置继续，`\b` 让小数点紧贴主版本号。

```moonbit
fn read_log() -> String? raise @byteoracle.RuleError {
  let rules =
    #|0 string LOG Archive
    #|!:mime application/x-log
    #|!:ext log
    #|>&0 ubyte x v%u
    #|>>&0 ubyte x \b.%u
  let db = @byteoracle.builtin().append(rules)
  db.identify(b"LOG\x02\x07").map(hit => hit.description)
}
```

结果为 `Some("Archive v2.7")`。建议在加载配置时编译一次，随后对多份数据重复调用。

只需要一个结果时用 `identify`。引擎在编译时按强度和源码顺序排列顶层规则，找到首个可报告的匹配后即可返回。`explain` 在同一次查找中收集字节证据。需要完整列表时用 `all`。如果顶层含有 `default`，`all` 会先按源码顺序处理 `clear` 和 `default`，再对命中排序。所有模式都按源码顺序执行子规则。

| 接口 | 行为 |
| --- | --- |
| `builtin()` | 加载 [内置规则](builtin.mbt)，无命中时检查非空、无异常控制字节的 ASCII 或 UTF-8 文本 |
| `compile(source)` | 只编译给定规则，不添加任何推断。语法或引用错误抛出 `Invalid(行号, 原因)` |
| `db.append(extra)` | 合并后重新编译，返回新引擎，原引擎保持不变。行号按合并后的文本计算 |
| `db.identify(data)` | 返回 `Hit?`。无匹配时为 `None` |
| `db.explain(data)` | 返回最强匹配及其证据。每条证据给出规则行号和字节区间 `[start, end)`，可用于高亮文件头。搜索使用实际命中位置，否定搜索记录已检查的窗口。控制指令和纯文本兜底不产生证据 |
| `db.all(data)` | 对应 continue 模式，按强度降序返回所有顶层命中，同分按源文件顺序 |
| `signatures` | 可直接查看或组合的内置规则文本，`compile(signatures)` 不附加纯文本兜底 |

`Hit` 的字段为 `description`、`mime`、`extensions`、`apple`、`strength` 和 `line`。可选标记缺失时返回 `None`，扩展名缺失时返回空数组。文本兜底的行号为 0，源规则从 1 开始。完整接口见 [pkg.generated.mbti](pkg.generated.mbti)。

## 规则语义

每行依次为偏移、类型、条件和可省略的消息。空行和以 `#` 开头的行会被忽略。`>` 个数表示层级。子规则只在父规则成功时运行，同级规则按原顺序独立检查。空消息可以用作容器筛选，例如 `RIFF` 后还需要再匹配 `WEBP` 或 `WAVE` 才报告具体类型。

```text
0 string RIFF
>8 string WEBP WebP image
!:mime image/webp
!:ext webp
>8 string WAVE WAVE audio
!:mime audio/wav
!:ext wav
```

### 定位与复用

- 十进制、`0x` 十六进制、前导 `0` 八进制。`-4` 从文件尾向前四字节，`&+2` 和 `&-2` 相对于父匹配的结束位置。同级分支互不移动对方的游标。
- `(0x3c.l)` 读取小端 32 位地址，`(2.S-1)` 读取大端 16 位地址后减一。指针支持一次 `+ - * / % & | ^` 运算，如 `(0.s*4)` 将记录序号换算为字节位置。`.` 无符号，`,` 有符号。`b/s/l/q` 分别读取 1/2/4/8 字节，大写使用大端。`m/M` 为 PDP-11 中端，`i/I` 为 ID3。默认读取小端 32 位字。`&(2.b)` 把指针值加到父匹配末尾，`(&2.b)` 从父匹配末尾再向后两字节读取指针。
- `0 name record` 定义命名组，`8 use record` 把组内地址基准移到字节 8，包括间接读取的位置与目标。`use ^record` 或 `use \^record` 反转大小端。编译期检查前向引用、自递归和互递归。层级求值与循环检测都使用显式数据结构。
- `default x` 只在同一父节点下自上次 `clear x` 以来没有兄弟命中时触发。`clear` 清除该层命中状态，已拼接的内容保留。

### 读取与比较

| 类别 | 支持范围 |
| --- | --- |
| 整数 | `byte`、`short`、`long`、`quad` 为 1、2、4、8 字节。`u` 切换无符号比较，`be`/`le` 指定字节序。`melong` 和 `medate` 按 PDP-11 中端序读取。普通多字节数默认小端，`id3` 默认大端，每字节取低 7 位 |
| 数值条件 | `= < > ! & ^ ~ x`。`&` 要求指定位全为 1，`^` 要求至少一位为 0，`~` 将操作数按位取反。类型后的 `& + - * / % ^` 在比较前应用 |
| 实数与日期 | IEEE 754 `float` / `double`，`date` / `qdate` 采用 Unix 秒，均支持 `be` / `le`。日期 `%s` 固定输出 UTC，如 `1970-01-01T00:00:00Z` |
| 字符串 | `string`、`lestring16`、`bestring16` 和 `search[/N]` 支持 `= < > ! x`。支持 `\0`、`\012`、`\377`、`\x89`、`\n`、`\t`、`\r`、`\\`、转义空格和转义比较符 |
| Pascal 字符串 | `pstring` 的 `B` 为一字节长度，`H/h` 和 `L/l` 为大端/小端 2、4 字节长度。`J` 表示长度包含长度字段本身。先验证完整长度，再读取内容 |
| 消息 | `%s %d %u %x %X %o %c %f %g %%`，支持常用宽度、补零、整数和浮点精度。`%.Ns` 限制输出的 UTF-8 字节数，只保留完整字符，不改变匹配游标。字段宽度上限 4096，浮点精度上限 128。无效 UTF-8 字节在消息中替换为 U+FFFD，匹配仍按原始字节执行 |

`x` 仍要求数据可读。`string/N x` 最多读取 N 字节，0 表示不限。字符串通配读到 NUL 或窗口末尾，结束位置不包含 NUL。越界、截断、非法指针和超长字段不会触发越界读取。`!:mime`、`!:ext`（用 `/` 分隔）、`!:apple` 由命中分支按顺序覆盖对应字段。

### 强度与兼容边界

基础分参考 `file -l` 的黑盒结果。数值宽度分为字节数乘 10，普通字符串按模式字节数乘 10，Pascal 包含长度前缀，宽字符串按模式字节数乘 5。搜索模式长度为 n 时，宽度分为 `n × max(1, floor(10/n))`。等值测试加 30，位测试加 10，大小比较使用宽度分，通配和不等从 0 起算。`!:strength` 对所属顶层规则执行 `+ - * /` 调整，操作数为 0 至 255，禁止除零。普通规则最低 1 分，空顶层消息另加 1 分，`default` 为 0 分。

本库实现明确的 `magic(5)` 子集。下列约定影响与不同版本 `file` 的对照。

- `search/N` 要求完整匹配落在 N **字节**窗口内，省略 N 搜索到末尾。部分上游版本按候选起始位置数计数。
- `string/c` 使用 ASCII 双向大小写折叠，`/C` 只放宽模式中的大写。`/b` 和 `/w` 允许空白省略，`/B` 和 `/W` 压缩空白且保留最少空白数。`/f` 要求匹配后紧跟空白、NUL 或字段末尾，`/t` 要求输入是文本，`/T` 去除输出首尾空白。不同版本手册对 `/b`、`/c` 的含义有所不同。
- 字节偏移和搜索长度使用 32 位有符号索引，地址运算用 64 位检查后再下标访问。浮点格式从最短可往返十进制表示舍入，极端精度下可能与 C `printf` 存在尾数差异。
- 仅处理内存数据，不依赖 C libmagic、外部命令、系统规则库或文件系统元信息。不解压容器，不识别符号链接或设备节点，不加载 `.mgc`，未实现 POSIX 正则等扩展。识别结果表示头部特征，不能证明文件完整或可信。

## 格式覆盖与验证

内置图片、归档、文档、音视频、可执行文件、数据库和文本特征，包括 PNG、JPEG、GIF、WebP、PDF、ZIP、gzip、Zstandard、TAR、XZ、7-Zip、RAR、bzip2、LZ4、ELF、Mach-O、PE、WASM、SQLite、ID3/MP3、WAVE、AVI、FLAC、Ogg、MP4、AVIF、HEIC、QuickTime 以及 UTF-8/16/32 BOM。PE 需要从 `0x3c` 定位到 `PE\0\0`，单独的 `MZ` 不足以命中。

```sh
moon fmt --check
moon check --deny-warn
moon build
moon test --target all
moon test --target all --release
moon run examples/identify
```

### 性能复测

在同一台机器、相同工具链下运行 `moon bench --target native --release`。除编译基准外，样本生成和规则编译均在计时区间外。[基准源码](performance_bench_test.mbt) 覆盖以下负载。

| 负载 | 如何解读 |
| --- | --- |
| 内置规则编译 | 构造完整识别器的一次性开销，包含排序和引用检查 |
| 四份内存样本 | 每轮识别 PNG、WebP、SQLite 和未知二进制数据各一次 |
| 64 KiB 搜索 | 目标位于窗口末尾，需要搜索到最后一个可能的位置 |
| 256 条规则同时命中 | `best` 首条即可命中，`sorted` 需要生成全部 256 个结果。这是提前结束最有利的情况 |
| 1,024 条同前缀规则 | 匹配靠后的签名，测量大量候选不命中时的开销 |
| 64 KiB 纯文本 | 没有匹配的二进制特征，需要扫描全文确认字符类型 |

具体耗时受数据分布和运行后端影响。自定义规则若包含大范围搜索，建议结合实际输入设置 `search/N` 的窗口上限。

[对照测试](oracle_test.mbt) 保存了用 `file` 5.48 的 `file -m cases` 与 `file --mime-type -m cases` 实测的五组描述和 MIME。复核时将规则字符串逐行去掉 MoonBit 的 `#|` 前缀保存为 `cases`，按测试中各个 `Bytes` 字面量写出原始样本，再将样本路径传给上述命令。常规测试直接使用固化的期望值，无需安装 `file`。

## 许可与参考

[Apache-2.0](LICENSE) 使用 [SPDX 发布的完整文本](https://github.com/spdx/license-list-data/blob/main/text/Apache-2.0.txt)。模块由 [moon.mod](moon.mod) 描述，旧格式的 [JSON 元数据](docs/metadata/moon.mod.json) 供使用旧清单格式的工具查阅。当前版本的 Moon 遇到两个根清单时会发出警告。

引擎及内置规则独立编写，未引入上游实现、Magdir 规则或第三方样本。规则语义参考 [file/file](https://github.com/file/file) 的 [magic(5) 上游手册](https://github.com/file/file/blob/master/doc/magic.man) 和 [Debian 手册](https://manpages.debian.org/testing/libmagic1t64/magic.5.en.html)。[man7 入口](https://man7.org/linux/man-pages/man5/magic.5.html) 在编写时返回 404。

格式依据包括 [MPEG 音频帧头](https://www.datavoyage.com/mpgscript/mpeghdr.htm)、[PNG 规范](https://www.w3.org/TR/png-3/)、[WebP RIFF 容器](https://developers.google.com/speed/webp/docs/riff_container)、[SQLite 文件头](https://www.sqlite.org/fileformat.html)、[Microsoft PE 格式](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format) 和[常用文件签名表](https://en.wikipedia.org/wiki/List_of_file_signatures)。
