#!/usr/bin/env python3
"""speak-human-tw 機械前置掃描：找出肉眼看不到的字元與 AI 工具追蹤參數。

只處理「確定是垃圾、不需要判斷」的東西，語感與標點交給 LLM：
  - 零寬／格式字元：ZWSP、ZWNJ、Word Joiner、BOM、軟連字號、方向控制碼等
  - 不在 emoji 序列裡的 ZWJ（👩‍💻 這類組合 emoji 的 ZWJ 保留）
  - 不接在 🏴 後面的 Unicode tag 字元（地區旗幟 🏴󠁧󠁢󠁳󠁣󠁴󠁿 保留）
  - 不換行空白（NBSP、窄 NBSP、全形以外的各種寬度空白）→ 一般空白
  - 網址裡的 utm_source=chatgpt.com 這類 AI 工具參數

刻意不碰：全形標點、破折號、引號、刪節號、變體選擇符（U+FE0E／U+FE0F）、膚色修飾符。

用法：
  sanitize.py FILE            列出問題（行:欄），有問題時 exit 1，乾淨 exit 0
  sanitize.py FILE --fix      清理後的全文輸出到 stdout（不改原檔）
  sanitize.py FILE --fix -o OUT
  FILE 用 - 代表 stdin。只用標準函式庫，不連網。
"""
import argparse
import re
import sys
import unicodedata

# 一律移除的格式字元（ZWJ 與 tag 另外判斷）
DROP = {
    0x200B: "ZERO WIDTH SPACE",
    0x200C: "ZERO WIDTH NON-JOINER",
    0x200E: "LEFT-TO-RIGHT MARK",
    0x200F: "RIGHT-TO-LEFT MARK",
    0x2060: "WORD JOINER",
    0x2061: "FUNCTION APPLICATION",
    0x2062: "INVISIBLE TIMES",
    0x2063: "INVISIBLE SEPARATOR",
    0x2064: "INVISIBLE PLUS",
    0xFEFF: "BYTE ORDER MARK / ZWNBSP",
    0x00AD: "SOFT HYPHEN",
    0x180E: "MONGOLIAN VOWEL SEPARATOR",
    **{cp: "BIDI CONTROL" for cp in range(0x202A, 0x202F)},
    **{cp: "BIDI ISOLATE" for cp in range(0x2066, 0x206A)},
}
# 換成一般空白的怪空白（U+3000 全形空白是正常中文排版，不動）
SPACE = {0x00A0, 0x2007, 0x202F, *range(0x2000, 0x200B), 0x205F}

ZWJ = 0x200D
TAG_FIRST, TAG_LAST = 0xE0000, 0xE007F
BLACK_FLAG = 0x1F3F4

# AI 工具加的追蹤參數；只拿掉這個參數，網址其他部分不動
UTM_RE = re.compile(
    r"([?&])utm_source=(?:chatgpt\.com|openai(?:\.com)?|perplexity(?:\.ai)?|copilot|gemini)(&?)",
    re.IGNORECASE,
)


def is_emoji_part(ch):
    """ZWJ 兩側若是 emoji（So 類符號、膚色、變體選擇符），就是組合 emoji 的一部分。"""
    if not ch:
        return False
    cp = ord(ch)
    return (
        unicodedata.category(ch) == "So"
        or 0x1F3FB <= cp <= 0x1F3FF
        or cp in (0xFE0F, 0x20E3)
    )


def classify(text, i):
    """回傳 (動作, 說明)；動作是 'drop'、'space' 或 None（保留）。"""
    cp = ord(text[i])
    if cp in DROP:
        return "drop", DROP[cp]
    if cp in SPACE:
        return "space", unicodedata.name(text[i], f"U+{cp:04X}")
    if cp == ZWJ:
        prev = text[i - 1] if i > 0 else ""
        nxt = text[i + 1] if i + 1 < len(text) else ""
        if is_emoji_part(prev) and is_emoji_part(nxt):
            return None, ""
        return "drop", "ZERO WIDTH JOINER（不在 emoji 序列裡）"
    if TAG_FIRST <= cp <= TAG_LAST:
        j = i
        while j > 0 and TAG_FIRST <= ord(text[j - 1]) <= TAG_LAST:
            j -= 1
        if j > 0 and ord(text[j - 1]) == BLACK_FLAG:
            return None, ""
        return "drop", "UNICODE TAG CHARACTER"
    return None, ""


def strip_utm(line):
    def repl(m):
        # ?utm=..&x → ?x；?utm=.. → ''；&utm=..&x → &x；&utm=.. → ''
        return m.group(1) if m.group(2) else ""
    return UTM_RE.sub(repl, line)


def scan(text):
    """回傳 (清理後全文, 發現清單)。發現清單每筆：(行, 欄, 類型, 說明)。"""
    findings = []
    out_lines = []
    for ln, line in enumerate(text.split("\n"), 1):
        buf = []
        for i, ch in enumerate(line):
            action, desc = classify(line, i)
            if action is None:
                buf.append(ch)
                continue
            findings.append((ln, i + 1, action, f"U+{ord(ch):04X} {desc}"))
            if action == "space":
                buf.append(" ")
        cleaned = "".join(buf)
        for m in UTM_RE.finditer(cleaned):
            findings.append((ln, m.start() + 1, "utm", m.group(0).strip("?&")))
        out_lines.append(strip_utm(cleaned))
    return "\n".join(out_lines), findings


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("input", help="檔案路徑，- 代表 stdin")
    ap.add_argument("--fix", action="store_true", help="輸出清理後全文，而不是問題清單")
    ap.add_argument("-o", "--out", help="搭配 --fix：寫到這個檔案（預設 stdout）")
    args = ap.parse_args(argv)

    if args.input == "-":
        text = sys.stdin.read()
    else:
        with open(args.input, encoding="utf-8") as fh:
            text = fh.read()

    cleaned, findings = scan(text)

    if args.fix:
        if args.out:
            with open(args.out, "w", encoding="utf-8") as fh:
                fh.write(cleaned)
        else:
            sys.stdout.write(cleaned)
        print(f"sanitize: {len(findings)} 處已清理", file=sys.stderr)
        return 0

    if not findings:
        print("sanitize: 乾淨，沒有隱形字元或 AI 追蹤參數")
        return 0
    print(f"sanitize: 找到 {len(findings)} 處")
    for ln, col, action, desc in findings:
        verb = {"drop": "刪除", "space": "改一般空白", "utm": "移除參數"}[action]
        print(f"  第 {ln} 行第 {col} 欄  {verb}  {desc}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
