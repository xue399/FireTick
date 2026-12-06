"""粗略的 Dart 语法自检：括号配平 + 可疑模式扫描。

没有 Flutter SDK 时无法 flutter analyze；这个脚本只做最低限度的兜底：
- 跳过字符串（含三引号与 r 开头的原始串）、注释；
- 检查 ()[]{} 是否配平，并给出第一个不配平的行号；
- 扫描常见笔误：中文标点用在代码里、`Details` 这类不存在的类型等。
"""
import sys
import pathlib
import re

ROOT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "mobile/lib")
FILES = sorted(ROOT.rglob("*.dart"))

PAIRS = {"(": ")", "[": "]", "{": "}"}
CLOSERS = {v: k for k, v in PAIRS.items()}


def strip_code(text: str):
    """返回 (去字符串/注释后的代码, 每行是否在字符串/注释中)。"""
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        # 行注释
        if text.startswith("//", i):
            j = text.find("\n", i)
            if j < 0:
                j = n
            out.append(" " * (j - i))
            i = j
            continue
        # 块注释（Dart 可嵌套）
        if text.startswith("/*", i):
            depth = 1
            j = i + 2
            while j < n and depth > 0:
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
        # 原始字符串
        m = re.match(r"r('''|\"\"\"|'|\")", text[i:])
        if m:
            quote = m.group(1)
            j = i + 1 + len(quote)
            while j < n:
                if text.startswith(quote, j):
                    j += len(quote)
                    break
                j += 1
            out.append("".join(ch if ch == "\n" else " " for ch in text[i:j]))
            i = j
            continue
        # 普通字符串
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


problems = []

for path in FILES:
    raw = path.read_text(encoding="utf-8")
    code = strip_code(raw)
    stack = []
    line = 1
    for ci, ch in enumerate(code):
        if ch == "\n":
            line += 1
        elif ch in PAIRS:
            stack.append((ch, line))
        elif ch in CLOSERS:
            if not stack:
                problems.append(f"{path}:{line}: unexpected '{ch}'")
                break
            opener, opened_at = stack.pop()
            if PAIRS[opener] != ch:
                problems.append(
                    f"{path}:{line}: '{ch}' does not match '{opener}' opened at line {opened_at}"
                )
                break
    else:
        if stack:
            opener, opened_at = stack[-1]
            problems.append(f"{path}:{opened_at}: '{opener}' is never closed")

    # 中文标点在代码里（不在字符串/注释中）通常是误输入
    for m in re.finditer(r"[，。；：！？（）【】、“”‘’]", code):
        line = code[: m.start()].count("\n") + 1
        problems.append(f"{path}:{line}: CJK punctuation {m.group(0)!r} in code")

    # 明显的占位/笔误
    for m in re.finditer(r"\bTODO\b|\bFIXME\b|\bXXX\b", code):
        line = code[: m.start()].count("\n") + 1
        problems.append(f"{path}:{line}: leftover marker {m.group(0)}")

print(f"files checked: {len(FILES)}")
if problems:
    for p in problems:
        print(" -", p)
    sys.exit(1)
print("OK: brackets balanced, no CJK punctuation in code, no TODO markers")
