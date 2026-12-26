#!/usr/bin/env python3
"""Mail for shade organizer: IMAP and SMTP for the accounts Herald knows (~/.herald/conf.yaml,
every `kind: mail` / `provider: imap` source), over stdin / stdout, one JSON object per line.

    request   {"id": 7, "cmd": "list", "acct": "...", "folder": "INBOX", ...}
    answer    {"id": 7, "ok": true, "data": ...}   or   {"id": 7, "ok": false, "error": "..."}
    event     {"event": "new", "data": {...}}  ·  {"event": "sent", ...}  ·  {"event": "counts", ...}

Commands: accounts · folders · list · read · flag · move · delete · attachment · thumb · avatar ·
send · draft · sendLater · outbox · cancelLater · contacts · poll. Each account keeps one IMAP
connection for what the window asks (a new one when it drops); the requests run side by side, an
account's one after another. The mail itself is a local copy (see "the local copy"): lists come
from ~/.local/share/shade-organizer/mail.db and messages from its store/, kept in step with the
server by two more connections. Events: "changed" {acct, folder} when a folder's copy changed,
"mirror" {acct, done, total, left} while messages are being downloaded.
"""
import base64
import email
import email.header
import email.policy
import email.utils
import hashlib
import html
import imaplib
import json
import mimetypes
import os
import queue
import re
import smtplib
import sqlite3
import ssl
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from email.message import EmailMessage

try:
    import yaml
except ImportError:                       # python-yaml: the answer to every request says so
    yaml = None

CONF = os.path.expanduser(os.environ.get("HERALD_CONF", "~/.herald/conf.yaml"))
CACHE = os.path.expanduser("~/.cache/shade-organizer")
DATA = os.path.expanduser("~/.local/share/shade-organizer")
OUTBOX = os.path.join(DATA, "outbox.json")
CONTACTS = os.path.join(CACHE, "contacts.json")
EPOCH = datetime(1970, 1, 1, tzinfo=timezone.utc)

out_lock = threading.Lock()


def emit(obj):
    with out_lock:
        sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
        sys.stdout.flush()


# ── accounts ─────────────────────────────────────────────────────────────────────────────────

def tls():
    ctx = ssl.create_default_context()
    if os.environ.get("SHADE_ORGANIZER_INSECURE"):          # a test server with its own certificate
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
    return ctx


def load_accounts():
    if yaml is None:
        raise RuntimeError("python-yaml is missing (pacman -S python-yaml)")
    if not os.path.exists(CONF):
        raise RuntimeError("no Herald configuration at ~/.herald/conf.yaml")
    with open(CONF) as f:
        conf = yaml.safe_load(f) or {}
    out = []
    for s in conf.get("sources") or []:
        if s.get("kind") != "mail" or s.get("provider") != "imap":
            continue
        imap = s.get("imap") or s.get("server") or {}
        cred = s.get("credentials") or {}
        if not imap.get("host") or not cred.get("username"):
            continue
        user = cred["username"]
        addr = s.get("email") or s.get("address") or (user if "@" in user else "")
        smtp = s.get("smtp") or {}
        host = smtp.get("host") or re.sub(r"^imap\.", "smtp.", imap["host"])
        out.append({
            "id": s.get("id") or user, "name": s.get("name") or addr or user, "email": addr,
            "imap": {"host": imap["host"], "port": int(imap.get("port") or 993)},
            "smtp": {"host": host, "port": int(smtp.get("port") or 587)},
            "user": user, "password": cred.get("password") or "",
            "gmail": "gmail" in imap["host"] or "googlemail" in imap["host"],
        })
    return out


class Account:
    def __init__(self, conf):
        self.conf = conf
        self.lock = threading.RLock()
        self.conn = None
        self.selected = None
        self.folders = None          # [{path, name, role, delim}]
        self.caps = set()
        self.used = 0.0              # when the connection last answered
        self.validity = {}           # folder → UIDVALIDITY, from its last SELECT

    @property
    def id(self):
        return self.conf["id"]

    def imap(self):
        if self.conn is not None:
            if time.time() - self.used < 60:     # it answered a moment ago: no NOOP round trip
                self.used = time.time()
                return self.conn
            try:
                self.conn.noop()
                self.used = time.time()
                return self.conn
            except Exception:
                self.conn = None
        c = self.conf["imap"]
        if c["port"] == 143:
            m = imaplib.IMAP4(c["host"], 143, timeout=30)
            m.starttls(tls())
        else:
            m = imaplib.IMAP4_SSL(c["host"], c["port"], timeout=30, ssl_context=tls())
        m.login(self.conf["user"], self.conf["password"])
        self.caps = {x.decode().upper() if isinstance(x, bytes) else str(x).upper() for x in m.capabilities}
        self.conn = m
        self.selected = None
        self.used = time.time()
        return m

    def select(self, folder, readonly=True):
        m = self.imap()
        # a folder open for writing serves reading too: no switching back and forth
        if self.selected not in ((folder, readonly), (folder, False)):
            typ, data = m.select(quote(folder), readonly=readonly)
            if typ != "OK":
                raise RuntimeError(f"can't open {folder}: {data[0].decode(errors='replace') if data else ''}")
            self.selected = (folder, readonly)
            try:
                self.validity[folder] = m.untagged_responses.get("UIDVALIDITY", [b"0"])[0].decode()
            except Exception:
                self.validity[folder] = "0"
        return m


accounts = {}
accounts_error = ""


def account(acct_id):
    a = accounts.get(acct_id)
    if not a:
        raise RuntimeError(f"no account {acct_id}")
    return a


def quote(folder):
    return '"' + folder.replace("\\", "\\\\").replace('"', '\\"') + '"'


# ── folders ──────────────────────────────────────────────────────────────────────────────────

ROLE_FLAGS = {"\\SENT": "sent", "\\DRAFTS": "drafts", "\\TRASH": "trash", "\\JUNK": "junk",
              "\\ARCHIVE": "archive", "\\ALL": "all", "\\FLAGGED": "starred"}
ROLE_NAMES = [("sent", r"^(sent|sent items|sent mail|sent messages|verzonden|gesendet|poslano)$"),
              ("drafts", r"^(drafts?|concepten|entwürfe|skice)$"),
              ("trash", r"^(trash|deleted|deleted items|deleted messages|bin|prullenbak|papierkorb|smeće)$"),
              ("junk", r"^(junk|spam|junk e-mail|bulk mail|ongewenste e-mail)$"),
              ("archive", r"^(archive|archives|archief|archiv)$")]
ROLE_ORDER = ["inbox", "starred", "drafts", "sent", "archive", "all", "junk", "trash"]


def decode_utf7(s):
    """IMAP's modified UTF-7 folder names."""
    out, i = [], 0
    while i < len(s):
        if s[i] == "&":
            j = s.index("-", i)
            if j == i + 1:
                out.append("&")
            else:
                b = s[i + 1:j].replace(",", "/")
                b += "=" * (-len(b) % 4)
                out.append(base64.b64decode(b).decode("utf-16-be"))
            i = j + 1
        else:
            out.append(s[i])
            i += 1
    return "".join(out)


def list_folders(a):
    m = a.imap()
    typ, data = m.list()
    folders = []
    for raw in data or []:
        if not raw:
            continue
        line = raw.decode(errors="replace") if isinstance(raw, bytes) else str(raw)
        mt = re.match(r'\((?P<flags>[^)]*)\) (?P<delim>"[^"]*"|NIL) (?P<name>.+)$', line)
        if not mt:
            continue
        flags = mt.group("flags").upper().split()
        if "\\NOSELECT" in flags or "\\NONEXISTENT" in flags:
            continue
        path = mt.group("name").strip()
        if path.startswith('"'):
            path = path[1:-1].replace('\\"', '"').replace("\\\\", "\\")
        delim = mt.group("delim").strip('"') if mt.group("delim") != "NIL" else "/"
        name = decode_utf7(path)
        leaf = name.split(delim)[-1] if delim else name
        role = ""
        if path.upper() == "INBOX":
            role = "inbox"
        else:
            for f in flags:
                if f in ROLE_FLAGS:
                    role = ROLE_FLAGS[f]
            if not role:
                for r, pat in ROLE_NAMES:
                    if re.match(pat, leaf.strip(), re.I):
                        role = r
        folders.append({"path": path, "name": "Inbox" if role == "inbox" else leaf, "full": name,
                        "role": role, "delim": delim})
    # one folder per role (the first that says so)
    seen = set()
    for f in folders:
        if f["role"] and f["role"] in seen:
            f["role"] = ""
        seen.add(f["role"])
    folders.sort(key=lambda f: (ROLE_ORDER.index(f["role"]) if f["role"] in ROLE_ORDER else 99, f["full"].lower()))
    a.folders = folders
    return folders


def folder_for(a, role):
    if a.folders is None:
        list_folders(a)
    for f in a.folders:
        if f["role"] == role:
            return f["path"]
    return None


def cmd_folders(req):
    a = account(req["acct"])
    with a.lock:
        folders = list_folders(a)
        m = a.imap()
        for f in folders:
            if mirrors[a.id].synced(f["path"]):
                f["total"], f["unread"] = q("SELECT count(*), count(*) - sum(seen) FROM msgs WHERE acct = ? AND folder = ?",
                                            (a.id, f["path"]))[0]
                f["unread"] = f["unread"] or 0
            elif f["role"] in ("inbox", "drafts", "junk", "starred") or req.get("counts") == "all":
                try:
                    typ, data = m.status(quote(f["path"]), "(MESSAGES UNSEEN)")
                    s = data[0].decode() if data and data[0] else ""
                    f["total"] = int(re.search(r"MESSAGES (\d+)", s).group(1))
                    f["unread"] = int(re.search(r"UNSEEN (\d+)", s).group(1))
                except Exception:
                    pass
        return folders


# ── headers and snippets ─────────────────────────────────────────────────────────────────────

def one_line(s):
    return re.sub(r"\s+", " ", s or "").strip()


def text(h):
    try:
        return str(email.header.make_header(email.header.decode_header(h or ""))).strip()
    except Exception:
        return (h or "").strip()


def parse_date(h):
    try:
        d = email.utils.parsedate_to_datetime(h)
        return d if d.tzinfo else d.replace(tzinfo=timezone.utc)
    except (TypeError, ValueError, IndexError):
        return None


def drop_elements(s, tags, repl=""):
    """Every <tag …>…</tag> of these tags taken out, in one pass: an element left open takes the
    rest with it. (A regex with .*?</tag> retried at each opener is quadratic on unclosed ones.)"""
    low = s.lower()
    out, i = [], 0
    opener = re.compile(r"<(" + "|".join(tags) + r")\b", re.I)
    while True:
        mt = opener.search(s, i)
        if not mt:
            out.append(s[i:])
            return "".join(out)
        out.append(s[i:mt.start()])
        out.append(repl)
        end = low.find("</" + mt.group(1).lower(), mt.end())
        if end < 0:
            return "".join(out)
        close = low.find(">", end)
        i = len(s) if close < 0 else close + 1


def strip_html(s):
    s = drop_elements(s, ("script", "style", "head"), " ")
    s = re.sub(r"(?i)<br\s*/?>|</p>|</div>|</tr>|</li>|</h\d>", "\n", s)
    s = re.sub(r"<[^<>]+>", " ", s)
    s = html.unescape(s)
    s = re.sub(r"[ \t\xa0]+", " ", s)
    return re.sub(r"\n\s*\n+", "\n\n", s).strip()


TAGGY = re.compile(r"(?i)</?(br|p|div|h\d|font|span|a|b|i|table|td|tr|img|ul|li)\b[^<>]*>")


def snippet_of(head_bytes, body_bytes):
    """A line of text from the first part of a message, even when it was cut off midway."""
    try:
        msg = email.message_from_bytes(head_bytes + b"\r\n" + body_bytes)
        part = None
        for p in msg.walk():
            ct = p.get_content_type()
            if ct == "text/plain":
                part = p
                break
            if ct == "text/html" and part is None:
                part = p
        if part is None:
            return ""
        raw = part.get_payload()
        if not isinstance(raw, str):
            return ""
        cte = (part.get("Content-Transfer-Encoding") or "").lower()
        if cte == "base64":
            raw = re.sub(r"[^A-Za-z0-9+/]", "", raw)
            raw = raw[:len(raw) // 4 * 4]
            data = base64.b64decode(raw)
        elif cte == "quoted-printable":
            import quopri
            data = quopri.decodestring(raw.encode(errors="replace"))
        else:
            data = raw.encode(errors="replace")
        s = data.decode(part.get_content_charset() or "utf-8", errors="replace")
        if part.get_content_type() == "text/html" or TAGGY.search(s):      # some send HTML as text
            s = strip_html(s)
        s = re.sub(r"(?m)^>.*$", "", s)
        s = re.sub(r"\s+", " ", s).strip()
        return s[:200]
    except Exception:
        return ""


def addr_list(h):
    return [{"name": text(n), "addr": a} for n, a in email.utils.getaddresses([h or ""]) if a]


def remember_contacts(people):
    try:
        os.makedirs(CACHE, exist_ok=True)
        try:
            with open(CONTACTS) as f:
                book = json.load(f)
        except Exception:
            book = {}
        for p in people:
            a = p["addr"].lower()
            if not a or "noreply" in a or "no-reply" in a:
                continue
            e = book.get(a) or {"name": "", "n": 0}
            e["n"] += 1
            if p.get("name"):
                e["name"] = p["name"]
            book[a] = e
        with open(CONTACTS + ".tmp", "w") as f:
            json.dump(book, f)
        os.replace(CONTACTS + ".tmp", CONTACTS)
    except Exception:
        pass


FIELDS = "(UID FLAGS INTERNALDATE RFC822.SIZE BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (FROM TO CC SUBJECT DATE MESSAGE-ID CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-UNSUBSCRIBE)] BODY.PEEK[TEXT]<0.3000>)"


def fetch_items(a, m, folder, uids):
    if not uids:
        return []
    typ, resp = m.uid("FETCH", b",".join(uids), FIELDS.replace("(UID ", "(UID X-GM-MSGID X-GM-THRID ", 1) if a.conf["gmail"] else FIELDS)
    by_uid = {}
    cur = None
    for part in resp or []:
        if isinstance(part, tuple):
            meta = part[0].decode(errors="replace")
            u = re.search(r"UID (\d+)", meta)
            if u:
                cur = by_uid.setdefault(u.group(1), {"meta": "", "head": b"", "text": b""})
            if cur is None:
                continue
            cur["meta"] += meta
            if "HEADER.FIELDS" in meta:
                cur["head"] = part[1]
            elif "BODY[TEXT]" in meta:
                cur["text"] = part[1]
        elif isinstance(part, bytes) and cur is not None:
            cur["meta"] += part.decode(errors="replace")
    items = []
    for uid, d in by_uid.items():
        hdr = email.message_from_bytes(d["head"])
        flags = re.search(r"FLAGS \(([^)]*)\)", d["meta"])
        flags = flags.group(1).upper() if flags else ""
        frm = addr_list(hdr.get("From"))
        when = parse_date(hdr.get("Date"))
        if when is None:
            idate = re.search(r'INTERNALDATE "([^"]+)"', d["meta"])
            when = parse_date(idate.group(1)) if idate else EPOCH
        bs = d["meta"].lower()
        files = attachment_names(d["meta"])
        size = re.search(r"RFC822\.SIZE (\d+)", d["meta"])
        gm = re.search(r"X-GM-MSGID (\d+)", d["meta"])
        thr = re.search(r"X-GM-THRID (\d+)", d["meta"])
        subject = one_line(text(hdr.get("Subject"))) or "(no subject)"
        items.append({
            "acct": a.id, "folder": folder, "uid": int(uid), "key": msg_key(a, folder, uid, gm.group(1) if gm else ""),
            "from": (frm[0]["name"] or frm[0]["addr"]) if frm else "(unknown)",
            "fromAddr": frm[0]["addr"] if frm else "",
            "to": [p["name"] or p["addr"] for p in addr_list(hdr.get("To"))],
            "subject": subject,
            "thread": "t" + thr.group(1) if thr else subject_thread(subject),
            "date": when.astimezone().isoformat(),
            "seen": "\\SEEN" in flags, "flagged": "\\FLAGGED" in flags, "answered": "\\ANSWERED" in flags,
            "draft": "\\DRAFT" in flags,
            "attach": bool(files) or '"attachment"' in bs,
            "files": files,
            "size": int(size.group(1)) if size else 0,
            "invite": '"calendar"' in bs or ".ics" in bs,
            "snippet": snippet_of(d["head"], d["text"]),
        })
    items.sort(key=lambda x: x["date"], reverse=True)
    return items


QSTR = r'"(?:[^"\\]|\\.)*"'


def param_value(params, key):
    """A MIME parameter out of a BODYSTRUCTURE list ("k" "v" "k" "v"), RFC 2047 or 2231 encoded."""
    vals = [v[1:-1].replace('\\"', '"').replace("\\\\", "\\") for v in re.findall(QSTR, params)]
    for k, v in zip(vals[::2], vals[1::2]):
        k = k.lower()
        if k == key:
            return text(v)
        if k == key + "*":                         # charset'lang'percent-encoded
            cs, _, rest = v.partition("'")
            from urllib.parse import unquote
            return unquote(rest.partition("'")[2], encoding=cs or "utf-8", errors="replace")
    return ""


def attachment_names(meta):
    """The files a message carries, from its BODYSTRUCTURE: parts marked attachment, or failing
    that named parts that aren't pictures in the text or an invitation."""
    names = []
    for params in re.findall(r'\("attachment" \(((?:' + QSTR + r'\s*)*)\)', meta, re.I):
        n = param_value(params, "filename") or param_value(params, "name")
        if n:
            names.append(n)
    if not names:
        for kind, params in re.findall(r'\("([a-z]+)" ' + QSTR + r' \(((?:' + QSTR + r'\s*)*)\)', meta, re.I):
            n = param_value(params, "name")
            if n and kind.lower() != "image" and not n.lower().endswith(".ics"):
                names.append(n)
    return list(dict.fromkeys(names))[:12]


def search_uids(a, m, filt, query):
    crit = []
    if filt == "unread":
        crit.append("UNSEEN")
    elif filt == "starred":
        crit.append("FLAGGED")
    if query:
        if a.conf["gmail"]:
            typ, data = m.uid("SEARCH", "X-GM-RAW", '"' + query.replace('"', "") + '"', *crit)
            return (data[0] or b"").split()
        q = query.encode()
        typ, data = m.uid("SEARCH", "CHARSET", "UTF-8", *crit, "TEXT", '"' + query.replace('"', "") + '"') \
            if all(c < 128 for c in q) else (None, [b""])
        if typ is None:
            m.literal = q
            typ, data = m.uid("SEARCH", "CHARSET", "UTF-8", *crit, "TEXT")
        return (data[0] or b"").split()
    typ, data = m.uid("SEARCH", *(crit or ["ALL"]))
    return (data[0] or b"").split()


latest_list = [None]                     # the id of the list the window last asked for


class Superseded(Exception):
    pass


REPLY_PREFIX = re.compile(r"^(?:\s*(?:re|fwd?|aw|wg|sv|vs|antw|tr|rif|odg)(?:\[\d+\])?\s*:\s*)+", re.I)


def subject_thread(subject):
    """A thread where the server keeps none (Gmail does: X-GM-THRID): the subject, replies and
    forwards folded into the message they answer."""
    return "s:" + re.sub(r"\s+", " ", REPLY_PREFIX.sub("", subject or "")).strip().lower()


FILTERS = {"unread": "seen = 0", "starred": "flagged = 1", "attach": "attach = 1", "invite": "invite = 1"}


def cmd_list(req):
    """{acct ("*": every inbox), folder, offset, limit, filter: all|unread|starred|attach|invite, query}.
    From the local copy (which is then brought in step: "changed" follows if anything was new). A
    search, or a folder not copied yet, asks the server; such a list the window has stopped waiting
    for (another folder was clicked since) is dropped unasked."""
    off, lim = int(req.get("offset", 0)), int(req.get("limit", 60))
    filt = FILTERS.get(req.get("filter") or "")
    query = (req.get("query") or "").strip()
    accts = list(accounts.values()) if req.get("acct") == "*" else [account(req["acct"])]
    folder = "INBOX" if req.get("acct") == "*" else req.get("folder") or "INBOX"
    if not query and all(mirrors[a.id].synced(folder) for a in accts):
        for a in accts:
            mirrors[a.id].request(folder, 0, fresh=20)
        where = f"acct IN ({','.join('?' * len(accts))}) AND folder = ?" + (f" AND {filt}" if filt else "")
        args = [a.id for a in accts] + [folder]
        # one row per conversation, as Gmail lists them: its newest message here, unread while any is
        group = "acct, coalesce(nullif(thread, ''), 'u' || uid)"
        total = q(f"SELECT count(*) FROM (SELECT 1 FROM msgs WHERE {where} GROUP BY {group})", args)[0][0]
        rows = q(f"""SELECT {COLS}, unread, starred, uids FROM (
                       SELECT {COLS}, row_number() OVER w AS rn,
                              sum(1 - seen) OVER g AS unread, max(flagged) OVER g AS starred,
                              group_concat(uid) OVER g AS uids
                       FROM msgs WHERE {where}
                       WINDOW g AS (PARTITION BY {group}), w AS (PARTITION BY {group} ORDER BY date DESC))
                     WHERE rn = 1 ORDER BY date DESC LIMIT ? OFFSET ?""", args + [lim, off])
        items = []
        for r in rows:
            x = to_item(r)
            x.update(seen=not r[19], flagged=bool(r[20]), uids=[int(u) for u in str(r[21]).split(",")])
            items.append(x)
        add_people(items)
        return {"total": total, "items": items}
    if len(accts) > 1:
        merged, total = [], 0
        for a in accts:
            r = cmd_list(dict(req, acct=a.id, folder="INBOX", offset=0, limit=off + lim))
            merged += r["items"]
            total += r["total"]
        merged.sort(key=lambda x: x["date"], reverse=True)
        return {"total": total, "items": merged[off:off + lim]}
    a = accts[0]
    if not query:
        mirrors[a.id].request(folder, 0)
    with a.lock:
        if req.get("id") != latest_list[0]:
            raise Superseded("superseded")
        m = a.select(folder)
        uids = search_uids(a, m, req.get("filter"), query)
        uids.sort(key=int, reverse=True)
        if req.get("filter") in ("attach", "invite"):
            # no IMAP search for these: look through pages until enough turn up
            found, i = [], 0
            while len(found) < off + lim and i < len(uids) and i < 600:
                found += [x for x in fetch_items(a, m, folder, uids[i:i + 60]) if x[req["filter"]]]
                i += 60
            return {"total": len(found), "items": found[off:off + lim]}
        if req.get("id") != latest_list[0]:
            raise Superseded("superseded")
        items = fetch_items(a, m, folder, uids[off:off + lim])
    return {"total": len(uids), "items": items}


HIDDEN_ROLES = ("trash", "junk")


def thread_rows(a, thread):
    """Every message of a conversation, once each (Gmail lists one in several labels), oldest
    first; what's in the trash or junk only when nothing else is."""
    hidden = {folder_for(a, r) for r in HIDDEN_ROLES} - {None}
    rows = q(f"SELECT {COLS} FROM msgs WHERE acct = ? AND thread = ? ORDER BY date", (a.id, thread))
    return rows, hidden


def add_people(items):
    """Who is in each listed conversation and how many messages it has: "Pertti, me" · 4."""
    by = {}
    for x in items:
        if x.get("thread"):
            by.setdefault((x["acct"], x["thread"]), []).append(x)
    for (acct, thread), xs in by.items():
        a = accounts.get(acct)
        if not a:
            continue
        rows, hidden = thread_rows(a, thread)
        me = (a.conf["email"] or a.conf["user"] or "").lower()
        keys, people = set(), []
        for r in rows:
            if r[1] in hidden or (r[3] and r[3] in keys):
                continue
            keys.add(r[3] or f"{r[1]}/{r[2]}")
            who = "me" if (r[6] or "").lower() == me else (r[5] or r[6] or "").split(" ")[0].strip('"\'')
            if who and who not in people:
                people.append(who)
        for x in xs:
            x["count"] = max(1, len(keys))
            x["people"] = people[-3:]


def cmd_thread(req):
    """{acct, thread (or uid), folder}: the conversation's messages, oldest first, one copy each (the one in
    the folder open if it's there)."""
    a = account(req["acct"])
    folder = req.get("folder") or "INBOX"
    thread = req.get("thread") or ""
    if not thread and req.get("uid"):            # opened by its UID (the desk's mail widget)
        r = q("SELECT thread FROM msgs WHERE acct = ? AND folder = ? AND uid = ?", (a.id, folder, int(req["uid"])))
        thread = r[0][0] if r and r[0][0] else ""
    if not thread:
        return {"items": []}
    rows, hidden = thread_rows(a, thread)
    pick = {}
    for r in rows:
        k = r[3] or f"{r[1]}/{r[2]}"
        if r[1] in hidden and r[1] != folder:
            continue
        rank = 0 if r[1] == folder else 1 if r[1] == "INBOX" else 3 if r[1].startswith("[Gmail]/All") else 2
        if k not in pick or rank < pick[k][0]:
            pick[k] = (rank, r)
    items = sorted((to_item(r) for _, r in pick.values()), key=lambda x: x["date"])
    me = (a.conf["email"] or a.conf["user"] or "").lower()
    for x in items:
        x["mine"] = x["fromAddr"].lower() == me
    return {"items": items}


# ── reading ──────────────────────────────────────────────────────────────────────────────────

side = ThreadPoolExecutor(max_workers=8)   # pictures and thumbnails (slow lookups, many at once)


def cache_path(a, folder, uid, uidvalidity):
    h = hashlib.md5(f"{a.id}/{folder}/{uidvalidity}".encode()).hexdigest()[:12]
    d = os.path.join(CACHE, "msg", h)
    os.makedirs(d, exist_ok=True)
    return os.path.join(d, f"{uid}.eml")


def write_atomic(path, data):
    tmp = f"{path}.{threading.get_ident()}.tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


def raw_message(a, folder, uid):
    """A message's bytes: from the local copy (no network at all), else fetched and kept there."""
    r = q("SELECT key FROM msgs WHERE acct = ? AND folder = ? AND uid = ?", (a.id, folder, int(uid)))
    key = r[0][0] if r and r[0][0] else ""
    path = store_path(a, key) if key else ""
    if path and os.path.exists(path):
        with open(path, "rb") as f:
            return f.read()
    with a.lock:
        m = a.select(folder)
        old = cache_path(a, folder, uid, a.validity[folder])           # the cache before the copy
        if os.path.exists(old):
            with open(old, "rb") as f:
                return f.read()
        typ, resp = m.uid("FETCH", str(uid), "(BODY.PEEK[])")
    raw = next((p[1] for p in resp or [] if isinstance(p, tuple)), None)
    if raw is None:
        raise RuntimeError("that message is gone (moved or deleted elsewhere)")
    write_atomic(path or old, raw)
    return raw


def balanced_end(s, start, tag):
    """Where the element opened at s[start] (a <tag …>) closes: the end of its </tag>."""
    depth = 0
    for mt in re.compile(r"(?i)<(/?)" + tag + r"\b[^<>]*>").finditer(s, start):
        depth += -1 if mt.group(1) else 1
        if depth == 0:
            return mt.end()
    return len(s)


QUOTE_STARTS = [
    (r'<div\b[^<>]*class\s*=\s*["\'][^"\'<>]*gmail_quote', "div"),
    (r'<blockquote\b[^<>]*type\s*=\s*["\']?cite', "blockquote"),
    (r'<div\b[^<>]*class\s*=\s*["\'][^"\'<>]*(?:moz-cite-prefix|yahoo_quoted)', None),
    (r'<div\b[^<>]*id\s*=\s*["\']?(?:divRplyFwdMsg|appendonsend|mail-editor-reference-message-container)', None),
    (r'<hr\b[^<>]*id\s*=\s*["\']?stopSpelling', None),
]


def fold_quote(s):
    """Earlier messages quoted under a reply go behind a ••• toggle, as Gmail does. Only when
    something comes before them: a forward is all quote and stays open."""
    best = None
    for pat, tag in QUOTE_STARTS:
        mt = re.search("(?is)" + pat, s)
        if mt and (best is None or mt.start() < best[0]):
            best = (mt.start(), tag)
    if best is None:
        return s
    start, tag = best
    if not strip_html(s[:start]).strip():
        return s
    end = balanced_end(s, start, tag) if tag else len(s)
    return s[:start] + '<details class="shade-quote"><summary title="show the earlier messages">•••</summary>' \
        + s[start:end] + "</details>" + s[end:]


def mail_html(s, cids, allow_remote):
    """An HTML message as a fragment to set into a page of our own: its styles, then its body in a
    div that carries the body's own colours. Nothing that runs; pictures from the web held back
    unless allowed (the page also says so in its Content-Security-Policy)."""
    styles, low = [], s.lower()
    for mt in re.finditer(r"(?i)<style\b", s):
        end = low.find("</style>", mt.start()) if len(styles) < 50 else -1
        if end < 0:
            break
        styles.append(s[mt.start():end + 8])
    styles = "".join(styles)
    body = re.search(r"(?is)<body\b([^<>]*)>(.*?)(?:</body>|$)", s)
    attrs, s = (body.group(1), body.group(2)) if body else ("", re.sub(r"(?is)<!doctype[^>]*>|</?html\b[^>]*>|<head\b.*?</head>", "", s))
    s = drop_elements(s, ("script", "iframe", "object", "embed", "form", "title", "style", "textarea", "select", "noscript"))
    s = re.sub(r"(?i)<(script|iframe|object|embed|meta|link|base|frame|input|button)\b[^<>]*/?>", "", s)
    s = re.sub(r'(?i)\son\w+\s*=\s*("[^"]*"|\'[^\']*\'|[^\s>]+)', "", s)
    s = re.sub(r"(?i)javascript:", "", s)
    blocked = [0]

    def src(mt):
        v = mt.group(2)
        if v.lower().startswith("cid:"):
            p = cids.get(v[4:].strip("<>"))
            return mt.group(1) + ("file://" + p if p else "") + mt.group(3)
        if v.lower().startswith(("http:", "https:", "//")) and not allow_remote:
            blocked[0] += 1
            return mt.group(1) + mt.group(3)
        return mt.group(0)
    s = re.sub(r'(?i)(<img\b[^<>]*?\ssrc\s*=\s*["\'])([^"\']*)(["\'])', src, s)
    s = re.sub(r'(?i)(\sbackground\s*=\s*["\'])(cid:[^"\']*)(["\'])', src, s)
    # the body's own look (bgcolor, text colour, style) on the div that stands in for it
    style = []
    for name, prop in (("bgcolor", "background-color"), ("text", "color")):
        mt = re.search(name + r'\s*=\s*["\']?([#\w]+)', attrs, re.I)
        if mt:
            style.append(f"{prop}:{mt.group(1)}")
    mt = re.search(r'style\s*=\s*"([^"]*)"', attrs, re.I) or re.search(r"style\s*=\s*'([^']*)'", attrs, re.I)
    if mt:
        style.append(html.escape(mt.group(1)))
    return styles + f'<div class="shade-body" style="{";".join(style)}">' + fold_quote(s) + "</div>", blocked[0]


# an address starts where a word does and has bounded parts: linear on any text (an unbounded
# [\w.+-]+@ retried at every letter of a long run was quadratic, and froze the helper for seconds)
PLAIN_BG = re.compile(r"(?:#f{3}\b|#f{6}\b|white|transparent|none|inherit|initial|unset|rgba?\(\s*255\s*,\s*255\s*,\s*255)", re.I)


def designed(page):
    """An HTML message laid out as a page of its own (colours behind it, pictures, tables in tables:
    a newsletter, a receipt) rather than text with some formatting. The first keeps its white page,
    the second is shown in the theme, as plain text is. Judged on what's new in it: the earlier
    messages quoted under a reply (their signatures' tables and logos) don't count."""
    page = re.sub(r'(?is)<details class="shade-quote">.*</details>', "", page)
    if re.search(r"(?i)background-image|\sbackground\s*=", page):
        return True
    # a white page behind text is still text (bgcolor="#ffffff" on a receipt-shaped letter)
    for mt in re.finditer(r"(?i)\bbgcolor\s*=\s*[\"']?([#\w]+)|background(?:-color)?\s*:\s*([^;\"'}]+)", page):
        if not PLAIN_BG.match((mt.group(1) or mt.group(2)).strip()):
            return True
    # pictures that make the layout; a signature's logo and its little icons don't
    def big(tag):
        w = re.search(r"(?i)\bwidth\s*[=:]\s*[\"']?(\d+)", tag)
        h = re.search(r"(?i)\bheight\s*[=:]\s*[\"']?(\d+)", tag)
        return not ((w and int(w.group(1)) <= 160) or (h and int(h.group(1)) <= 120))
    pictures = sum(1 for t in re.findall(r"(?i)<img\b[^<>]*>", page) if big(t))
    return pictures > 2 or len(re.findall(r"(?i)<table\b", page)) > 2


URL = re.compile(r"(https?://[^\s<>\"']+[^\s<>\"'.,;:!?)\]])|((?<![\w.+-])[\w.+-]{1,64}@[\w-]{1,63}(?:\.[\w-]{1,63}){1,8})")


def text_html(t):
    """Plain text as HTML: links live, the quoted tail of a reply folded away."""
    def line(l):
        out, i = [], 0
        for mt in URL.finditer(l):
            out.append(html.escape(l[i:mt.start()]))
            u = mt.group(0)
            href = u if mt.group(1) else "mailto:" + u
            out.append(f'<a href="{html.escape(href)}">{html.escape(u)}</a>')
            i = mt.end()
        out.append(html.escape(l[i:]))
        return "".join(out)
    lines = (t or "").replace("\r\n", "\n").rstrip().split("\n")
    # the quote: from the first ">" line after which every line with text is quoted
    q = None
    for i in range(len(lines) - 1, -1, -1):
        if lines[i].startswith(">"):
            q = i
        elif lines[i].strip():
            break
    if q is not None:
        while q > 0 and lines[q - 1].startswith(">"):
            q -= 1
        j = q - 1
        while j >= 0 and not lines[j].strip():
            j -= 1
        if j >= 0 and re.search(r"(wrote|schreef|schrieb|écrit|napisao|escribió|scrisse):\s*$", lines[j], re.I):
            q = j
        if not any(l.strip() for l in lines[:q]):
            q = None
    if q is None or q == 0:
        return '<div class="shade-text">' + "\n".join(line(l) for l in lines) + "</div>"
    return '<div class="shade-text">' + "\n".join(line(l) for l in lines[:q]) \
        + '<details class="shade-quote"><summary title="show the earlier messages">•••</summary>' \
        + "\n".join(line(l) for l in lines[q:]) + "</details></div>"


def parse_ics(data):
    """The first VEVENT of an invite: what, when, where."""
    s = data.decode("utf-8", errors="replace")
    s = re.sub(r"\r?\n[ \t]", "", s)
    ev = re.search(r"BEGIN:VEVENT(.*?)END:VEVENT", s, re.S)
    if not ev:
        return None
    body = ev.group(1)

    def field(name):
        mt = re.search(r"^" + name + r"(;[^:\n]*)?:(.*)$", body, re.M)
        return (mt.group(1) or "", mt.group(2).strip()) if mt else ("", "")

    def when(name):
        params, v = field(name)
        if not v:
            return None, False
        allday = "VALUE=DATE" in params.upper() and "T" not in v
        try:
            if allday:
                return datetime.strptime(v, "%Y%m%d").date().isoformat(), True
            if v.endswith("Z"):
                d = datetime.strptime(v, "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc)
            else:
                tz = re.search(r"TZID=([^;:]+)", params)
                d = datetime.strptime(v[:15], "%Y%m%dT%H%M%S")
                try:
                    from zoneinfo import ZoneInfo
                    d = d.replace(tzinfo=ZoneInfo(tz.group(1))) if tz else d.astimezone()
                except Exception:
                    d = d.astimezone()
            return d.astimezone().isoformat(), False
        except ValueError:
            return None, False
    start, allday = when("DTSTART")
    end, _ = when("DTEND")
    unesc = lambda t: t.replace("\\n", "\n").replace("\\,", ",").replace("\\;", ";")
    return {"title": unesc(field("SUMMARY")[1]), "start": start, "end": end, "allday": allday,
            "location": unesc(field("LOCATION")[1]), "uid": field("UID")[1],
            "method": (re.search(r"^METHOD:(.*)$", s, re.M).group(1).strip() if re.search(r"^METHOD:", s, re.M) else "")}


def safe_name(name):
    return re.sub(r"[/\\\x00]", "_", name).lstrip(".") or "file"


def cmd_read(req):
    a = account(req["acct"])
    folder, uid = req.get("folder") or "INBOX", int(req["uid"])
    raw = raw_message(a, folder, uid)
    if req.get("markSeen", True):
        def mark():                      # after the answer has gone out
            try:
                mark_local(a.id, folder, [uid], seen=True)
                with a.lock:
                    a.select(folder, readonly=False).uid("STORE", str(uid), "+FLAGS.SILENT", "(\\Seen)")
            except Exception:
                pass
        req["_after"] = mark
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    att_dir = os.path.join(CACHE, "parts", hashlib.md5(f"{a.id}/{folder}/{uid}".encode()).hexdigest()[:12])
    os.makedirs(att_dir, exist_ok=True)
    plain, rich, attachments, cids, invite = None, None, [], {}, None
    for i, part in enumerate(msg.walk()):
        if part.is_multipart():
            continue
        ct = part.get_content_type()
        disp = part.get_content_disposition()
        name = part.get_filename()
        cid = (part.get("Content-ID") or "").strip("<> ")
        if ct == "text/calendar" or (name or "").lower().endswith(".ics"):
            data = part.get_payload(decode=True) or b""
            invite = parse_ics(data)
            if invite:
                p = os.path.join(att_dir, "invite.ics")
                write_atomic(p, data)
                invite["file"] = p
        if disp == "attachment" or (name and not (ct.startswith("image/") and cid and disp != "attachment")):
            if ct not in ("text/calendar",) or name:
                # on disk once, so it opens, previews and saves without another read
                os.makedirs(os.path.join(att_dir, str(i)), exist_ok=True)
                p = os.path.join(att_dir, str(i), safe_name(name or f"part-{i}"))   # its own name, for the apps that show it
                if not os.path.exists(p):
                    write_atomic(p, part.get_payload(decode=True) or b"")
                attachments.append({"index": i, "name": name or f"part-{i}", "type": ct, "size": os.path.getsize(p), "path": p})
            continue
        if ct.startswith("image/") and cid:
            ext = mimetypes.guess_extension(ct) or ".img"
            p = os.path.join(att_dir, re.sub(r"[^\w.-]", "_", cid) + ext)
            if not os.path.exists(p):
                write_atomic(p, part.get_payload(decode=True) or b"")
            cids[cid] = p
            continue
        if ct == "text/plain" and plain is None:
            try:
                plain = part.get_content()
            except Exception:
                plain = (part.get_payload(decode=True) or b"").decode("utf-8", errors="replace")
        elif ct == "text/html" and rich is None:
            try:
                rich = part.get_content()
            except Exception:
                rich = (part.get_payload(decode=True) or b"").decode("utf-8", errors="replace")
    blocked = 0
    page = ""
    if rich:
        page, blocked = mail_html(rich, cids, req.get("remote", False))
    plain_text = plain if plain is not None else (strip_html(rich) if rich else "")
    people = addr_list(msg.get("From")) + addr_list(msg.get("To")) + addr_list(msg.get("Cc"))
    remember_contacts(people)
    when = parse_date(msg.get("Date")) or EPOCH
    unsub = msg.get("List-Unsubscribe") or ""
    unsub_url = next(iter(re.findall(r"<(https?://[^>]+)>", unsub)), "") or next(iter(re.findall(r"<(mailto:[^>]+)>", unsub)), "")
    return {
        "acct": a.id, "folder": folder, "uid": uid,
        "from": addr_list(msg.get("From")), "to": addr_list(msg.get("To")), "cc": addr_list(msg.get("Cc")),
        "replyTo": addr_list(msg.get("Reply-To")),
        "subject": one_line(text(msg.get("Subject"))) or "(no subject)",
        "date": when.astimezone().isoformat(),
        "messageId": (msg.get("Message-ID") or "").strip(),
        "references": " ".join((msg.get("References") or "").split()),
        "text": plain_text,
        "html": page, "designed": bool(page) and designed(page),
        "textHtml": text_html(plain_text), "base": "file://" + att_dir + "/",
        "remoteBlocked": blocked,
        "attachments": attachments, "invite": invite, "unsubscribe": unsub_url,
    }


def cmd_attachment(req):
    a = account(req["acct"])
    folder, uid, idx = req.get("folder") or "INBOX", int(req["uid"]), int(req["index"])
    raw = raw_message(a, folder, uid)
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    for i, part in enumerate(msg.walk()):
        if i == idx:
            name = safe_name(part.get_filename() or f"part-{i}")
            dest = req.get("dest") or os.path.join(CACHE, "open", hashlib.md5(f"{a.id}/{folder}/{uid}".encode()).hexdigest()[:12])
            if os.path.isdir(dest) or not req.get("dest"):
                os.makedirs(dest, exist_ok=True)
                dest = os.path.join(dest, name)
            with open(dest, "wb") as f:
                f.write(part.get_payload(decode=True) or b"")
            return {"path": dest}
    raise RuntimeError("that attachment isn't there")


def cmd_thumb(req):
    """A picture of a file's first page (PDF), for the attachment cards; "" when there's none."""
    path = req["path"]
    out = path + ".thumb.png"
    if os.path.exists(out):
        return {"path": out}
    if path.lower().endswith(".pdf"):
        import subprocess
        base = out[:-4]
        r = subprocess.run(["pdftoppm", "-png", "-singlefile", "-f", "1", "-l", "1", "-scale-to", "480", path, base],
                           capture_output=True, timeout=20)
        if r.returncode == 0 and os.path.exists(out):
            return {"path": out}
    return {"path": ""}


# ── who wrote: their picture ─────────────────────────────────────────────────────────────────

AVATARS = os.path.join(CACHE, "avatars")
FREEMAIL = {"gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "live.com", "msn.com", "yahoo.com",
            "icloud.com", "me.com", "mac.com", "proton.me", "protonmail.com", "pm.me", "gmx.com", "gmx.net",
            "gmx.de", "web.de", "aol.com", "mail.com", "yandex.com", "yandex.ru", "zoho.com", "tutanota.com",
            "fastmail.com", "hey.com", "t-online.de", "orange.fr", "free.fr", "libero.it", "seznam.cz", "wp.pl"}
avatar_lock = threading.Lock()
avatar_busy = {}                         # address → Event, so one lookup serves every row asking


def http_get(url, limit=1 << 20):
    import urllib.request
    r = urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "shade-organizer"}), timeout=5)
    if r.status != 200:
        return None, ""
    return r.read(limit), (r.headers.get("Content-Type") or "").split(";")[0].strip().lower()


def org_domain(domain):
    """mail.news.example.co.uk → example.co.uk (near enough without the public suffix list)."""
    parts = domain.split(".")
    n = 3 if len(parts) >= 3 and len(parts[-2]) <= 3 and len(parts[-1]) == 2 else 2
    return ".".join(parts[-n:])


def find_avatar(addr):
    """Their Gravatar; else the sender domain's BIMI logo (what Gmail shows for brands); else the
    domain's touch icon. Never for free-mail domains, whose logo says nothing about the person."""
    sha = hashlib.sha256(addr.encode()).hexdigest()
    try:
        data, ct = http_get(f"https://gravatar.com/avatar/{sha}?s=160&d=404")
        if data and ct.startswith("image/"):
            return data, mimetypes.guess_extension(ct) or ".png"
    except Exception:
        pass
    domain = addr.rpartition("@")[2]
    if not domain or domain in FREEMAIL:
        return None, ""
    org = org_domain(domain)
    for d in dict.fromkeys([domain, org]):
        try:
            import subprocess
            r = subprocess.run(["dig", "+short", "+time=2", "+tries=1", "TXT", f"default._bimi.{d}"],
                               capture_output=True, text=True, timeout=4)
            mt = re.search(r"l=(https://[^;\"\s]+)", r.stdout.replace('" "', ""))
            if mt:
                data, ct = http_get(mt.group(1))
                if data and b"<svg" in data[:2000]:
                    return data, ".svg"
        except Exception:
            pass
    for url in (f"https://{org}/apple-touch-icon.png", f"https://www.{org}/apple-touch-icon.png"):
        try:
            data, ct = http_get(url)
            if data and ct in ("image/png", "image/jpeg") and len(data) > 600:
                return data, ".png" if ct == "image/png" else ".jpg"
        except Exception:
            pass
    return None, ""


def cmd_avatar(req):
    """{addr} → {path}: a picture of who wrote, cached; "" when none was found (asked again in a week)."""
    addr = (req.get("addr") or "").strip().lower()
    if "@" not in addr:
        return {"path": ""}
    os.makedirs(AVATARS, exist_ok=True)
    base = os.path.join(AVATARS, hashlib.sha256(addr.encode()).hexdigest()[:24])
    with avatar_lock:
        ev = avatar_busy.get(addr)
        mine = ev is None
        if mine:
            ev = avatar_busy[addr] = threading.Event()
    if not mine:
        ev.wait(30)
    try:
        for ext in (".png", ".jpg", ".svg", ".gif", ".webp"):
            if os.path.exists(base + ext):
                return {"path": base + ext}
        none = base + ".none"
        if os.path.exists(none) and time.time() - os.path.getmtime(none) < 7 * 86400:
            return {"path": ""}
        if not mine:
            return {"path": ""}
        data, ext = find_avatar(addr)
        if not data:
            open(none, "w").close()
            return {"path": ""}
        write_atomic(base + ext, data)
        return {"path": base + ext}
    finally:
        if mine:
            with avatar_lock:
                avatar_busy.pop(addr, None)
            ev.set()


# ── the local copy ───────────────────────────────────────────────────────────────────────────
#
# Every folder's messages (who, subject, a line of text, flags, files) are kept in a SQLite file and
# every message itself on disk, so lists and messages open without asking the server. Each account
# has two more connections: one keeps the folders in step (new and gone messages; flags, only those
# changed since last time where the server has CONDSTORE), one downloads the messages not on disk
# yet, newest first. A message is stored once under its key: Gmail's X-GM-MSGID, the same message
# in every label; elsewhere its folder, UIDVALIDITY and UID.

DB_PATH = os.path.join(DATA, "mail.db")
STORE = os.path.join(DATA, "store")
SCHEMA = """
CREATE TABLE IF NOT EXISTS folders(acct TEXT, folder TEXT, validity TEXT, modseq INTEGER, synced REAL,
    PRIMARY KEY(acct, folder));
CREATE TABLE IF NOT EXISTS msgs(acct TEXT, folder TEXT, uid INTEGER, key TEXT, date TEXT, fromName TEXT,
    fromAddr TEXT, tos TEXT, subject TEXT, snippet TEXT, seen INTEGER, flagged INTEGER, answered INTEGER,
    draft INTEGER, attach INTEGER, files TEXT, invite INTEGER, size INTEGER, thread TEXT, PRIMARY KEY(acct, folder, uid));
CREATE INDEX IF NOT EXISTS msgs_list ON msgs(acct, folder, date DESC);
CREATE INDEX IF NOT EXISTS msgs_key ON msgs(acct, key);
"""
COLS = "acct, folder, uid, key, date, fromName, fromAddr, tos, subject, snippet, seen, flagged, answered, draft, attach, files, invite, size, thread"
db_lock = threading.RLock()
_db = []


def q(sql, args=()):
    with db_lock:
        if not _db:
            os.makedirs(DATA, exist_ok=True)
            c = sqlite3.connect(DB_PATH, check_same_thread=False, isolation_level=None)
            c.execute("PRAGMA journal_mode=WAL")
            c.execute("PRAGMA synchronous=NORMAL")
            c.executescript(SCHEMA)
            if "thread" not in [r[1] for r in c.execute("PRAGMA table_info(msgs)")]:
                c.execute("ALTER TABLE msgs ADD COLUMN thread TEXT")      # older copies: filled in by the next sync
            c.execute("CREATE INDEX IF NOT EXISTS msgs_thread ON msgs(acct, thread)")
            _db.append(c)
        return _db[0].execute(sql, args).fetchall()


def q_many(sql, rows):
    with db_lock:
        q("BEGIN")
        try:
            _db[0].executemany(sql, rows)
            q("COMMIT")
        except Exception:
            q("ROLLBACK")
            raise


def to_row(x):
    return (x["acct"], x["folder"], x["uid"], x.get("key", ""), x["date"], x["from"], x["fromAddr"], json.dumps(x["to"]),
            x["subject"], x["snippet"], int(x["seen"]), int(x["flagged"]), int(x["answered"]), int(x["draft"]),
            int(x["attach"]), json.dumps(x["files"]), int(x["invite"]), x["size"], x.get("thread") or "")


def to_item(r):
    return {"acct": r[0], "folder": r[1], "uid": r[2], "key": r[3], "date": r[4], "from": r[5], "fromAddr": r[6],
            "to": json.loads(r[7] or "[]"), "subject": one_line(r[8]),
            "snippet": re.sub(r"\s+", " ", strip_html(r[9])).strip() if TAGGY.search(r[9] or "") else r[9], "seen": bool(r[10]), "flagged": bool(r[11]),
            "answered": bool(r[12]), "draft": bool(r[13]), "attach": bool(r[14]), "files": json.loads(r[15] or "[]"),
            "invite": bool(r[16]), "size": r[17], "thread": r[18] or ""}


def store_path(a, key):
    d = os.path.join(STORE, hashlib.md5(a.id.encode()).hexdigest()[:10], key[-2:])
    os.makedirs(d, exist_ok=True)
    return os.path.join(d, key + ".eml")


def msg_key(a, folder, uid, gm_id):
    if gm_id:
        return "g" + gm_id
    return f"{hashlib.md5(folder.encode()).hexdigest()[:8]}.{a.validity.get(folder, '0')}.{uid}"


def mark_local(acct, folder, uids, **flags):
    """What the window just did, in the copy at once (the server hears it too)."""
    sets = ", ".join(f"{k} = ?" for k in flags)
    q_many(f"UPDATE msgs SET {sets} WHERE acct = ? AND folder = ? AND uid = ?",
           [(*[int(v) for v in flags.values()], acct, folder, int(u)) for u in uids])


def drop_local(acct, folder, uids):
    q_many("DELETE FROM msgs WHERE acct = ? AND folder = ? AND uid = ?", [(acct, folder, int(u)) for u in uids])


class Mirror:
    def __init__(self, a):
        self.a = a
        self.sync_conn = Account(a.conf)
        self.dl_conn = Account(a.conf)
        self.lock = threading.Lock()
        self.queue = queue.PriorityQueue()
        self.pending = {}                 # folder → [Event] waiting for its sync
        self.prio = {}                    # folder → the most urgent it was asked for
        self.last = {}                    # folder → when it was last in step
        self.seq = 0
        self.more = threading.Event()     # new messages listed: the downloader has work
        self.progress_at = 0
        threading.Thread(target=self.run, daemon=True, name=f"sync {a.id}").start()
        threading.Thread(target=self.download, daemon=True, name=f"download {a.id}").start()

    def synced(self, folder):
        return bool(q("SELECT 1 FROM folders WHERE acct = ? AND folder = ?", (self.a.id, folder)))

    def request(self, folder, prio=2, wait=0, fresh=0):
        """Bring a folder in step (prio 0 first). wait: seconds to wait for it, then its new messages.
        fresh: skip it if it was in step that recently."""
        if fresh and time.time() - self.last.get(folder, 0) < fresh:
            return []
        ev = threading.Event()
        ev.new = []
        with self.lock:
            self.pending.setdefault(folder, []).append(ev)
            self.prio[folder] = min(prio, self.prio.get(folder, 99))
            self.seq += 1
            self.queue.put((prio, self.seq, folder))
        if wait:
            ev.wait(wait)
        return ev.new

    def run(self):
        try:
            folders = list_folders(self.sync_conn)
            self.a.folders = self.a.folders or folders
        except Exception as e:
            log(f"{self.a.id}: no folder list ({e})")
            folders = [{"path": "INBOX", "role": "inbox"}]
        order = {"inbox": 0, "drafts": 1, "sent": 1, "starred": 1, "junk": 2, "trash": 2, "all": 4}
        for f in folders:
            self.request(f["path"], 1 + order.get(f["role"], 3))
        threading.Thread(target=self.every, args=(folders,), daemon=True).start()
        while True:
            prio, seq, folder = self.queue.get()
            with self.lock:
                waiters = self.pending.pop(folder, None)
                self.prio.pop(folder, None)
            if waiters is None:                # done already, asked for twice
                continue
            new = []
            for attempt in (1, 2):
                try:
                    new = self.sync(folder, prio)
                    break
                except Exception as e:
                    self.sync_conn.conn = None
                    if attempt == 2:
                        log(f"{self.a.id}: {folder} not in step ({e})")
            self.last[folder] = time.time()
            for ev in waiters:
                ev.new = new
                ev.set()

    def every(self, folders):
        """All folders in step again every ten minutes (the inbox follows the window's polls)."""
        while True:
            time.sleep(600)
            for f in folders:
                self.request(f["path"], 5, fresh=300)

    def urgent(self, prio):
        """Something more urgent is waiting (the window opened a folder, a poll)."""
        with self.lock:
            return any(p < prio for p in self.prio.values())

    def sync(self, folder, prio=2):
        a, c = self.a, self.sync_conn
        with c.lock:
            m = c.select(folder)
            v = c.validity[folder]
            row = q("SELECT validity, modseq FROM folders WHERE acct = ? AND folder = ?", (a.id, folder))
            if row and row[0][0] != v:         # the server renumbered the folder: start it over
                q("DELETE FROM msgs WHERE acct = ? AND folder = ?", (a.id, folder))
                q("DELETE FROM folders WHERE acct = ? AND folder = ?", (a.id, folder))
                row = []
            modseq = None
            if "CONDSTORE" in c.caps:
                typ, d = m.status(quote(folder), "(HIGHESTMODSEQ)")
                mt = re.search(rb"HIGHESTMODSEQ (\d+)", d[0] if d and d[0] else b"")
                modseq = int(mt.group(1)) if mt else None
            typ, d = m.uid("SEARCH", "ALL")
            server = {int(x) for x in (d[0] or b"").split()}
        local = {r[0] for r in q("SELECT uid FROM msgs WHERE acct = ? AND folder = ?", (a.id, folder))}
        changed = False
        gone = local - server
        if gone:
            drop_local(a.id, folder, gone)
            changed = True
        missing = sorted(server - local, reverse=True)          # newest first: the list fills from the top
        new = []
        for i in range(0, len(missing), 200):
            if i and self.urgent(prio):        # a long first copy makes way, and goes on after
                self.request(folder, prio)
                return new
            with c.lock:
                m = c.select(folder)
                items = fetch_items(c, m, folder, [str(u).encode() for u in missing[i:i + 200]])
            q_many(f"INSERT OR REPLACE INTO msgs ({COLS}) VALUES ({','.join('?' * 19)})", [to_row(x) for x in items])
            if row:
                new += items
            changed = True
            emit({"event": "changed", "data": {"acct": a.id, "folder": folder}})
            self.more.set()
        # flags of what was there already: only those changed since last time, where the server can say
        if row and local - gone:
            with c.lock:
                m = c.select(folder)
                if modseq and row[0][1]:
                    typ, resp = m.uid("FETCH", "1:*", f"(UID FLAGS) (CHANGEDSINCE {row[0][1]})") if modseq != row[0][1] else ("OK", [])
                else:
                    typ, resp = m.uid("FETCH", "1:*", "(UID FLAGS)")
            have = {r[0]: r[1:] for r in q("SELECT uid, seen, flagged, answered, draft FROM msgs WHERE acct = ? AND folder = ?", (a.id, folder))}
            ups = []
            for part in resp or []:
                line = part[0] if isinstance(part, tuple) else part
                if not isinstance(line, bytes):
                    continue
                mu, mf = re.search(rb"UID (\d+)", line), re.search(rb"FLAGS \(([^)]*)\)", line)
                if not mu or not mf:
                    continue
                u, fl = int(mu.group(1)), mf.group(1).upper()
                now = (int(b"\\SEEN" in fl), int(b"\\FLAGGED" in fl), int(b"\\ANSWERED" in fl), int(b"\\DRAFT" in fl))
                if u in have and tuple(have[u]) != now:
                    ups.append((*now, a.id, folder, u))
            if ups:
                q_many("UPDATE msgs SET seen = ?, flagged = ?, answered = ?, draft = ? WHERE acct = ? AND folder = ? AND uid = ?", ups)
                changed = True
        # copied before threads were kept: their threads, once
        if q("SELECT 1 FROM msgs WHERE acct = ? AND folder = ? AND thread IS NULL LIMIT 1", (a.id, folder)):
            self.fill_threads(folder)
            changed = True
        q("INSERT OR REPLACE INTO folders (acct, folder, validity, modseq, synced) VALUES (?, ?, ?, ?, ?)",
          (a.id, folder, v, modseq, time.time()))
        if changed:
            emit({"event": "changed", "data": {"acct": a.id, "folder": folder}})
        return new

    def fill_threads(self, folder):
        a, c = self.a, self.sync_conn
        threads = {}
        if a.conf["gmail"]:
            with c.lock:
                typ, resp = c.select(folder).uid("FETCH", "1:*", "(UID X-GM-THRID)")
            for part in resp or []:
                line = part[0] if isinstance(part, tuple) else part
                mt = re.search(rb"UID (\d+).*?X-GM-THRID (\d+)|X-GM-THRID (\d+).*?UID (\d+)", line or b"") if isinstance(line, bytes) else None
                if mt:
                    uid, thr = (mt.group(1), mt.group(2)) if mt.group(1) else (mt.group(4), mt.group(3))
                    threads[int(uid)] = "t" + thr.decode()
        rows = q("SELECT uid, subject FROM msgs WHERE acct = ? AND folder = ? AND thread IS NULL", (a.id, folder))
        q_many("UPDATE msgs SET thread = ? WHERE acct = ? AND folder = ? AND uid = ?",
               [(threads.get(uid) or subject_thread(subj), a.id, folder, uid) for uid, subj in rows])

    def download(self):
        """Every message onto disk, newest first, a few megabytes at a time."""
        a, c = self.a, self.dl_conn
        root = os.path.dirname(os.path.dirname(store_path(a, "00")))
        have = {f[:-4] for _, _, files in os.walk(root) for f in files if f.endswith(".eml")}
        while True:
            rows = q("SELECT key, folder, uid, size FROM msgs WHERE acct = ? AND key != '' ORDER BY date DESC", (a.id,))
            keys, todo = set(), {}
            for key, folder, uid, size in rows:
                keys.add(key)
                if key not in have and key not in todo:
                    todo[key] = (folder, uid, size)
            self.report(len(keys) - len(todo), len(keys), sum(t[2] for t in todo.values()), force=not todo)
            if not todo:
                self.more.wait()
                self.more.clear()
                continue
            first = next(iter(todo.values()))[0]
            batch, size = {}, 0
            for key, (folder, uid, sz) in todo.items():
                if folder != first:
                    continue
                if batch and (len(batch) >= 25 or size + sz > 8 << 20):
                    break
                batch[uid] = key
                size += sz
            try:
                with c.lock:
                    m = c.select(first)
                    typ, resp = m.uid("FETCH", uidset(batch), "(UID BODY.PEEK[])")
                got = set()
                for part in resp or []:
                    if isinstance(part, tuple):
                        mu = re.search(rb"UID (\d+)", part[0])
                        if mu and int(mu.group(1)) in batch:
                            key = batch[int(mu.group(1))]
                            write_atomic(store_path(a, key), part[1])
                            have.add(key)
                            got.add(key)
                for key in set(batch.values()) - got:           # gone from the server meanwhile
                    have.add(key)
            except Exception as e:
                c.conn = None
                log(f"{a.id}: download paused ({e})")
                time.sleep(15)

    def report(self, done, total, left, force=False):
        if force or time.time() - self.progress_at > 2:
            self.progress_at = time.time()
            emit({"event": "mirror", "data": {"acct": self.a.id, "done": done, "total": total, "left": left}})


mirrors = {}


def log(s):
    sys.stderr.write("organizer-mail: " + s + "\n")
    sys.stderr.flush()


# ── changing ─────────────────────────────────────────────────────────────────────────────────

def uidset(uids):
    return ",".join(str(int(u)) for u in uids)


def cmd_flag(req):
    a = account(req["acct"])
    flag = {"seen": "\\Seen", "flagged": "\\Flagged", "answered": "\\Answered"}[req["flag"]]
    mark_local(a.id, req.get("folder") or "INBOX", req["uids"], **{req["flag"]: req.get("on", True)})
    with a.lock:
        m = a.select(req.get("folder") or "INBOX", readonly=False)
        m.uid("STORE", uidset(req["uids"]), ("+" if req.get("on", True) else "-") + "FLAGS.SILENT", f"({flag})")
    return True


def move(a, folder, uids, dest):
    m = a.select(folder, readonly=False)
    if "MOVE" in a.caps:
        typ, data = m.uid("MOVE", uidset(uids), quote(dest))
    else:
        typ, data = m.uid("COPY", uidset(uids), quote(dest))
        if typ == "OK":
            m.uid("STORE", uidset(uids), "+FLAGS.SILENT", "(\\Deleted)")
            if "UIDPLUS" in a.caps:
                m.uid("EXPUNGE", uidset(uids))
            else:
                m.expunge()
    if typ != "OK":
        raise RuntimeError(f"couldn't move to {decode_utf7(dest)}")


def cmd_move(req):
    """{acct, folder, uids, to: a role (archive, trash, junk, inbox) or a folder path}"""
    a = account(req["acct"])
    with a.lock:
        to = req["to"]
        dest = folder_for(a, to) if to in ROLE_ORDER else to
        if not dest and to == "archive":
            # no archive folder: Gmail's All Mail does it; elsewhere make "Archive"
            dest = folder_for(a, "all")
            if not dest:
                a.imap().create(quote("Archive"))
                list_folders(a)
                dest = "Archive"
        if not dest:
            raise RuntimeError(f"this account has no {to} folder")
        move(a, req.get("folder") or "INBOX", req["uids"], dest)
    drop_local(a.id, req.get("folder") or "INBOX", req["uids"])
    mirrors[a.id].request(dest, 1)
    return {"to": dest}


def cmd_delete(req):
    """Into the trash; from the trash (or with forever): gone."""
    a = account(req["acct"])
    folder = req.get("folder") or "INBOX"
    with a.lock:
        trash = folder_for(a, "trash")
        if req.get("forever") or not trash or folder == trash:
            m = a.select(folder, readonly=False)
            m.uid("STORE", uidset(req["uids"]), "+FLAGS.SILENT", "(\\Deleted)")
            if "UIDPLUS" in a.caps:
                m.uid("EXPUNGE", uidset(req["uids"]))
            else:
                m.expunge()
            drop_local(a.id, folder, req["uids"])
            return {"gone": True}
        move(a, folder, req["uids"], trash)
    drop_local(a.id, folder, req["uids"])
    mirrors[a.id].request(trash, 1)
    return {"to": trash}


# ── writing ──────────────────────────────────────────────────────────────────────────────────

def build(a, req):
    msg = EmailMessage()
    name = (req.get("fromName") or "").strip()
    msg["From"] = email.utils.formataddr((name, a.conf["email"] or a.conf["user"]))
    for h in ("to", "cc"):
        v = req.get(h) or []
        if isinstance(v, str):
            v = [x.strip() for x in v.split(",") if x.strip()]
        if v:
            msg[h.capitalize()] = ", ".join(v)
    msg["Subject"] = req.get("subject") or ""
    msg["Date"] = email.utils.formatdate(localtime=True)
    msg["Message-ID"] = email.utils.make_msgid(domain=(a.conf["email"] or "shade.local").split("@")[-1])
    if req.get("inReplyTo"):
        msg["In-Reply-To"] = req["inReplyTo"]
        msg["References"] = ((req.get("references") or "") + " " + req["inReplyTo"]).strip()
    msg["User-Agent"] = "shade organizer"
    msg.set_content(req.get("text") or "")
    if req.get("html"):
        msg.add_alternative(req["html"], subtype="html")
    for path in req.get("attachments") or []:
        path = os.path.expanduser(path)
        ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
        maintype, subtype = ctype.split("/", 1)
        with open(path, "rb") as f:
            msg.add_attachment(f.read(), maintype=maintype, subtype=subtype, filename=os.path.basename(path))
    return msg


def smtp_send(a, msg, rcpts):
    c = a.conf["smtp"]
    ctx = tls()
    if c["port"] == 465:
        s = smtplib.SMTP_SSL(c["host"], 465, timeout=60, context=ctx)
    else:
        s = smtplib.SMTP(c["host"], c["port"], timeout=60)
        s.ehlo()
        if s.has_extn("starttls"):
            s.starttls(context=ctx)
            s.ehlo()
    try:
        s.login(a.conf["user"], a.conf["password"])
        s.send_message(msg, to_addrs=rcpts)
    finally:
        try:
            s.quit()
        except Exception:
            pass


def append(a, role, msg, flags):
    folder = folder_for(a, role)
    if not folder:
        return None
    m = a.imap()
    typ, data = m.append(quote(folder), flags, imaplib.Time2Internaldate(time.time()), msg.as_bytes())
    a.selected = None
    mt = re.search(rb"APPENDUID \d+ (\d+)", data[0] or b"") if data and data[0] else None
    return int(mt.group(1)) if mt else None


def send_now(req):
    a = account(req["acct"])
    msg = build(a, req)
    vals = []
    for h in ("to", "cc", "bcc"):
        v = req.get(h) or []
        vals += [x for x in v.split(",")] if isinstance(v, str) else v
    rcpts = [ad for _, ad in email.utils.getaddresses(vals) if ad]
    if not rcpts:
        raise RuntimeError("nobody to send it to")
    smtp_send(a, msg, rcpts)
    remember_contacts([{"name": n, "addr": ad} for n, ad in email.utils.getaddresses(vals)])
    with a.lock:
        if not a.conf["gmail"]:                       # Gmail files sent mail itself
            try:
                append(a, "sent", msg, "(\\Seen)")
            except Exception:
                pass
        if req.get("replyTo"):                         # the message answered gets its flag
            try:
                r = req["replyTo"]
                a.select(r["folder"], readonly=False).uid("STORE", str(r["uid"]), "+FLAGS.SILENT", "(\\Answered)")
            except Exception:
                pass
        if req.get("draftUid"):
            try:
                d = folder_for(a, "drafts")
                m = a.select(d, readonly=False)
                m.uid("STORE", str(req["draftUid"]), "+FLAGS.SILENT", "(\\Deleted)")
                m.expunge()
            except Exception:
                pass
    return {"messageId": msg["Message-ID"]}


def cmd_send(req):
    return send_now(req)


def cmd_draft(req):
    a = account(req["acct"])
    msg = build(a, req)
    with a.lock:
        if req.get("draftUid"):
            try:
                d = folder_for(a, "drafts")
                m = a.select(d, readonly=False)
                m.uid("STORE", str(req["draftUid"]), "+FLAGS.SILENT", "(\\Deleted)")
                m.expunge()
            except Exception:
                pass
        uid = append(a, "drafts", msg, "(\\Draft \\Seen)")
    return {"draftUid": uid}


def read_outbox():
    try:
        with open(OUTBOX) as f:
            return json.load(f)
    except Exception:
        return []


def write_outbox(items):
    os.makedirs(DATA, exist_ok=True)
    with open(OUTBOX + ".tmp", "w") as f:
        json.dump(items, f)
    os.replace(OUTBOX + ".tmp", OUTBOX)


outbox_lock = threading.Lock()


def cmd_sendLater(req):
    """{at: ISO time, ...send fields}: sent by this helper when it's due (while the organizer runs,
    or the next time it starts)."""
    with outbox_lock:
        items = read_outbox()
        item = dict(req)
        item.pop("id", None)
        item.pop("cmd", None)
        item["key"] = hashlib.md5((item.get("at", "") + str(time.time())).encode()).hexdigest()[:10]
        items.append(item)
        write_outbox(items)
    return {"key": item["key"]}


def cmd_outbox(req):
    return [{k: v for k, v in i.items() if k in ("key", "at", "acct", "to", "subject")} for i in read_outbox()]


def cmd_cancelLater(req):
    with outbox_lock:
        items = [i for i in read_outbox() if i.get("key") != req["key"]]
        write_outbox(items)
    return True


def flush_outbox():
    while True:
        time.sleep(20)
        with outbox_lock:
            items = read_outbox()
            now = datetime.now().astimezone()
            due = [i for i in items if datetime.fromisoformat(i["at"]) <= now]
            if not due:
                continue
            left = [i for i in items if i not in due]
            write_outbox(left)
        for i in due:
            try:
                send_now(i)
                emit({"event": "sent", "data": {"subject": i.get("subject"), "to": i.get("to")}})
            except Exception as e:
                with outbox_lock:
                    write_outbox(read_outbox() + [dict(i, at=(datetime.now().astimezone()).isoformat(), error=str(e))])
                emit({"event": "error", "data": {"message": "a scheduled message wasn't sent: " + str(e)}})


def cmd_contacts(req):
    q = (req.get("q") or "").lower()
    try:
        with open(CONTACTS) as f:
            book = json.load(f)
    except Exception:
        book = {}
    hits = [{"addr": a, "name": e.get("name", ""), "n": e.get("n", 0)} for a, e in book.items()
            if q in a or q in (e.get("name") or "").lower()]
    hits.sort(key=lambda x: -x["n"])
    return hits[:8]


# ── new mail ─────────────────────────────────────────────────────────────────────────────────

def cmd_poll(req):
    """Every inbox brought in step: its unread count and the messages new since the last time."""
    counts, new = [], []
    for a in list(accounts.values()):
        mr = mirrors[a.id]
        try:
            new += [x for x in mr.request("INBOX", 0, wait=60) if not x["seen"]]
            unread = q("SELECT count(*) - coalesce(sum(seen), 0) FROM msgs WHERE acct = ? AND folder = 'INBOX'", (a.id,))[0][0]
            counts.append({"acct": a.id, "unread": unread, "error": ""})
        except Exception as e:
            counts.append({"acct": a.id, "unread": 0, "error": str(e)})
    return {"counts": counts, "new": new}


def cmd_accounts(req):
    if accounts_error:
        raise RuntimeError(accounts_error)
    return [{"id": a.id, "name": a.conf["name"], "email": a.conf["email"], "gmail": a.conf["gmail"]} for a in accounts.values()]


COMMANDS = {n[4:]: f for n, f in globals().items() if n.startswith("cmd_")}


RETRY = {"folders", "list", "read", "attachment", "flag", "poll"}
SIDE = {"avatar", "thumb"}               # slow lookups: on the side pool, never ahead of a click


def drop(acct_id):
    for a in accounts.values():
        if acct_id in (a.id, "*", None):
            a.conn = None


def handle(req):
    rid = req.get("id")
    try:
        f = COMMANDS.get(req.get("cmd"))
        if not f:
            raise RuntimeError(f"no command {req.get('cmd')}")
        try:
            data = f(req)
        except (imaplib.IMAP4.abort, OSError):
            # a connection that died while idle: once more on a fresh one, for what's safe to repeat
            if req.get("cmd") not in RETRY:
                raise
            drop(req.get("acct"))
            data = f(req)
        emit({"id": rid, "ok": True, "data": data})
        if req.get("_after"):
            req["_after"]()
    except imaplib.IMAP4.abort as e:
        drop(req.get("acct"))
        emit({"id": rid, "ok": False, "error": "the connection dropped; try again (" + str(e) + ")"})
    except Exception as e:
        msg = str(e)
        if isinstance(e, imaplib.IMAP4.error) and "AUTHENTICATIONFAILED" in msg.upper():
            msg = "the server didn't accept the password in ~/.herald/conf.yaml"
        emit({"id": rid, "ok": False, "error": msg or e.__class__.__name__})


def main():
    global accounts_error
    os.makedirs(CACHE, exist_ok=True)
    try:
        for c in load_accounts():
            accounts[c["id"]] = Account(c)
    except Exception as e:
        accounts_error = str(e)
    for a in accounts.values():
        mirrors[a.id] = Mirror(a)
    emit({"event": "ready", "data": {"accounts": len(accounts), "error": accounts_error}})
    threading.Thread(target=flush_outbox, daemon=True).start()
    pool = ThreadPoolExecutor(max_workers=6)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            continue
        if req.get("cmd") == "list":
            latest_list[0] = req.get("id")
        (side if req.get("cmd") in SIDE else pool).submit(handle, req)
    pool.shutdown(wait=False)


if __name__ == "__main__":
    main()
