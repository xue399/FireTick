"""跨文件引用检查：本仓库自己声明的类型，用了就必须 import。

没有 Dart 分析器时，这个脚本补一个最容易犯的编译错误：
在 A 文件里用了只存在于 B 文件的类，却忘了 `import`。

规则：
1. 收集 mobile/lib 下每个文件声明的顶层 class / enum / mixin（名字首字母大写）；
2. 收集每个文件的相对 import；
3. 支持 `part` / `part of`：part 文件与它的主 library 共享同一套 import 与私有名，
   所以对 part 文件用主 library 的可见集合来判定，并且不单独检查"未使用的 import"；
4. 对每个文件里的 `TypeName(` 调用（构造调用），若 TypeName 是本仓库声明的类型，
   且既不在本文件声明、也不在可见集合里声明，就报错；
5. 一并报告声明了却完全没用到的相对 import（扫描范围包含该 library 的所有 part）。
"""
import os
import re
import sys
import pathlib

LIB = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "mobile/lib").resolve()
FILES = sorted(LIB.rglob("*.dart"))

DECL = re.compile(r"^(?:abstract\s+|final\s+|sealed\s+|base\s+|interface\s+)*class\s+(\w+)", re.M)
DECL_ENUM = re.compile(r"^(?:enum|mixin)\s+(\w+)", re.M)
# 顶层函数（比如 showFtSheet / fmt），用来判断 import 是否真被用到
DECL_FUNC = re.compile(
    r"^(?:Future(?:<[^>\n]*>)?|void|Widget|String|bool|int|double|Color|TextStyle|Duration)"
    r"\s+(\w+)\s*(?:<[^(\n]*>)?\(",
    re.M,
)
IMPORT = re.compile(r"^import\s+'([^']+)'", re.M)
PART_DIRECTIVE = re.compile(r"^part\s+'([^']+)'", re.M)
PART_OF = re.compile(r"^part\s+of\s+'([^']+)'", re.M)

declared = {}   # 文件 -> {名字}（class / enum / 顶层函数）
imports = {}    # 文件 -> [绝对路径]
part_files = {}  # 主文件 -> [part 文件]

for path in FILES:
    text = path.read_text(encoding="utf-8")
    names = set(DECL.findall(text)) | set(DECL_ENUM.findall(text)) | set(DECL_FUNC.findall(text))
    declared[path] = names
    deps = []
    for target in IMPORT.findall(text):
        if target.startswith("dart:") or target.startswith("package:"):
            continue
        resolved = (path.parent / target).resolve()
        if resolved.exists():
            deps.append(resolved)
        else:
            print(f"[missing file] {path}: import '{target}' does not resolve")
    imports[path] = deps

    parts = []
    for target in PART_DIRECTIVE.findall(text):
        resolved = (path.parent / target).resolve()
        if resolved.exists():
            parts.append(resolved)
        else:
            print(f"[missing file] {path}: part '{target}' does not resolve")
    if parts:
        part_files[path] = parts

# part 文件 → 它的主 library
owner_lib = {}
for main, parts in part_files.items():
    for part in parts:
        owner_lib[part] = main

# 未声明 part 关系、但写了 `part of` 的文件：也按 part 处理（容错）
for path in FILES:
    text = path.read_text(encoding="utf-8")
    match = PART_OF.search(text)
    if match and path not in owner_lib:
        main = (path.parent / match.group(1)).resolve()
        if main.exists():
            owner_lib[path] = main

owner = {}
for path, names in declared.items():
    for name in names:
        owner.setdefault(name, path)

problems = []
for path in FILES:
    text = path.read_text(encoding="utf-8")
    main = owner_lib.get(path)

    if main is not None:
        # part：可见集合 = 主 library 的声明 + 主 library 的 import
        visible = set(declared.get(main, set())) | set(declared.get(path, set()))
        for dep in imports.get(main, []):
            visible |= declared.get(dep, set())
    else:
        visible = set(declared.get(path, set()))
        for dep in imports[path]:
            visible |= declared.get(dep, set())

    for m in re.finditer(r"(?<![\w.])([A-Z]\w*)\s*\(", text):
        name = m.group(1)
        if name not in owner or name in visible:
            continue
        line = text[: m.start()].count("\n") + 1
        problems.append(
            f"{path}:{line}: uses {name} (declared in {owner[name].relative_to(LIB)}) without importing it"
        )

    if main is not None:
        continue  # part 没有自己的 import，跳过"未使用"检查

    # 主文件：把 library 里所有 part 的正文一起算进使用范围
    code = re.sub(r"^import .*$", "", text, flags=re.M)
    for part in part_files.get(path, []):
        code += "\n" + re.sub(r"^part of .*$", "", part.read_text(encoding="utf-8"), flags=re.M)

    for dep in imports[path]:
        names = declared.get(dep, set())
        if not names:
            continue
        if not any(re.search(rf"\b{re.escape(n)}\b", code) for n in names):
            problems.append(
                f"{path}: import '{os.path.relpath(dep, path.parent)}' is never used"
            )

print(f"files checked: {len(FILES)}, own declarations: {len(owner)}, parts: {len(owner_lib)}")
if problems:
    for p in problems:
        print(" -", p)
    sys.exit(1)
print("OK: cross-file references resolve, no unused relative imports")
