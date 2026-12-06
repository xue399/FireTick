"""构造参数检查：调用本仓库自己写的 widget 时，命名参数必须是它真有的。

没有 Dart 分析器时，这个脚本补上最容易写错的一类编译错误：
`FtListRow(...)` 里写了一个它根本没有的参数名，或者给它传了位置参数。

做法（正则级近似，够用即可）：
1. 按 `class X` 切分文件，收集类体里出现的 `this.<name>` 与 `super.<name>`
   （本仓库的构造函数全部用命名参数 + 字段转发，所以这些就是可用的参数名）；
2. 找调用点 `X(...)` / `X<T>(...)`，剥离字符串与注释后按顶层逗号切参数；
3. 命名参数不在集合里 → 报错；出现位置参数 → 报错（我们的 widget 都只收命名参数）。
"""
import re
import sys
import pathlib

LIB = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "mobile/lib").resolve()
FILES = sorted(LIB.rglob("*.dart"))


def strip_code(text: str) -> str:
    """把字符串和注释替换成等长空白，便于做括号/逗号切分。"""
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
            continue
        if text.startswith("/*", i):
            depth = 1
            j = i + 2
            while j < n and depth:
                if text.startswith("/*", j):
                    depth += 1
                    j += 2
                elif text.startswith("*/", j):
                    depth -= 1
                    j += 2
                else:
                    j += 1
            out.append("".join(ch if ch == "\n" else " " for ch in text[i:j]))
            i = j
            continue
        m = re.match(r"r('''|\"\"\"|'|\")", text[i:])
        if m:
            quote = m.group(1)
            j = i + 1 + len(quote)
            while j < n and not text.startswith(quote, j):
                j += 1
            j += len(quote)
            out.append("".join(ch if ch == "\n" else " " for ch in text[i:j]))
            i = j
            continue
        if c in "'\"":
            quote = c * 3 if text.startswith(c * 3, i) else c
            j = i + len(quote)
            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue
                if text.startswith(quote, j):
                    j += len(quote)
                    break
                j += 1
            out.append("".join(ch if ch == "\n" else " " for ch in text[i:j]))
            i = j
            continue
        out.append(c)
        i += 1
    return "".join(out)


def class_regions(code: str):
    """返回 [(类名, 起始偏移)]，区域到下一个 `class ` 或文件结尾。"""
    hits = [(m.group(1), m.start()) for m in re.finditer(r"^class\s+(\w+)", code, re.M)]
    regions = []
    for idx, (name, start) in enumerate(hits):
        end = hits[idx + 1][1] if idx + 1 < len(hits) else len(code)
        regions.append((name, code[start:end]))
    return regions


def balanced(code: str, open_index: int):
    """从 open_index 处的 '(' 开始，返回 (内容, 结束下标)。"""
    depth = 0
    for i in range(open_index, len(code)):
        ch = code[i]
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0:
                return code[open_index + 1 : i], i
    return "", len(code)


def split_args(inner: str):
    args = []
    depth = 0
    current = []
    for ch in inner:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == "," and depth == 0:
            args.append("".join(current))
            current = []
        else:
            current.append(ch)
    if "".join(current).strip():
        args.append("".join(current))
    return [a.strip() for a in args if a.strip()]


raw_texts = {p: strip_code(p.read_text(encoding="utf-8")) for p in FILES}

params = {}
for path, code in raw_texts.items():
    for name, region in class_regions(code):
        names = set(re.findall(r"\b(?:this|super)\.(\w+)", region))
        # 构造函数里「普通命名参数 + 初始化列表赋给字段」也算可用参数名
        ctor = re.search(rf"\b{re.escape(name)}\s*(?:<[^<>()]*>)?\s*\(", region)
        if ctor:
            inner, _ = balanced(region, ctor.end() - 1)
            # 命名参数会被一对花括号包住，先脱掉再按逗号切
            stripped = inner.strip()
            if stripped.startswith("{") and stripped.endswith("}"):
                inner = stripped[1:-1]
            for arg in split_args(inner):
                tail = re.search(r"([a-z_]\w*)\s*$", arg.replace("this.", "").replace("super.", ""))
                if tail:
                    names.add(tail.group(1))
        if names:
            params.setdefault(name, set()).update(names)

problems = []
for path, code in raw_texts.items():
    for m in re.finditer(r"(?<![\w.])([A-Z]\w*)\s*(?:<[^<>()]*>)?\s*\(", code):
        name = m.group(1)
        if name not in params:
            continue
        inner, _ = balanced(code, m.end() - 1)
        # 构造函数声明本身也会匹配到，跳过（里面有 this. / super.）
        if re.search(r"\b(?:this|super)\.", inner) or "required " in inner:
            continue
        for arg in split_args(inner):
            arg = arg.strip()
            if not arg or arg.startswith("..."):
                continue
            named = re.match(r"^([A-Za-z_]\w*)\s*:(?!:)", arg)
            if named:
                if named.group(1) not in params[name]:
                    line = code[: m.start()].count("\n") + 1
                    problems.append(
                        f"{path}:{line}: {name}(...) has no parameter '{named.group(1)}'"
                        f" (known: {', '.join(sorted(params[name]))})"
                    )
            elif not arg.startswith("//"):
                # 我们的 widget 全部只收命名参数，出现纯表达式参数基本就是写错位置了
                if re.match(r"^[\w.'\"\[\]!.]+$", arg):
                    line = code[: m.start()].count("\n") + 1
                    problems.append(f"{path}:{line}: {name}(...) got a positional arg {arg!r}")

print(f"own classes checked: {len(params)}")
if problems:
    for p in problems:
        print(" -", p)
    sys.exit(1)
print("OK: constructor named parameters match declarations")
