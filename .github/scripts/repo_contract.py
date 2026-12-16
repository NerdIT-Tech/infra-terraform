#!/usr/bin/env python3
"""Read the repo files the guard scripts check, and return plain data.

The guards (check-oidc-trust-contract.py, check-required-checks.py,
check-terraform-paths.py) are rules over this model. None of them parses a
repo file itself, so a layout change is fixed here once.

Interface:

- workflow(path) and workflows(paths): a GitHub Actions workflow as
  {"path", "name", "on": {event: {...}}, "jobs": {id: Job}}. A Job is
  {"id", "name", "check_name", "environment", "uses"}. `on` always maps
  event names to dicts, and `branches`/`paths` (and their `-ignore`
  variants) are always lists.
- terraform(path): the HCL body of a .tf file, or of every .tf file in a
  directory: {"attrs": {name: value}, "blocks": [Block]}, where a Block is
  {"type", "labels", "attrs", "blocks"}. Literal values become Python
  values; any other expression becomes an Expr (a str subclass).
- module_config(source, module), config_defaults(source), and
  required_status_checks(source) answer the questions the guards ask of
  it. A source is a path for terraform() or a body it returned.
- filter_patterns(path): the Terraform-changed predicate, read by
  terraform_changed.py.

Every reader raises ParseError (a ValueError) when the file can't be read or
doesn't have the expected shape. A guard reports that and exits 2.

The parsers cover the YAML and HCL subsets this repo uses, with the stdlib
only, so the runner needs no PyYAML or HCL library. YAML: block mappings and
sequences, flow `[...]`/`{...}`, quoted and plain scalars, block scalars
(`|`, `>`), and comments; anchors, aliases, tags, and multiple documents
aren't modeled. HCL: attributes, blocks, strings (with `${...}`), heredocs,
lists, objects, and comments; any other expression is kept as raw text.
"""
import json
import pathlib
import re

import terraform_changed


class ParseError(ValueError):
    """A repo file can't be read, or doesn't have the shape a guard needs."""


class Expr(str):
    """An HCL expression that isn't a literal, kept as its source text."""


# --------------------------------------------------------------------------
# YAML subset
# --------------------------------------------------------------------------

def _yaml_strip_comment(s):
    """Drop a `#` comment that starts outside quotes after whitespace."""
    quote = None
    for i, c in enumerate(s):
        if quote:
            if c == quote:
                quote = None
        elif c in "\"'" and (i == 0 or s[i - 1] in " \t[{,:-"):
            quote = c
        elif c == "#" and (i == 0 or s[i - 1] in " \t"):
            return s[:i].rstrip()
    return s.rstrip()


def _yaml_split_key(s):
    """Split `key: rest` at the first `:` outside quotes; None if s isn't a key."""
    quote, depth = None, 0
    for i, c in enumerate(s):
        if quote:
            if c == quote:
                quote = None
        elif c in "\"'" and i == 0:
            quote = c
        elif c in "[{":
            depth += 1
        elif c in "]}":
            depth -= 1
        elif c == ":" and depth == 0 and (i + 1 == len(s) or s[i + 1] in " \t"):
            return _yaml_scalar(s[:i].strip()), s[i + 1:].strip()
    return None


def _yaml_scalar(s):
    s = s.strip()
    if s in ("", "~", "null", "Null", "NULL"):
        return None
    if len(s) >= 2 and s[0] == s[-1] == "'":
        return s[1:-1].replace("''", "'")
    if len(s) >= 2 and s[0] == s[-1] == '"':
        return _json_string(s)
    return s


def _json_string(s):
    """A double-quoted YAML or HCL string; their common escapes match JSON's."""
    try:
        return json.loads(s)
    except ValueError:
        raise ParseError(f"bad string literal {s!r}") from None


def _yaml_flow(s):
    """Parse a flow scalar, `[...]` sequence, or `{...}` mapping."""
    value, rest = _yaml_flow_value(s.strip(), 0)
    if s.strip()[rest:].strip():
        raise ParseError(f"trailing text after flow value: {s!r}")
    return value


def _yaml_flow_value(s, i, in_map=False):
    """Parse one flow value at s[i]; return (value, index after it)."""
    while i < len(s) and s[i] == " ":
        i += 1
    if i < len(s) and s[i] in "[{":
        close = "]" if s[i] == "[" else "}"
        out, i = ([] if close == "]" else {}), i + 1
        while True:
            while i < len(s) and s[i] in " ,":
                i += 1
            if i >= len(s):
                raise ParseError(f"unclosed flow collection: {s!r}")
            if s[i] == close:
                return out, i + 1
            if s[i] in "]}":
                raise ParseError(f"mismatched {s[i]!r} in {s!r}")
            if close == "]":
                item, i = _yaml_flow_value(s, i)
                out.append(item)
                continue
            key, i = _yaml_flow_value(s, i, in_map=True)
            while i < len(s) and s[i] == " ":
                i += 1
            value = None
            if i < len(s) and s[i] == ":":
                value, i = _yaml_flow_value(s, i + 1)
            out[key] = value
    if i < len(s) and s[i] in "\"'":
        q, j = s[i], i + 1
        while j < len(s):
            if s[j] == q and not (q == "'" and s[j + 1:j + 2] == "'"):
                break
            j += 2 if (q == "'" and s[j] == "'") or (q == '"' and s[j] == "\\") else 1
        return _yaml_scalar(s[i:j + 1]), j + 1
    j = i
    while j < len(s) and s[j] not in ",]}" and not (in_map and s[j] == ":" and s[j + 1:j + 2] in (" ", "")):
        j += 1
    return _yaml_scalar(s[i:j]), j


def _yaml_lines(text):
    """(indent, content, raw) for each line that isn't blank or a comment."""
    out = []
    for raw in text.splitlines():
        stripped = raw.strip()
        if raw.startswith("\t"):
            raise ParseError("tab indentation")
        if not stripped or stripped.startswith("#") or stripped in ("---", "..."):
            out.append((None, "", raw))
            continue
        out.append((len(raw) - len(raw.lstrip(" ")), _yaml_strip_comment(raw.strip()), raw))
    return out


class _Yaml:
    def __init__(self, text):
        self.all = _yaml_lines(text)
        self.i = 0

    def _skip_blank(self):
        while self.i < len(self.all) and self.all[self.i][0] is None:
            self.i += 1

    def peek(self):
        self._skip_blank()
        return self.all[self.i] if self.i < len(self.all) else None

    def node(self, indent):
        line = self.peek()
        if line is None or line[0] < indent:
            return None
        if line[1] == "-" or line[1].startswith("- "):
            return self.sequence(line[0])
        return self.mapping(line[0])

    def value(self, rest, indent, seq_ok_at_indent):
        """The value after `key:` or `- `, where the key sits at `indent`."""
        if rest[:1] in ("|", ">"):
            return self.block_scalar(indent, rest[0] == ">")
        if rest:
            if rest[0] in "[{":
                rest = self.flow_continuation(rest)
                return _yaml_flow(rest)
            return _yaml_scalar(rest)
        nxt = self.peek()
        if nxt is None:
            return None
        if nxt[0] > indent:
            return self.node(nxt[0])
        if seq_ok_at_indent and nxt[0] == indent and (nxt[1] == "-" or nxt[1].startswith("- ")):
            return self.sequence(indent)
        return None

    def flow_continuation(self, rest):
        """Join the lines of a flow collection that spans several lines."""
        while rest.count("[") + rest.count("{") > rest.count("]") + rest.count("}"):
            line = self.peek()
            if line is None:
                raise ParseError(f"unclosed flow collection: {rest!r}")
            rest += " " + line[1]
            self.i += 1
        return rest

    def block_scalar(self, indent, folded):
        lines = []
        while self.i < len(self.all):
            raw = self.all[self.i][2]
            # Judge comment-like lines by their own indentation: inside the
            # block they are content, after it they belong to the parent.
            if raw.strip() and len(raw) - len(raw.lstrip(" ")) <= indent:
                break
            lines.append(raw.strip())
            self.i += 1
        while lines and not lines[-1]:
            lines.pop()
        return (" " if folded else "\n").join(lines)

    def mapping(self, indent):
        out = {}
        while True:
            line = self.peek()
            if line is None or line[0] < indent:
                return out
            if line[0] > indent:
                raise ParseError(f"unexpected indentation: {line[2]!r}")
            if line[1] == "-" or line[1].startswith("- "):
                return out  # a sequence that is the value of the previous key
            kv = _yaml_split_key(line[1])
            if kv is None:
                raise ParseError(f"expected `key: value`: {line[2]!r}")
            self.i += 1
            out[kv[0]] = self.value(kv[1], indent, True)

    def sequence(self, indent):
        out = []
        while True:
            line = self.peek()
            if line is None or line[0] < indent:
                return out
            if line[0] > indent:
                raise ParseError(f"unexpected indentation: {line[2]!r}")
            if not (line[1] == "-" or line[1].startswith("- ")):
                return out
            rest = line[1][1:].lstrip(" ")
            if not rest:
                self.i += 1
                out.append(self.value("", indent, False))
                continue
            inner = indent + len(line[1]) - len(rest)
            if rest[0] not in "[{\"'" and _yaml_split_key(rest) is not None or rest.startswith("- "):
                # `- key: value` opens a mapping whose keys align with `key`.
                self.all[self.i] = (inner, rest, line[2])
                out.append(self.node(inner))
            else:
                self.i += 1
                out.append(self.value(rest, indent, False))


def parse_yaml(text):
    """Parse the YAML subset described in the module docstring."""
    p = _Yaml(text)
    doc = p.node(0)
    if p.peek() is not None:
        raise ParseError(f"unparsed line: {p.peek()[2]!r}")
    return doc


def _as_list(v):
    if v is None:
        return []
    return [str(x) for x in v] if isinstance(v, list) else [str(v)]


def parse_workflow(text, path=""):
    """Model one workflow's text; see the module docstring for the shape."""
    doc = parse_yaml(text)
    if not isinstance(doc, dict):
        raise ParseError(f"{path}: not a YAML mapping")
    on = doc.get("on")
    if isinstance(on, str):
        on = {on: {}}
    elif isinstance(on, list):
        on = {str(e): {} for e in on}
    elif not isinstance(on, dict):
        raise ParseError(f"{path}: no `on:` triggers")
    triggers = {}
    for event, cfg in on.items():
        cfg = dict(cfg) if isinstance(cfg, dict) else {}
        for key in ("branches", "branches-ignore", "paths", "paths-ignore", "tags", "types"):
            if key in cfg:
                cfg[key] = _as_list(cfg[key])
        triggers[str(event)] = cfg
    raw_jobs = doc.get("jobs")
    if not isinstance(raw_jobs, dict) or not raw_jobs:
        raise ParseError(f"{path}: no `jobs:`")
    jobs = {}
    for job_id, job in raw_jobs.items():
        job = job if isinstance(job, dict) else {}
        env = job.get("environment")
        if isinstance(env, dict):
            env = env.get("name")
        name = job.get("name")
        jobs[str(job_id)] = {
            "id": str(job_id),
            "name": name,
            # The check name GitHub reports for the job; a reusable-workflow
            # call reports "<this> / <called job>" instead (see check_names).
            "check_name": str(name) if name is not None else str(job_id),
            "environment": str(env) if env is not None else None,
            "uses": job.get("uses"),
        }
    return {"path": str(path), "name": doc.get("name"), "on": triggers, "jobs": jobs}


def workflow(path):
    """Read and model one workflow file."""
    return parse_workflow(_read(path), path)


def workflows(paths):
    """Model each workflow file, keyed by file name."""
    return {pathlib.Path(p).name: workflow(p) for p in paths}


# --------------------------------------------------------------------------
# HCL subset
# --------------------------------------------------------------------------

_IDENT = re.compile(r"[A-Za-z_][\w-]*")


def _skip_string(t, i):
    """Index after the string literal that opens at t[i] == '"'."""
    i += 1
    while i < len(t):
        c = t[i]
        if c == "\\":
            i += 2
            continue
        if c == '"':
            return i + 1
        if c in "$%" and t[i + 1:i + 2] == "{":
            i = _skip_brackets(t, i + 1)
            continue
        if c == "\n":
            break
        i += 1
    raise ParseError("unterminated string")


def _skip_heredoc(t, i):
    m = re.compile(r"<<-?([A-Za-z_]\w*)[ \t]*\n").match(t, i)
    end = re.compile(r"(?m)^[ \t]*" + re.escape(m.group(1)) + r"[ \t]*$").search(t, m.end())
    if not end:
        raise ParseError(f"unterminated heredoc {m.group(1)}")
    return end.end()


def _skip_comment(t, i):
    """Index after a comment at t[i], or i when there is none."""
    if t[i] == "#" or t.startswith("//", i):
        j = t.find("\n", i)
        return len(t) if j < 0 else j
    if t.startswith("/*", i):
        j = t.find("*/", i + 2)
        if j < 0:
            raise ParseError("unterminated comment")
        return j + 2
    return i


def _skip_brackets(t, i):
    """Index after the bracket group that opens at t[i]."""
    pairs = {"{": "}", "[": "]", "(": ")"}
    stack = [pairs[t[i]]]
    i += 1
    while i < len(t):
        c = t[i]
        j = _skip_comment(t, i)
        if j != i:
            i = j
        elif c == '"':
            i = _skip_string(t, i)
        elif t.startswith("<<", i) and re.match(r"<<-?[A-Za-z_]", t[i:i + 4]):
            i = _skip_heredoc(t, i)
        elif c in pairs:
            stack.append(pairs[c])
            i += 1
        elif c in ")]}":
            if c != stack.pop():
                raise ParseError(f"mismatched {c!r}")
            if not stack:
                return i + 1
            i += 1
        else:
            i += 1
    raise ParseError("unclosed bracket")


def _skip_space(t, i, newlines=True):
    ws = " \t\r\n" if newlines else " \t\r"
    while i < len(t):
        if t[i] in ws:
            i += 1
            continue
        j = _skip_comment(t, i)
        if j == i:
            break
        i = j
    return i


def _expr_end(t, i, stops="\n"):
    """Index where the expression starting at t[i] ends."""
    while i < len(t):
        c = t[i]
        j = _skip_comment(t, i)
        if j != i:
            if c != "/" or t[i + 1] != "*":
                return i  # a line comment ends the expression
            i = j
        elif c in stops or c in ")]}":
            return i
        elif c == '"':
            i = _skip_string(t, i)
        elif t.startswith("<<", i) and re.match(r"<<-?[A-Za-z_]", t[i:i + 4]):
            i = _skip_heredoc(t, i)
        elif c in "{[(":
            i = _skip_brackets(t, i)
        else:
            i += 1
    return i


def _hcl_value(src):
    """A literal HCL value as Python data, or Expr for anything else."""
    s = src.strip()
    if s == "null":
        return None
    if s in ("true", "false"):
        return s == "true"
    if re.fullmatch(r"-?\d+(\.\d+)?", s):
        return float(s) if "." in s else int(s)
    if s.startswith('"') and _skip_string(s, 0) == len(s):
        if "${" in s or "%{" in s:
            return Expr(s)
        return _json_string(s)
    if s.startswith("[") and _skip_brackets(s, 0) == len(s):
        if re.match(r"\[\s*for\s", s):
            return Expr(s)
        items, i = [], 1
        while True:
            i = _skip_space(s, i)
            if s[i] == "]":
                return items
            end = _expr_end(s, i, stops=",\n")
            if s[i:end].strip():
                items.append(_hcl_value(s[i:end]))
            i = end + 1 if s[end] in ",\n" else end
    if s.startswith("{") and _skip_brackets(s, 0) == len(s):
        if re.match(r"\{\s*for\s", s):
            return Expr(s)
        out, i = {}, 1
        while True:
            i = _skip_space(s, i)
            if s[i] == "}":
                return out
            if s[i] == ",":
                i += 1
                continue
            m = re.compile(r'"([^"]*)"|([A-Za-z_][\w-]*)').match(s, i)
            if not m:
                return Expr(s)
            k = re.compile(r"[ \t]*(=|:)").match(s, m.end())
            if not k:
                return Expr(s)
            end = _expr_end(s, k.end(), stops=",\n")
            out[m.group(1) if m.group(1) is not None else m.group(2)] = _hcl_value(s[k.end():end])
            i = end
    return Expr(s)


def parse_hcl(text):
    """Parse an HCL body into {"attrs": {...}, "blocks": [...]}."""
    try:
        return _hcl_body(text, 0, top=True)[0]
    except IndexError:
        raise ParseError("unexpected end of file") from None


def _hcl_body(t, i, top):
    attrs, blocks = {}, []
    while True:
        i = _skip_space(t, i)
        if i >= len(t):
            if top:
                return {"attrs": attrs, "blocks": blocks}, i
            raise ParseError("unclosed block")
        if t[i] == "}":
            if top:
                raise ParseError("unexpected '}'")
            return {"attrs": attrs, "blocks": blocks}, i + 1
        m = _IDENT.match(t, i)
        if not m:
            raise ParseError(f"expected an identifier at {t[i:i + 30]!r}")
        name, i = m.group(0), _skip_space(t, m.end(), newlines=False)
        if t[i] == "=" and t[i + 1:i + 2] != "=":
            end = _expr_end(t, i + 1)
            attrs[name] = _hcl_value(t[i + 1:end])
            i = end
            continue
        labels = []
        while t[i] != "{":
            if t[i] == '"':
                end = _skip_string(t, i)
                labels.append(t[i + 1:end - 1])
            else:
                lm = _IDENT.match(t, i)
                if not lm:
                    raise ParseError(f"expected a block label at {t[i:i + 30]!r}")
                labels.append(lm.group(0))
                end = lm.end()
            i = _skip_space(t, end, newlines=False)
        inner, i = _hcl_body(t, i + 1, top=False)
        blocks.append({"type": name, "labels": labels, **inner})


def terraform(path):
    """Parse a .tf file, or every .tf file in a directory, into one body."""
    p = pathlib.Path(path)
    files = sorted(p.glob("*.tf")) if p.is_dir() else [p]
    attrs, blocks = {}, []
    for f in files:
        try:
            body = parse_hcl(_read(f))
        except ParseError as e:
            raise ParseError(f"{f}: {e}") from None
        attrs.update(body["attrs"])
        blocks += body["blocks"]
    return {"attrs": attrs, "blocks": blocks}


def blocks(body, type_, *labels):
    """Top-level blocks of `type_` whose labels start with `labels`."""
    return [b for b in body["blocks"] if b["type"] == type_ and b["labels"][:len(labels)] == list(labels)]


def _locals(body):
    out = {}
    for b in blocks(body, "locals"):
        out.update(b["attrs"])
    return out


def _body(source):
    """A parsed HCL body, from a body or from a path for terraform()."""
    return source if isinstance(source, dict) else terraform(source)


def _where(source):
    return "the given body" if isinstance(source, dict) else str(source)


def module_config(source, module):
    """The `config` object of `module "<module>"`; ParseError if absent.

    source is a .tf file, a directory, or a body from terraform().
    """
    found = blocks(_body(source), "module", module)
    cfg = found[0]["attrs"].get("config") if found else None
    if not isinstance(cfg, dict):
        raise ParseError(f"{_where(source)}: "
                         f"no module {module!r} with an object `config`")
    return cfg


def config_defaults(source):
    """tf-iams' `local.config_defaults` object; ParseError if absent."""
    defaults = _locals(_body(source)).get("config_defaults")
    if not isinstance(defaults, dict) or not defaults:
        raise ParseError(f"{_where(source)}: "
                         "no object `config_defaults` in a locals block")
    return defaults


def required_status_checks(source):
    """{owner: [check names]} from every literal `required_status_checks` list.

    Searches every attribute and block at any depth, so the profile map can
    move or nest. The owner is the enclosing object key (the profile name in
    modules/github-repository/main.tf), or the enclosing block's type and
    labels. A list built by an expression isn't literal and is skipped.
    """
    out = {}

    def walk(obj, owner):
        if isinstance(obj, dict):
            for k, v in obj.items():
                if k == "required_status_checks" and isinstance(v, list):
                    out[owner] = [str(c) for c in v]
                else:
                    walk(v, k)

    def walk_body(body, owner):
        walk(body["attrs"], owner)
        for b in body["blocks"]:
            walk_body(b, " ".join([b["type"], *b["labels"]]))

    walk_body(_body(source), "")
    if not out:
        raise ParseError(f"{_where(source)}: "
                         "no literal `required_status_checks` list")
    return out


# --------------------------------------------------------------------------
# Filter
# --------------------------------------------------------------------------

def filter_patterns(path=terraform_changed.FILTER_FILE):
    """The Terraform-changed predicate's patterns, read by terraform_changed.py."""
    try:
        return terraform_changed.load_patterns(path)
    except (OSError, ValueError) as e:
        raise ParseError(str(e)) from None


def _read(path):
    try:
        return pathlib.Path(path).read_text()
    except OSError as e:
        raise ParseError(f"cannot read {path}: {e.strerror}") from None
