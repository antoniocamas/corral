# PRT-01 THROWAWAY remote helper: JSON lines over stdio, one request -> one reply.
import sys, os, json, base64
def op(r):
    o = r["op"]; p = r.get("path")
    if o == "stat":
        try:
            s = os.stat(p); return {"ok": 1, "size": s.st_size, "dir": os.path.isdir(p), "mtime": s.st_mtime}
        except OSError: return {"ok": 0}
    if o == "ls": return {"ok": 1, "names": os.listdir(p)}
    if o == "read": return {"ok": 1, "data": base64.b64encode(open(p, "rb").read()).decode()}
    if o == "write":
        open(p, "wb").write(base64.b64decode(r["data"])); return {"ok": 1}
    if o == "rm": os.remove(p); return {"ok": 1}
    if o == "walk":
        n = 0
        for _d, _ds, fs in os.walk(p): n += len(fs)
        return {"ok": 1, "files": n}
    return {"ok": 0}
for line in sys.stdin:
    try: out = op(json.loads(line))
    except Exception as e: out = {"ok": 0, "err": str(e)}
    sys.stdout.write(json.dumps(out) + "\n"); sys.stdout.flush()
