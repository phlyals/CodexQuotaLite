#!/usr/bin/python3
"""
CodexQuotaLite v2 - OpenToken-style oneshot quota collector (Codex + Antigravity).

Runs once via launchd every 5 minutes (or on-demand via menu bar / floating bar),
collects:
  1. Codex OAuth usage via https://chatgpt.com/backend-api/wham/usage (read-only ~/.codex/auth.json)
  2. Antigravity (Google) usage via official CLI `/opt/homebrew/bin/agy -p "/usage" --output-format json` (0 model tokens)
  3. Local Codex 14-day token summary via single read-only query on ~/.codex/state_5.sqlite (~2ms)

Writes one tiny ~2 KB snapshot atomically to:
  ~/Library/Application Support/CodexQuotaLite/quota.json
and exits immediately (0 persistent background process, 0 sysctl 800-process scan, 0 6.5MB history rewrite).
"""

from __future__ import annotations

import argparse
import base64
import concurrent.futures
import fcntl
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone, timedelta
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

CST = timezone(timedelta(hours=8))
AUTH_PATH = Path.home() / ".codex" / "auth.json"
CODEX_STATE_DB = Path.home() / ".codex" / "state_5.sqlite"
DATA_DIR = Path.home() / "Library" / "Application Support" / "CodexQuotaLite"
QUOTA_PATH = DATA_DIR / "quota.json"
NOTIFY_STATE_PATH = DATA_DIR / "notify_state.json"
PREFS_PATH = DATA_DIR / "prefs.json"
LOCK_PATH = Path("/tmp/codex-quota-lite-fetch.lock")

USAGE_URL = "https://chatgpt.com/backend-api/wham/usage"
SUBSCRIPTIONS_URL = "https://chatgpt.com/backend-api/subscriptions"
USER_AGENT = "codex-cli/0.171.0"
AGY_CANDIDATES = (
    "/opt/homebrew/bin/agy",
    "/usr/local/bin/agy",
    "/Applications/Antigravity.app/Contents/Resources/app/bin/agy",
)
NOTIFY_THRESHOLDS_REMAINING = (20, 10, 5, 0)


def now_cst_str(ts: Optional[float] = None) -> str:
    dt = datetime.fromtimestamp(ts if ts is not None else time.time(), tz=CST)
    return dt.strftime("%Y-%m-%d %H:%M:%S CST")


def log(msg: str) -> None:
    print(f"[{now_cst_str()}] {msg}", flush=True)


def atomic_write_json(path: Path, payload: Dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent))
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(raw)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def load_json_safe(path: Path) -> Dict[str, Any]:
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def parse_iso_utc(s: Any) -> Optional[int]:
    if not isinstance(s, str) or not s.strip():
        return None
    val = s.strip()
    if val.endswith("Z"):
        val = val[:-1] + "+00:00"
    try:
        return int(datetime.fromisoformat(val).timestamp())
    except Exception:
        return None


def decode_jwt_payload(token: Optional[str]) -> Dict[str, Any]:
    if not token or not isinstance(token, str):
        return {}
    try:
        parts = token.split(".")
        if len(parts) < 2:
            return {}
        b64 = parts[1] + "=" * ((4 - len(parts[1]) % 4) % 4)
        obj = json.loads(base64.urlsafe_b64decode(b64))
        return obj if isinstance(obj, dict) else {}
    except Exception:
        return {}


def decode_jwt_email(token: Optional[str]) -> Optional[str]:
    obj = decode_jwt_payload(token)
    prof = obj.get("https://api.openai.com/profile") or {}
    return prof.get("email") or obj.get("email")


def decode_jwt_subscription(id_token: Optional[str]) -> Optional[Dict[str, Any]]:
    obj = decode_jwt_payload(id_token)
    auth_claim = obj.get("https://api.openai.com/auth") or {}
    if not isinstance(auth_claim, dict):
        return None
    start_ts = parse_iso_utc(auth_claim.get("chatgpt_subscription_active_start"))
    until_ts = parse_iso_utc(auth_claim.get("chatgpt_subscription_active_until"))
    if not until_ts:
        return None
    return {
        "active_start": start_ts,
        "active_until": until_ts,
        "billing_period": None,
        "will_renew": None,
        "is_active": until_ts > int(time.time()),
        "verified": False,
        "source": "jwt",
        "checked_at": int(time.time()),
    }


# MARK: - 1. Codex Quota Fetcher

def read_codex_auth() -> Tuple[Optional[str], Optional[str], Optional[str], Optional[str], Optional[str]]:
    if not AUTH_PATH.is_file():
        return None, None, None, None, "未找到 ~/.codex/auth.json，请先登录 Codex"
    try:
        data = json.loads(AUTH_PATH.read_text(encoding="utf-8"))
    except Exception as exc:
        return None, None, None, None, f"读取 auth.json 失败: {exc}"

    tokens = data.get("tokens") if isinstance(data, dict) else None
    if not isinstance(tokens, dict):
        return None, None, None, None, "auth.json 缺少 tokens 字段"

    access_token = tokens.get("access_token")
    account_id = tokens.get("account_id")
    id_token = tokens.get("id_token") if isinstance(tokens.get("id_token"), str) else None
    if not access_token or not isinstance(access_token, str):
        return None, None, None, None, "auth.json 缺少 access_token"

    email = decode_jwt_email(id_token or access_token)
    return access_token, (account_id if isinstance(account_id, str) else None), email, id_token, None


def fetch_codex_subscription(
    access_token: str,
    account_id: Optional[str],
    id_token: Optional[str],
    prev_sub: Optional[Dict[str, Any]],
    same_account: bool,
    timeout: float = 10.0,
) -> Optional[Dict[str, Any]]:
    now_ts = int(time.time())
    if account_id:
        headers = {
            "Authorization": f"Bearer {access_token}",
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
            "ChatGPT-Account-Id": account_id,
        }
        url = SUBSCRIPTIONS_URL + "?" + urllib.parse.urlencode({"account_id": account_id})
        req = urllib.request.Request(url, headers=headers, method="GET")
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = json.loads(resp.read().decode("utf-8", errors="replace"))
            if isinstance(raw, dict):
                ent = raw.get("entitlement") if isinstance(raw.get("entitlement"), dict) else {}
                last_sub = raw.get("last_active_subscription") if isinstance(raw.get("last_active_subscription"), dict) else {}
                start_ts = parse_iso_utc(raw.get("active_start"))
                until_ts = (
                    parse_iso_utc(raw.get("active_until"))
                    or parse_iso_utc(ent.get("renews_at"))
                    or parse_iso_utc(ent.get("expires_at"))
                )
                expires_ts = parse_iso_utc(ent.get("expires_at"))
                will_renew = raw.get("will_renew")
                if will_renew is None:
                    will_renew = last_sub.get("will_renew")
                is_active = raw.get("is_active")
                if is_active is None:
                    is_active = ent.get("has_active_subscription")
                billing_period = raw.get("billing_period") or ent.get("billing_period")
                if until_ts or is_active is not None:
                    return {
                        "active_start": start_ts,
                        "active_until": until_ts,
                        "expires_at": expires_ts,
                        "billing_period": str(billing_period) if billing_period else None,
                        "will_renew": bool(will_renew) if isinstance(will_renew, bool) else None,
                        "is_active": bool(is_active) if isinstance(is_active, bool) else None,
                        "verified": True,
                        "source": "api",
                        "checked_at": now_ts,
                    }
        except Exception:
            pass

    if same_account and isinstance(prev_sub, dict) and prev_sub.get("active_until"):
        return prev_sub
    return decode_jwt_subscription(id_token)


def classify_window(limit_window_seconds: Optional[int], fallback_label: str) -> str:
    if not isinstance(limit_window_seconds, (int, float)) or limit_window_seconds <= 0:
        return fallback_label
    if limit_window_seconds <= 25_000:
        hours = max(1, round(limit_window_seconds / 3600))
        return f"{hours}小时额度"
    days = max(1, round(limit_window_seconds / 86400))
    return "周额度" if days == 7 else f"{days}天额度"


def parse_codex_window(win: Any, fallback_label: str) -> Optional[Dict[str, Any]]:
    if not isinstance(win, dict):
        return None
    used = win.get("used_percent")
    if used is None:
        return None
    try:
        used_int = max(0, min(100, int(round(float(used)))))
    except Exception:
        return None
    remaining_int = max(0, min(100, 100 - used_int))
    window_sec = win.get("limit_window_seconds")
    reset_at = win.get("reset_at")
    reset_after = win.get("reset_after_seconds")
    if reset_at is None and isinstance(reset_after, (int, float)):
        reset_at = int(time.time() + reset_after)
    return {
        "label": classify_window(window_sec, fallback_label),
        "used_percent": used_int,
        "remaining_percent": remaining_int,
        "window_seconds": int(window_sec) if isinstance(window_sec, (int, float)) else None,
        "reset_at": int(reset_at) if isinstance(reset_at, (int, float)) else None,
    }


def fetch_codex(prev_codex: Dict[str, Any], timeout: float = 12.0) -> Dict[str, Any]:
    now_ts = int(time.time())
    access_token, account_id, email, id_token, auth_err = read_codex_auth()
    prev_sub = prev_codex.get("subscription") if isinstance(prev_codex.get("subscription"), dict) else None
    same_account = bool(email and prev_codex.get("email") == email)

    if auth_err or not access_token:
        out = dict(prev_codex) if prev_codex else {}
        out.update({"ok": False, "error": auth_err or "认证失败", "last_attempt_at": now_ts})
        if email and not out.get("email"):
            out["email"] = email
        return out

    headers = {
        "Authorization": f"Bearer {access_token}",
        "User-Agent": USER_AGENT,
        "Accept": "application/json",
    }
    if account_id:
        headers["ChatGPT-Account-Id"] = account_id

    def _get_usage() -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
        req = urllib.request.Request(USAGE_URL, headers=headers, method="GET")
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return json.loads(resp.read().decode("utf-8", errors="replace")), None
        except urllib.error.HTTPError as exc:
            if exc.code in (401, 403):
                return None, f"HTTP {exc.code} 登录失效，请打开 ChatGPT App 或运行 codex login"
            return None, f"HTTP {exc.code}: {exc.reason}"
        except Exception as exc:
            return None, f"网络错误: {exc}"

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as subpool:
        fut_usage = subpool.submit(_get_usage)
        fut_sub = subpool.submit(
            fetch_codex_subscription,
            access_token,
            account_id,
            id_token,
            prev_sub,
            same_account,
            min(10.0, timeout),
        )
        raw, usage_err = fut_usage.result()
        sub_info = fut_sub.result()

    if usage_err or not isinstance(raw, dict):
        out = dict(prev_codex) if prev_codex else {}
        out.update({"ok": False, "error": usage_err or "解析失败", "last_attempt_at": now_ts})
        if sub_info:
            out["subscription"] = sub_info
        return out

    rl = raw.get("rate_limit") if isinstance(raw.get("rate_limit"), dict) else {}
    primary = parse_codex_window(rl.get("primary_window"), "主额度")
    secondary = parse_codex_window(rl.get("secondary_window"), "副额度")

    credits_raw = raw.get("credits") if isinstance(raw.get("credits"), dict) else {}
    balance_num: Optional[float] = None
    if credits_raw.get("balance") is not None:
        try:
            balance_num = round(float(credits_raw["balance"]), 2)
        except Exception:
            balance_num = None

    reset_credits = raw.get("rate_limit_reset_credits") if isinstance(raw.get("rate_limit_reset_credits"), dict) else {}

    return {
        "ok": True,
        "error": None,
        "updated_at": now_ts,
        "email": raw.get("email") or email,
        "plan_type": raw.get("plan_type"),
        "allowed": rl.get("allowed"),
        "limit_reached": rl.get("limit_reached"),
        "primary": primary,
        "secondary": secondary,
        "credits": {
            "has_credits": bool(credits_raw.get("has_credits")),
            "unlimited": bool(credits_raw.get("unlimited")),
            "balance": balance_num,
            "approx_local_messages": credits_raw.get("approx_local_messages"),
        },
        "reset_credits_available": reset_credits.get("available_count"),
        "reset_credits_applicable": reset_credits.get("applicable_available_count"),
        "subscription": sub_info,
    }


# MARK: - 2. Antigravity Quota Fetcher (Official Documented CLI `agy -p "/usage"`)

def find_agy_bin() -> Optional[str]:
    for cand in AGY_CANDIDATES:
        if os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    return shutil.which("agy", path="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")


def bucket_display_meta(bucket_id: str, group_name: str, window: str) -> Tuple[str, str]:
    bid = bucket_id.lower()
    if bid == "gemini-5h":
        return "Gemini 5小时额度", "G·5h"
    if bid == "gemini-weekly":
        return "Gemini 周额度", "G·周"
    if bid == "3p-weekly":
        return "Claude / GPT 周额度", "C/G·周"
    if bid == "3p-5h":
        return "Claude / GPT 5小时", "C/G·5h"
    w_label = "5小时" if window == "5h" else "周额度"
    short_g = "G" if "gemini" in group_name.lower() else "3P"
    return f"{group_name} {w_label}", f"{short_g}·{window}"


def fetch_antigravity(prev_agy: Dict[str, Any], timeout: float = 25.0) -> Dict[str, Any]:
    now_ts = int(time.time())
    agy_bin = find_agy_bin()
    if not agy_bin:
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": "未找到 agy CLI", "last_attempt_at": now_ts})
        return out

    env = dict(os.environ)
    env["HOME"] = str(Path.home())
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    env.setdefault("AGY_CLI_DISABLE_AUTO_UPDATE", "1")

    try:
        proc = subprocess.run(
            [agy_bin, "-p", "/usage", "--output-format", "json"],
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
    except subprocess.TimeoutExpired:
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": f"agy /usage 超时 ({int(timeout)}s)", "last_attempt_at": now_ts})
        return out
    except Exception as exc:
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": f"调用 agy 失败: {exc}", "last_attempt_at": now_ts})
        return out

    stdout = (proc.stdout or "").strip()
    if proc.returncode != 0 or not stdout:
        err_tail = ((proc.stderr or stdout)[-180:]).replace("\n", " ").strip()
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": err_tail or f"agy 退出码 {proc.returncode}", "last_attempt_at": now_ts})
        return out

    # Extract JSON object from stdout (in case CLI prints any prefix line)
    json_start = stdout.find("{")
    if json_start == -1:
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": "agy /usage 未返回有效 JSON", "last_attempt_at": now_ts})
        return out

    try:
        parsed = json.loads(stdout[json_start:])
    except Exception as exc:
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": f"解析 agy JSON 失败: {exc}", "last_attempt_at": now_ts})
        return out

    cmd_data = ((parsed.get("command") or {}).get("data")) or {}
    groups = cmd_data.get("groups") or []
    buckets_out: List[Dict[str, Any]] = []

    for grp in groups:
        if not isinstance(grp, dict):
            continue
        gname = str(grp.get("name") or "")
        for b in (grp.get("buckets") or []):
            if not isinstance(b, dict):
                continue
            bid = str(b.get("id") or "")
            window = str(b.get("window") or "")
            disabled = bool(b.get("disabled", False))
            if disabled:
                continue
            rem_frac = b.get("remaining_fraction")
            if rem_frac is None:
                continue
            try:
                rem_int = max(0, min(100, int(round(float(rem_frac) * 100.0))))
            except Exception:
                continue
            used_int = max(0, min(100, 100 - rem_int))
            label, short_label = bucket_display_meta(bid, gname, window)
            reset_at = parse_iso_utc(b.get("reset_time"))
            buckets_out.append({
                "id": bid,
                "label": label,
                "short_label": short_label,
                "group": gname,
                "window": window,
                "used_percent": used_int,
                "remaining_percent": rem_int,
                "reset_at": reset_at,
            })

    # Order cleanly: gemini-5h, gemini-weekly, 3p-weekly, 3p-5h, others
    order_rank = {"gemini-5h": 0, "gemini-weekly": 1, "3p-weekly": 2, "3p-5h": 3}
    buckets_out.sort(key=lambda x: order_rank.get(x["id"], 99))

    if not buckets_out:
        out = dict(prev_agy) if prev_agy else {}
        out.update({"ok": False, "error": "agy /usage 返回为空（可能未登录）", "last_attempt_at": now_ts})
        return out

    return {
        "ok": True,
        "error": None,
        "updated_at": now_ts,
        "source": "agy-cli-usage",
        "buckets": buckets_out,
    }


# MARK: - 3. Local Codex Usage Summary (Single Read-Only SQLite Query ~2ms)

def collect_local_codex_usage() -> Optional[Dict[str, Any]]:
    if not CODEX_STATE_DB.is_file():
        return None
    try:
        conn = sqlite3.connect(f"file:{CODEX_STATE_DB}?mode=ro", uri=True, timeout=2.0)
        cur = conn.cursor()
        now_dt = datetime.now(tz=CST)
        today_str = now_dt.strftime("%Y-%m-%d")
        cutoff_30d = int((now_dt - timedelta(days=30)).timestamp())
        cutoff_14d_date = (now_dt - timedelta(days=13)).strftime("%Y-%m-%d")
        cutoff_7d_date = (now_dt - timedelta(days=6)).strftime("%Y-%m-%d")

        rows = cur.execute(
            "SELECT updated_at, tokens_used, model FROM threads WHERE updated_at >= ? AND tokens_used > 0",
            (cutoff_30d,),
        ).fetchall()
        conn.close()
    except Exception:
        return None

    daily_map: Dict[str, int] = {}
    last_30d_tokens = 0
    latest_model: Optional[str] = None
    latest_ts = 0

    for upd, tok, mod in rows:
        if not upd or not tok:
            continue
        ts = int(upd / 1000) if upd > 1e12 else int(upd)
        t_int = int(tok)
        last_30d_tokens += t_int
        day_str = datetime.fromtimestamp(ts, tz=CST).strftime("%Y-%m-%d")
        daily_map[day_str] = daily_map.get(day_str, 0) + t_int
        if ts >= latest_ts and mod:
            latest_ts = ts
            latest_model = str(mod)

    # Build contiguous 14-day series
    daily_14d: List[Dict[str, Any]] = []
    last_7d_tokens = 0
    for offset in range(13, -1, -1):
        d_str = (now_dt - timedelta(days=offset)).strftime("%Y-%m-%d")
        val = daily_map.get(d_str, 0)
        daily_14d.append({"date": d_str, "tokens": val})
        if d_str >= cutoff_7d_date:
            last_7d_tokens += val

    return {
        "today_tokens": daily_map.get(today_str, 0),
        "last_7d_tokens": last_7d_tokens,
        "last_30d_tokens": last_30d_tokens,
        "active_model": latest_model,
        "daily_14d": daily_14d,
    }


# MARK: - Notifications

def send_macos_notification(title: str, subtitle: str, message: str) -> None:
    def esc(s: str) -> str:
        return s.replace("\\", "\\\\").replace('"', '\\"')

    script = f'display notification "{esc(message)}" with title "{esc(title)}" subtitle "{esc(subtitle)}"'
    try:
        subprocess.run(["/usr/bin/osascript", "-e", script], capture_output=True, timeout=5)
    except Exception:
        pass


def maybe_notify_low_quota(snapshot: Dict[str, Any]) -> None:
    prefs = load_json_safe(PREFS_PATH)
    if prefs.get("notifications_enabled", True) is False:
        return

    state = load_json_safe(NOTIFY_STATE_PATH)
    delivered = state.get("delivered")
    if not isinstance(delivered, dict):
        delivered = {}
    is_first_init = not NOTIFY_STATE_PATH.is_file()
    now_ts = int(time.time())
    delivered = {k: v for k, v in delivered.items() if isinstance(v, (int, float)) and now_ts - v < 14 * 86400}
    changed = False

    targets: List[Tuple[str, str, int, int, int, Tuple[int, ...]]] = []

    codex = snapshot.get("codex") or {}
    if codex.get("ok") and isinstance(codex.get("primary"), dict):
        p = codex["primary"]
        rem = p.get("remaining_percent")
        used = p.get("used_percent")
        if isinstance(rem, int) and isinstance(used, int):
            targets.append(("Codex", str(p.get("label") or "周额度"), rem, used, int(p.get("reset_at") or 0), NOTIFY_THRESHOLDS_REMAINING))

    agy = snapshot.get("antigravity") or {}
    if agy.get("ok") and isinstance(agy.get("buckets"), list):
        for b in agy["buckets"]:
            if not isinstance(b, dict):
                continue
            rem = b.get("remaining_percent")
            used = b.get("used_percent")
            if isinstance(rem, int) and isinstance(used, int):
                targets.append(("Antigravity", str(b.get("label") or b.get("id")), rem, used, int(b.get("reset_at") or 0), (10, 0)))

    for prov, label, rem, used, reset_at, thresholds in targets:
        crossed = [t for t in thresholds if rem <= t]
        if not crossed:
            continue
        lowest = min(crossed)
        key = f"{prov}|{label}|{reset_at}|{lowest}"
        if key in delivered:
            continue
        for t in crossed:
            delivered[f"{prov}|{label}|{reset_at}|{t}"] = now_ts
        changed = True
        if not is_first_init:
            reset_str = ""
            if reset_at > 0:
                reset_str = f"重置时间 {datetime.fromtimestamp(reset_at, tz=CST).strftime('%m-%d %H:%M')} 北京时间"
            send_macos_notification(
                title=f"{prov} 额度提醒",
                subtitle=f"{label}仅剩 {rem}%（已用 {used}%）",
                message=reset_str or "请留意剩余配额",
            )

    if changed or is_first_init:
        atomic_write_json(NOTIFY_STATE_PATH, {"delivered": delivered})


# MARK: - Orchestration

def compose_payload(
    codex: Dict[str, Any],
    antigravity: Dict[str, Any],
    local_usage: Optional[Dict[str, Any]],
) -> Dict[str, Any]:
    now_ts = int(time.time())
    return {
        "version": 2,
        "updated_at": now_ts,
        "updated_at_cst": now_cst_str(now_ts),
        "codex": codex,
        "antigravity": antigravity,
        "local_usage": local_usage,
    }


def run_once(timeout: float = 25.0, quiet: bool = False, skip_agy: bool = False) -> int:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    lock_fh = open(LOCK_PATH, "w")
    try:
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        if not quiet:
            log("skip: another fetch is already running")
        return 0

    try:
        prev = load_json_safe(QUOTA_PATH)
        prev_codex = prev.get("codex") if isinstance(prev.get("codex"), dict) else {}
        prev_agy = prev.get("antigravity") if isinstance(prev.get("antigravity"), dict) else {}
        prev_local = prev.get("local_usage") if isinstance(prev.get("local_usage"), dict) else None

        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
            fut_codex = pool.submit(fetch_codex, prev_codex, min(12.0, timeout))
            fut_local = pool.submit(collect_local_codex_usage)
            fut_agy = None if skip_agy else pool.submit(fetch_antigravity, prev_agy, timeout)

            # Fast progressive write as soon as Codex + local stats finish (~0.5s)
            codex_res = fut_codex.result()
            local_res = fut_local.result() or prev_local
            if fut_agy is not None and not fut_agy.done():
                atomic_write_json(QUOTA_PATH, compose_payload(codex_res, prev_agy, local_res))

            agy_res = prev_agy if fut_agy is None else fut_agy.result()

        payload = compose_payload(codex_res, agy_res, local_res)
        atomic_write_json(QUOTA_PATH, payload)
        maybe_notify_low_quota(payload)

        if not quiet:
            cp = (codex_res.get("primary") or {}) if isinstance(codex_res, dict) else {}
            agy_summary = " ".join(
                f"{b.get('short_label')}:{b.get('remaining_percent')}%"
                for b in (agy_res.get("buckets") or [])
                if isinstance(b, dict)
            )
            log(
                f"ok: codex({codex_res.get('ok')}) rem={cp.get('remaining_percent')}% "
                f"credits={((codex_res.get('credits') or {}).get('balance'))} | "
                f"agy({agy_res.get('ok')}) [{agy_summary or agy_res.get('error')}]"
            )
        return 0 if (codex_res.get("ok") or agy_res.get("ok")) else 1
    finally:
        try:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)
            lock_fh.close()
        except Exception:
            pass


def main() -> int:
    parser = argparse.ArgumentParser(description="CodexQuotaLite v2 oneshot collector")
    parser.add_argument("--once", action="store_true", help="Fetch once and exit")
    parser.add_argument("--timeout", type=float, default=25.0, help="Subprocess timeout seconds")
    parser.add_argument("--quiet", action="store_true", help="Suppress stdout logging")
    parser.add_argument("--skip-agy", action="store_true", help="Skip Antigravity CLI query")
    args = parser.parse_args()
    return run_once(timeout=args.timeout, quiet=args.quiet, skip_agy=args.skip_agy)


if __name__ == "__main__":
    sys.exit(main())
