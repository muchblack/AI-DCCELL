"""store-lookup 回填腳本。

  python3 fill.py rules --data DIR --out RULES.csv
      從 DIR/大中分類目錄與規則表.xlsx 抽出合法 (大分類, 中分類) 組合給 agy 讀。
  python3 fill.py apply --data DIR PART.csv RESULT.csv
      驗證 agy 的 RESULT.csv，K 欄寫店名；既有店家表比中者以表為準，否則用 agy 的分類；
      先備份 PART.csv 為 PART.bak.csv 再覆寫；末欄「可疑」寫入 suspects() 標出的理由。
  python3 fill.py check --data DIR PART.csv RESULT.csv
      試跑用：只驗證 RESULT 對 PART 前 len(RESULT) 列，不寫入。
  python3 fill.py sync --data DIR MASTER.xlsx
      把各 part 已回填的 通路/大/中 依統編寫回總表同名欄；先備份為 MASTER.bak.xlsx。
  python3 fill.py selftest
"""
import argparse, csv, os, re, shutil, sys, tempfile, unicodedata
import openpyxl

REF = '既有店家與大中分類.xlsx'
RULES = '大中分類目錄與規則表.xlsx'
DETAIL = '統編_明細前15_26Q3.csv'
BAN = 'Seller Ban （複製）'
SUS = '可疑'
OFFLINE = re.compile('無實體|無店面|團購|網購|電商')
DEEP_URL = re.compile(r'https?://[^/\s，。、]+/(?!(?:search|find)\b)[^\s，。、]')  # 網域後須有路徑；首頁、站內搜尋頁不算
# 查無店名（信心度低）一律：通路=Seller Name，分類固定為此組
FALLBACK = ('其他', '其他商業服務/非快銷品通路(如醫院/B2B/電費水費等')
COLS = [BAN, 'Seller Name', '實際營業名稱', '信心度', '依據', '通路大分類', '通路中分類', '理由']


def norm(s):
    # ponytail: 全半形+大小寫+空白正規化後精確比對；模糊比對誤配風險高，要的話再加
    return ''.join(unicodedata.normalize('NFKC', str(s or '')).casefold().split())


def read_csv(path):
    with open(path, encoding='utf-8-sig', newline='') as f:
        return list(csv.reader(f))


def load_rules(data):
    ws = openpyxl.load_workbook(os.path.join(data, RULES), read_only=True).worksheets[0]
    return [(r[0], r[1], r[2] or '') for r in ws.iter_rows(min_row=2, values_only=True) if r[0] and r[1]]


def load_ref(data):
    ref = {}
    ws = openpyxl.load_workbook(os.path.join(data, REF), read_only=True).worksheets[0]
    for name, big, mid in ws.iter_rows(min_row=2, values_only=True):
        if name:
            ref.setdefault(norm(name), (big or '', mid or ''))  # 正規化後撞名取第一筆
    return ref


def ban(s):
    """統編正規化：Excel 會吃掉前導零，明細檔是 8 碼。"""
    return s.strip().zfill(8)


def load_detail(data, bans):
    d = {}
    with open(os.path.join(data, DETAIL), encoding='utf-8-sig', newline='') as f:
        for x in csv.DictReader(f):
            if ban(x['seller_ban']) in bans:
                d.setdefault(ban(x['seller_ban']), []).append(x['description'])
    return d


def suspects(x, desc, pair):
    """回傳可疑理由清單。x=agy 結果列，desc=該統編明細品項，pair=最終採用的 (大, 中)。"""
    out, conf = [], x['信心度'].strip()
    text = x['依據'] + '。' + x['理由']
    if conf in ('中', '低'):
        out.append(f'信心度{conf}')
    cited = re.findall(r'明細品項[：:]([^。]+)', text)
    if cited and not desc:
        out.append('無明細卻引品項')
    elif desc:
        fake = [i for c in cited for i in (s.strip() for s in c.split('、')) if i and not any(i in d for d in desc)]
        if fake:
            out.append('引用品項不在明細：' + '、'.join(fake[:3]))
    if '明細品項為' in text:
        out.append('品項為轉述非原文')
    ai = (x['通路大分類'].strip(), x['通路中分類'].strip())
    if pair != ai:
        out.append('既有表蓋掉AI分類：AI=' + '/'.join(ai))
    if conf == '高' and '座位未證實' in text:
        out.append('座位未證實卻為高')
    if OFFLINE.search(x['實際營業名稱'] + x['理由']) and pair[0] not in ('網路購物', '其他'):
        out.append('無店面/團購卻歸實體通路')
    return out


def validate(part_bans, result, legal, partial=False):
    """回傳錯誤清單；空清單才可回填。"""
    errs = []
    if result and list(result[0].keys())[:len(COLS)] != COLS:
        errs.append(f'欄位不符，應為 {COLS}')
        return errs
    bans, part_bans = [ban(r[BAN]) for r in result], [ban(b) for b in part_bans]
    if partial:
        if len(bans) != len(set(bans)):
            errs.append(f'統編重複 {len(bans) - len(set(bans))}')
    elif sorted(bans) != sorted(part_bans):
        errs.append(f'統編不一致：缺 {set(part_bans) - set(bans)}，多 {set(bans) - set(part_bans)}，重複 {len(bans) - len(set(bans))}')
    for r in result:
        b, conf = r[BAN], r['信心度'].strip()
        if conf not in ('高', '中', '低'):
            errs.append(f'{b} 信心度非法: {conf!r}')
        if conf == '高' and not DEEP_URL.search(r['依據']):
            errs.append(f'{b} 信心度高但依據無具體網址（只附首頁不算）')
        if conf == '低' and r['實際營業名稱'].strip():
            errs.append(f'{b} 信心度低卻有店名')
        if (r['通路大分類'].strip(), r['通路中分類'].strip()) not in legal:
            errs.append(f'{b} 非法分類: {r["通路大分類"]} / {r["通路中分類"]}')
    return errs


def check(data, part_path, result_path):
    """試跑用：只驗證，對照 part 的前 len(result) 列，不寫入。"""
    legal = {(a, b) for a, b, _ in load_rules(data)}
    with open(result_path, encoding='utf-8-sig', newline='') as f:
        result = list(csv.DictReader(f))
    bans = [r[0] for r in read_csv(part_path)[1:1 + len(result)]]
    errs = validate(bans, result, legal)
    if errs:
        sys.exit('驗證失敗：\n  ' + '\n  '.join(errs))
    ref = load_ref(data)
    conf = {c: sum(r['信心度'].strip() == c for r in result) for c in '高中低'}
    hit = sum(bool(r['實際營業名稱'].strip()) and norm(r['實際營業名稱']) in ref for r in result)
    print(f'驗證通過 rows={len(result)} 既有表比中={hit} 信心度={conf}')


def apply(data, part_path, result_path, partial=False):
    legal = {(a, b) for a, b, _ in load_rules(data)}
    ref = load_ref(data)
    rows = read_csv(part_path)
    head, body = rows[0], rows[1:]
    K, L, M = head.index('通路'), head.index('通路大分類'), head.index('通路中分類')
    with open(result_path, encoding='utf-8-sig', newline='') as f:
        result = list(csv.DictReader(f))

    errs = validate([r[0] for r in body], result, legal, partial)
    if errs:
        sys.exit('驗證失敗，未寫入：\n  ' + '\n  '.join(errs))

    found = {ban(r[BAN]): r for r in result}
    detail = load_detail(data, set(found))
    if SUS not in head:
        head.append(SUS)
        for r in body:
            r.append('')
    S = head.index(SUS)
    by_ref, by_ai, overridden, flagged, notes = 0, 0, [], 0, []
    if partial:  # 只更新結果檔裡有的統編
        body_all, body = body, [r for r in body if ban(r[0]) in found]
    for r in body:
        x = found[ban(r[0])]
        name = x['實際營業名稱'].strip()
        ai = (x['通路大分類'].strip(), x['通路中分類'].strip())
        pair = ref.get(norm(name)) if name else None
        if not name:
            r[K], (r[L], r[M]) = r[head.index('Seller Name')], FALLBACK
            sus = suspects(x, detail.get(ban(r[0]), []), ai)  # 固定分類不算「既有表蓋掉AI」
            r[S] = '；'.join(t for t in sus if t.startswith('信心度'))
            flagged, by_ai = flagged + bool(r[S]), by_ai + 1
            continue
        if pair:
            by_ref += 1
            if pair != ai:
                overridden.append((name, ai, pair))
        else:
            pair, by_ai = ai, by_ai + 1
        r[K], (r[L], r[M]) = name, pair
        sus = suspects(x, detail.get(ban(r[0]), []), pair)
        r[S] = '；'.join(t for t in sus if t.startswith('信心度'))  # 欄位只記中/低，其餘只印出供抽查
        flagged += bool(r[S])
        if any(not t.startswith('信心度') for t in sus):
            notes.append(f'  {r[head.index("Seller Name")]} → {name or "(無)"}: ' + '；'.join(sus))

    bak = part_path[:-4] + '.bak.csv'
    shutil.copyfile(part_path, bak)
    with open(part_path, 'w', newline='', encoding='utf-8-sig') as f:
        csv.writer(f).writerows([head] + (body_all if partial else body))

    if partial:
        result = [x for x in result if any(ban(x[BAN]) == ban(r[0]) for r in body)]
    conf = {c: sum(r['信心度'].strip() == c for r in result) for c in '高中低'}
    print(f'rows={len(body)} 既有表比中={by_ref} AI歸類={by_ai} 信心度={conf} 可疑={flagged} 備份={bak}')
    for name, ai, pair in overridden:
        print(f'  既有表蓋掉AI分類: {name}  AI={"/".join(ai)} → 表={"/".join(pair)}')
    if notes:
        print('其他可疑（不寫入欄位）：\n' + '\n'.join(notes))


def sync(data, master):
    """把 DIR/splits/part_XX/part_XX.csv 已回填的 通路/大/中 依統編寫回總表的同名欄（K/L/M）。"""
    src, skipped = {}, 0
    for d in sorted(os.listdir(os.path.join(data, 'splits'))):
        path = os.path.join(data, 'splits', d, d + '.csv')
        if not (d.startswith('part_') and os.path.isfile(path)):
            continue
        head, *body = read_csv(path)
        idx = [head.index(c) for c in ('通路', '通路大分類', '通路中分類')]
        for r in body:
            if r[idx[0]].strip():
                src[ban(r[0])] = [r[i] for i in idx]
            else:
                skipped += 1  # 未回填的列不動總表，免得蓋掉
    wb = openpyxl.load_workbook(master)
    ws = wb.worksheets[0]
    head = [c.value for c in ws[1]]
    cols = [head.index(c) + 1 for c in ('通路', '通路大分類', '通路中分類')]
    seen = set()
    for row in ws.iter_rows(min_row=2):
        b = ban(str(row[0].value or ''))
        if b in src:
            for c, v in zip(cols, src[b]):
                row[c - 1].value = v
            seen.add(b)
    bak = master[:-5] + '.bak.xlsx'
    shutil.copyfile(master, bak)
    wb.save(master)
    missing = set(src) - seen
    print(f'寫入={len(seen)} part 未回填列={skipped} 總表查無統編={len(missing)} {sorted(missing)[:10]} 備份={bak}')


def selftest():
    assert norm(' ＡＢｃ　d ') == 'abcd'
    legal = {('餐飲', '手搖飲')}
    ok = dict.fromkeys(COLS, '')
    ok.update({BAN: '1', '實際營業名稱': '陳飲', '信心度': '高', '依據': 'https://x/p', '通路大分類': '餐飲', '通路中分類': '手搖飲'})
    assert validate(['1'], [ok], legal) == []
    assert validate(['1', '2'], [ok], legal)                       # 缺列
    assert validate(['1', '2'], [ok], legal, partial=True) == []   # 部分重查
    assert validate(['1'], [{**ok, '依據': '菜單'}], legal)          # 高但無網址
    assert validate(['1'], [{**ok, '依據': 'https://www.ubereats.com/。明細品項：A'}], legal)  # 高但只附首頁
    assert validate(['1'], [{**ok, '依據': 'https://shopee.tw/search?keyword=紅茶'}], legal)  # 高但只附搜尋頁
    assert validate(['1'], [{**ok, '依據': 'https://shopee.tw/teatop_shop'}], legal) == []  # 賣場頁可
    assert validate(['1'], [{**ok, '通路中分類': '咖啡店'}], legal)   # 非法分類
    assert validate(['1'], [{**ok, '信心度': '低'}], legal)          # 低卻有店名
    sx = {**ok, '依據': 'https://x 明細品項：紅茶冰、奶茶', '理由': ''}
    assert suspects(sx, ['紅茶冰 大'], ('餐飲', '手搖飲')) == ['引用品項不在明細：奶茶']
    assert suspects(sx, [], ('餐飲', '手搖飲')) == ['無明細卻引品項']
    assert suspects(ok, [], ('餐飲', '咖啡店')) == ['既有表蓋掉AI分類：AI=餐飲/手搖飲']
    assert suspects({**ok, '理由': '無實體門市'}, [], ('餐飲', '手搖飲')) == ['無店面/團購卻歸實體通路']
    assert suspects(ok, [], ('餐飲', '手搖飲')) == []
    assert FALLBACK in {(a, b) for a, b, _ in load_rules(os.environ['STORE_DATA'])} if 'STORE_DATA' in os.environ else True
    print('selftest ok')


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest='cmd', required=True)
    r = sub.add_parser('rules'); r.add_argument('--data', default='.'); r.add_argument('--out', required=True)
    for name in ('apply', 'check'):
        a = sub.add_parser(name); a.add_argument('--data', default='.'); a.add_argument('part'); a.add_argument('result')
        a.add_argument('--partial', action='store_true')
    s = sub.add_parser('sync'); s.add_argument('--data', default='.'); s.add_argument('master')
    sub.add_parser('selftest')
    args = p.parse_args()
    if args.cmd == 'rules':
        with open(args.out, 'w', newline='', encoding='utf-8-sig') as f:
            w = csv.writer(f)
            w.writerow(['通路大分類', '通路中分類', '備註'])
            w.writerows(load_rules(args.data))
        print(f'wrote {args.out}')
    elif args.cmd in ('apply', 'check'):
        if args.cmd == 'apply':
            apply(args.data, args.part, args.result, args.partial)
        else:
            check(args.data, args.part, args.result)
    elif args.cmd == 'sync':
        sync(args.data, args.master)
    else:
        selftest()
