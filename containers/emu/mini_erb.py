#!/usr/bin/env python3
"""Minimal ERB renderer for Markov3 session emulation.

Handles the subset used by our OOD templates:
  <%= expr %>          — session.id, session.staged_root.join(...),
                         context.<field>, host, integer/string literals,
                         .to_i, .to_s, .blank?, ternary
  <% if/unless/elsif/else/end %> — with ruby->py expr translation
  <% arr.each do |x| %> blocks
Context fields come from a JSON dict (form values + session vars).
"""
import json, re, sys, uuid, os

class Render:
    def __init__(self, ctx):
        self.ctx = dict(ctx)
        self.ctx.setdefault("session", {})
        s = self.ctx["session"]
        s.setdefault("id", str(uuid.uuid4()))
        self.staged = s.get("staged_root", "")

    def _expr(self, e):
        e = e.strip()
        # session.staged_root.join("a", "#{context.x}.sh", ...)
        m = re.match(r'session\.staged_root\.join\((.*)\)\s*$', e)
        if m:
            parts = self._args(m.group(1))
            return os.path.join(self.staged, *map(str, parts))
        if e == "session.staged_root": return self.staged
        if e == "session.id": return self.ctx["session"]["id"]
        m = re.match(r'context\.(\w+)$', e)
        if m: return self.ctx.get(m.group(1), "")
        m = re.match(r'session\.user_context\[?(?::|\[)["\']?(\w+)["\']?\]??$', e)
        m = re.match(r'(\w+)$', e)
        if m and m.group(1) in self.ctx: return self.ctx[m.group(1)]
        # string literal
        m = re.match(r'^"(.*)"$', e)
        if m: return self._interp(m.group(1))
        m = re.match(r"^'(.*)'$", e)
        if m: return m.group(1)
        # .to_i / Integer()
        m = re.match(r'Integer\((\w+)\)\s*(==|!=|>=|<=|>|<)\s*(\d+)$', e)
        if m:
            v = int(str(self.ctx.get(m.group(1), "0")) or 0)
            return self._cmp(v, m.group(2), int(m.group(3)))
        m = re.match(r'(\w+)\.to_i\s*(==|!=|>=|<=|>|<)\s*(\d+)$', e)
        if m:
            v = int(str(self.ctx.get(m.group(1), "0")) or 0)
            return self._cmp(v, m.group(2), int(m.group(3)))
        m = re.match(r'(\w+)\.blank\?$', e)
        if m: return not str(self.ctx.get(m.group(1), "") or "").strip()
        if e.startswith("!"):
            return not self._truthy(self._expr(e[1:]))
        # ternary: cond ? a : b
        m = re.match(r'(.+?)\s*\?\s*(.+?)\s*:\s*(.+)$', e)
        if m:
            return self._expr(m.group(2) if self._truthy(self._expr(m.group(1))) else m.group(3))
        # comparisons: a == b / a != b (context or literals)
        m = re.match(r'(.+?)\s*(==|!=)\s*(.+)$', e)
        if m:
            l, r = self._expr(m.group(1)), self._expr(m.group(3))
            return (l == r) if m.group(2) == "==" else (l != r)
        # fallback: interpolate #{..} then try context key
        return self._interp(e) if "#{" in e else self.ctx.get(e, e)

    def _cmp(self, a, op, b):
        return {"==": a==b, "!=": a!=b, ">": a>b, "<": a<b, ">=": a>=b, "<=": a<=b}[op]

    def _truthy(self, v): return v not in ("", None, False, "false", 0)

    def _args(self, s):
        out, cur, q, i = [], "", None, 0
        while i < len(s):
            c = s[i]
            if q:
                if c == q: q = None
                else: cur += c
            elif c in "\"'": q = c
            elif c == ",": out.append(self._expr(cur)); cur = ""
            else: cur += c
            i += 1
        if cur.strip(): out.append(self._expr(cur))
        return out

    def _interp(self, s):
        return re.sub(r'#\{([^}]+)\}', lambda m: str(self._expr(m.group(1))), s)

    def render(self, src):
        lines = src.split("\n"); out = []
        # recursive block processor
        def proc(lo, hi, skip=False):
            i = lo
            while i <= hi:
                ln = lines[i]
                m = re.match(r'^(.*?)<%-?(=?)\s*(.*?)\s*-?%>(.*)$', ln)
                if not m:
                    if not skip: out.append(self._interp(ln))
                    i += 1; continue
                pre, eq, code, post = m.groups()
                if eq: code = "=" + code
                kw = code.split()[0] if code.split() else ""
                if code.startswith("if ") or code.startswith("unless "):
                    # find matching else/elsif/end by depth
                    depth, j, else_ln = 0, i+1, None
                    while j <= hi:
                        m2 = re.match(r'^(.*?)<%-?(=?)\s*(.*?)\s*-?%>(.*)$', lines[j])
                        if m2:
                            c2 = m2.group(3).strip()
                            if c2.startswith(("if ", "unless ")): depth += 1
                            elif c2 == "end":
                                if depth == 0: break
                                depth -= 1
                            elif c2.startswith(("else", "elsif ")) and depth == 0 and else_ln is None:
                                else_ln = j
                        j += 1
                    cond = code[3:] if code.startswith("if ") else code[7:]
                    take = self._truthy(self._expr(cond))
                    if code.startswith("unless "): take = not take
                    if not skip:
                        if pre.strip(): out.append(self._interp(pre))
                        if take: proc(i+1, (else_ln or j)-1)
                        elif else_ln is not None:
                            ec = lines[else_ln]
                            if re.search(r'<%-?\s*elsif\s+', ec):
                                # treat as nested if
                                ec2 = re.sub(r'<%-?\s*elsif\s+', '<% if ', ec, count=1)
                                lines[else_ln] = ec2
                                proc(else_ln, j-1)
                            else:
                                proc(else_ln+1, j-1)
                        if post.strip(): out.append(self._interp(post))
                    i = j + 1; continue
                if code == "end" or code.startswith(("else", "elsif")):
                    i += 1; continue
                if ".each do" in code:
                    mm = re.match(r'(.+?)\.each do \|(\w+)\|', code)
                    arr = self._expr(mm.group(1)) if mm else []
                    if isinstance(arr, str):
                        arr = json.loads(arr) if arr.startswith("[") else arr.split(",")
                    depth, j = 0, i+1
                    while j <= hi:
                        m2 = re.match(r'^(.*?)<%-?(=?)\s*(.*?)\s*-?%>(.*)$', lines[j])
                        if m2 and (m2.group(3).strip().startswith(("if ","unless ")) or ".each do" in m2.group(3)): depth += 1
                        if m2 and m2.group(3).strip() == "end":
                            if depth == 0: break
                            depth -= 1
                        j += 1
                    if not skip:
                        for item in arr:
                            self.ctx[mm.group(2)] = item
                            proc(i+1, j-1)
                    i = j + 1; continue
                # <%= expr %> emits; <% stmt %> (non-echo) emits nothing
                if code.startswith("="):
                    v = self._expr(code[1:])
                    if not skip: out.append(pre + str(v) + self._interp(post))
                else:
                    if not skip: out.append(pre + self._interp(post))
                i += 1
            return i
        proc(0, len(lines)-1)
        return "\n".join(out)

if __name__ == "__main__":
    ctx = json.load(open(sys.argv[1]))
    if len(sys.argv) > 3 and sys.argv[3]:
        ctx["session"] = dict(ctx.get("session", {}), staged_root=sys.argv[3])
    print(Render(ctx).render(open(sys.argv[2]).read()))
