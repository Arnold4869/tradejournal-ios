#!/usr/bin/env python3
"""RELAY-303 线上逐动作验收：老板三条反馈逐条验证。

反馈一「正常保存的东西没加载出来」—— 纯关注标的必须进档案列表、
  档案明细必须可用（本轮服务端 0.19.0 的根因修复）。
反馈二「设置页面不对」—— 设置页数据源逐项打线上接口（0.19.0 + App 3.2.0）。
反馈三「隐藏的入口」—— 无进行中轮次时记成交的先建轮次路径、观察日志
  新增/改/删、复盘两类、档案柜、登出。

每个动作打印：动作名 / 接口 / 状态码 / 关键断言。结束后清理全部探针数据。
"""
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

BASE = "http://127.0.0.1:4900"
PWD = open("/volume1/docker/dev/repos/tradejournal/.env", encoding="utf-8").read().split("JOURNAL_PASSWORD=")[1].splitlines()[0].strip()
TOKEN = None
BASELINE_CAPITAL = None
CREATED_PLANS = []
CREATED_WATCHES = []
FAILED = []

_UNSET = object()


def req(method, path, body=None, token=_UNSET):
    if token is _UNSET:
        token = TOKEN
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = "Bearer " + token
    safe_path = urllib.parse.quote(path, safe="/?&=%")
    r = urllib.request.Request(BASE + safe_path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(r, timeout=15) as resp:
            raw = resp.read().decode()
            return resp.status, (json.loads(raw) if raw.strip() else None)
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            payload = json.loads(raw)
        except Exception:
            payload = raw
        return e.code, payload


def check(action, method, path, expect, body=None, token=_UNSET):
    tok = TOKEN if token is _UNSET else token
    code, out = req(method, path, body, tok)
    ok = code == expect
    print(f"[{'PASS' if ok else 'FAIL'}] {action} | {method} {path} -> {code} | {json.dumps(out, ensure_ascii=False)[:200]}")
    if not ok:
        FAILED.append(f"{action}: {method} {path} -> {code} {out}")
    return out


def must(cond, label, detail=""):
    if cond:
        print(f"[PASS] 断言 {label}")
    else:
        print(f"[FAIL] 断言 {label} {detail}")
        FAILED.append(f"{label} {detail}")


def plan_body(symbol, name="探针标的", thesis=""):
    return {
        "symbol": symbol, "name": name, "market": "stock", "direction": "long",
        "strategy_id": None, "timeframe": "1D", "plan_entry": "", "plan_stop": None,
        "plan_targets": [], "plan_size": "", "risk_pct": None, "account_size": None,
        "plan_batches": [], "day_trade": None, "thesis": thesis, "invalidation": "",
        "worst_case": "", "psych_score": None, "mood": [], "psych_answers": {},
        "checklist_answers": {},
    }


def watch_body(symbol, name="探针关注", thesis=""):
    return {
        "symbol": symbol, "name": name, "market": "stock", "direction": "long",
        "thesis": thesis, "watch_low": None, "watch_high": None,
        "trigger_condition": "", "priority": 1, "notes": "",
        "strategy_id": None, "day_trade": False,
    }


def trade_body(side="buy", qty=200, price=10.0, note="", traded_at="2026-12-22T09:42"):
    return {"side": side, "qty": qty, "price": price, "fee": 0,
            "traded_at": traded_at, "note": note}


def main():
    global TOKEN, BASELINE_CAPITAL
    print("=== 版本与登录 ===")
    health = check("healthz 必须是新版", "GET", "/healthz", 200, token=None)
    assert health.get("version") == "0.19.0", health
    login = check("登录", "POST", "/api/v1/login", 200, {"password": PWD}, token=None)
    TOKEN = login["token"]
    acc = check("设置页读本金", "GET", "/api/v1/account", 200)
    BASELINE_CAPITAL = acc["initial_capital"]

    try:
        # ============ 反馈一：保存的东西要能加载出来 ============
        print("\n=== 反馈一：建关注后档案立刻可见（本轮根因修复） ===")
        w = check("App 空态·建关注（带关注理由）", "POST", "/api/v1/watches", 201,
                  watch_body("TJPROBEW1", "探针关注一", thesis="回踩年线分批接"))
        CREATED_WATCHES.append(w["id"])
        d = check("档案列表回读", "GET", "/api/v1/dossiers?search=TJPROBEW1", 200)
        must(d.get("total") == 1, "纯关注标的出现在档案列表", d)
        if d.get("total") == 1:
            item = d["items"][0]
            must(item["symbol"] == "TJPROBEW1" and item["name"] == "探针关注一"
                 and item["rounds"] == 0 and item["active"] is True,
                 "档案字段正确（轮次 0 · 活跃）", item)
        must(any(i["symbol"] == "sz161725" for i in
                 check("老板已保存的三条关注全部可见", "GET", "/api/v1/dossiers?page=1&page_size=50", 200)["items"]),
             "老板的 sz161725 白酒基金LOF 在档案列表里")
        cols = check("纯关注档案·六栏聚合不 404", "GET", "/api/v1/dossiers/TJPROBEW1/columns", 200)
        must(cols.get("name") == "探针关注一", "档案头 name 来自关注记录", cols.get("name"))
        must(cols["columns"]["thesis"]["text"] == "回踩年线分批接", "关注理由进栏目 01 立项",
             cols["columns"]["thesis"])
        rounds = check("纯关注档案·轮次表不 404", "GET", "/api/v1/dossiers/TJPROBEW1/rounds", 200)
        must(rounds.get("current") is None and rounds.get("history") == [], "轮次为空形状完整", rounds)
        s = check("档案柜汇总计入纯关注标的", "GET", "/api/v1/dossiers/summary", 200)
        must(s.get("total", 0) >= 1, "summary.total ≥ 1", s.get("total"))

        print("\n=== 反馈一延伸：关注 → 记成交（App 无轮次时先建轮次） ===")
        p = check("无轮次记成交·先建计划", "POST", "/api/v1/plans", 201, plan_body("TJPROBEW1", "探针关注一"))
        CREATED_PLANS.append(p["id"])
        pid = p["id"]
        t = check("记成交落库", "POST", f"/api/v1/plans/{pid}/trades", 201,
                  trade_body(note="首笔建仓"))
        tid = t["trades"][0]["id"]
        d = check("档案列表轮次数更新", "GET", "/api/v1/dossiers?search=TJPROBEW1", 200)
        must(d["items"][0]["rounds"] == 1, "同一档案轮次变 1", d["items"][0])
        cols = check("六栏出现建仓批次", "GET", "/api/v1/dossiers/TJPROBEW1/columns", 200)
        must(len(cols["columns"]["entry"]["trades"]) == 1
             and cols["columns"]["entry"]["trades"][0]["id"] == tid,
             "栏目 02 建仓带真实主键", cols["columns"]["entry"])

        print("\n=== 反馈三：隐藏入口（长按改备注/删除、新增观察、复盘） ===")
        check("长按·改批次备注", "PATCH", f"/api/v1/plans/{pid}/trades/{tid}", 200,
              trade_body(note="改过的备注"))
        col = check("单栏分页回读备注", "GET", "/api/v1/dossiers/TJPROBEW1/columns/adds", 200)
        must(col["items"][0]["note"] == "改过的备注", "改备注落库", col["items"][0])
        lg = check("观察栏·新增观察", "POST", f"/api/v1/watches/{w['id']}/logs", 201,
                   {"date": "2026-12-22", "price": 0.61, "note": "首条观察"})
        lid = lg["logs"][0]["id"]
        obs = check("观察栏带主键", "GET", "/api/v1/dossiers/TJPROBEW1/columns/observe", 200)
        must(obs["total"] == 1 and obs["items"][0]["id"] == lid
             and obs["items"][0]["watch_id"] == w["id"], "观察日志主键齐全", obs)
        check("长按·改观察备注", "PATCH", f"/api/v1/watches/{w['id']}/logs/{lid}", 200,
              {"date": "2026-12-22", "price": 0.61, "note": "改过的观察"})
        obs = check("观察备注回读", "GET", "/api/v1/dossiers/TJPROBEW1/columns/observe", 200)
        must(obs["items"][0]["note"] == "改过的观察", "观察改备注落库", obs)
        check("长按·删除观察", "DELETE", f"/api/v1/watches/{w['id']}/logs/{lid}", 200)
        check("复盘·轮次内复盘（open）", "PUT", f"/api/v1/plans/{pid}/review", 200, {
            "result": "open", "r_multiple": None, "deviation_tags": [],
            "execution_note": "过程记录", "psych_note": "情绪：平静", "lesson": "", "followed_plan": None,
        })
        check("复盘·轮次结案（loss + R）", "PUT", f"/api/v1/plans/{pid}/review", 200, {
            "result": "loss", "r_multiple": -0.5, "deviation_tags": [],
            "execution_note": "过程记录", "psych_note": "情绪：平静", "lesson": "按计划止损", "followed_plan": None,
        })
        cols = check("结案后六栏保留且 R 正确", "GET", "/api/v1/dossiers/TJPROBEW1/columns", 200)
        rv = cols["columns"]["review"]
        must(rv["r_multiple"] == -0.5 and rv["lesson"] == "按计划止损", "复盘栏真实数据", rv)
        must(cols["columns"]["thesis"]["snapshot_at"] is not None
             and cols["columns"]["thesis"]["snapshot"] != "",
             "全平后立项栏不清空（原文快照保留）",
             cols["columns"]["thesis"])
        check("长按·删除批次", "DELETE", f"/api/v1/plans/{pid}/trades/{tid}", 200)

        print("\n=== 反馈二：设置页数据源 ===")
        check("设置页·修改本金", "PUT", "/api/v1/account", 200, {"initial_capital": 500000})
        acc = check("设置页·回读本金", "GET", "/api/v1/account", 200)
        must(acc["initial_capital"] == 500000, "本金读写一致", acc)
        check("设置页·行情联想可用", "GET", "/api/v1/quote/search?q=%E8%8C%85%E5%8F%B0", 200)
        check("净值曲线（账户区数据源）", "GET", "/api/v1/account/equity?days=30", 200)

        print("\n=== 会话 ===")
        login2 = check("另开会话", "POST", "/api/v1/login", 200, {"password": PWD}, token=None)
        check("登出", "POST", "/api/v1/logout", 200, None, token=login2["token"])
        check("登出后令牌失效", "GET", "/api/v1/me", 401, None, token=login2["token"])

    finally:
        print("\n=== 清理探针数据 ===")
        for pid in CREATED_PLANS:
            c, _ = req("DELETE", f"/api/v1/plans/{pid}")
            print(f"  DELETE /api/v1/plans/{pid} -> {c}")
        for wid in CREATED_WATCHES:
            c, _ = req("DELETE", f"/api/v1/watches/{wid}")
            print(f"  DELETE /api/v1/watches/{wid} -> {c}")
        if BASELINE_CAPITAL is not None:
            c, _ = req("PUT", "/api/v1/account", {"initial_capital": BASELINE_CAPITAL})
            print(f"  PUT /api/v1/account capital={BASELINE_CAPITAL} -> {c}")
        c, d = req("GET", "/api/v1/dossiers?search=TJPROBE")
        print(f"  剩余探针档案 -> {c} total={d.get('total') if isinstance(d, dict) else d}")

    print(f"\nTOTAL FAILURES: {len(FAILED)}")
    for f in FAILED:
        print("  " + f)
    sys.exit(1 if FAILED else 0)


if __name__ == "__main__":
    main()
