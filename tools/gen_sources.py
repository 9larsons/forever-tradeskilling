#!/usr/bin/env python3
"""Builds ForeverTradeskilling/SourceDB.lua from AllTheThings' Forever ("Camelot") data.

AllTheThings (MIT licensed, https://github.com/ATTWoWAddon/AllTheThings) ships its data as generated Lua files of
constructor calls: h(-58,{g={ n(1234,{g={ i(5678,{cost=...,spellID=...}) }}) }}). This script PARSES that text (it
never executes it) and extracts, for every profession recipe:

  - the recipe item that teaches it (item -> spellID),
  - the skill it needs (learnedAt),
  - where it comes from: trainer, vendor (NPC, zone, cost), drop (NPCs, zones), world drop, quest, dungeon, object.

Usage:
  tools/fetch_att.sh <dir>                      # download db/Camelot/Categories/*.lua as text
  python3 -I tools/gen_sources.py <dir> > ForeverTradeskilling/SourceDB.lua
"""

import os
import re
import sys

GAME = 16001  # Forever 1.60.1 interface number, as ATT numbers patches (awp/rwp)

# ATT custom header IDs that say how something is had.
H_VENDORS = -58
H_ZONE_DROPS = -63
H_RARES = -46
H_COMMON_BOSS_DROPS = -19
H_WORLD_DROPS = -698
H_QUESTS = -30
H_HOLIDAYS = -36

CATEGORIES = ["Professions", "Craftables", "Zones", "Instances", "WorldDrops", "Holidays", "Character",
              "ExpansionFeatures", "PVP", "Promotions", "Secrets", "Unsorted"]

# --- tokenizer ---------------------------------------------------------------------------------------------------

TOKEN_RE = re.compile(r"""
    (?P<ws>\s+|--\[\[.*?\]\]|--[^\n]*)
  | (?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
  | (?P<longstr>\[\[.*?\]\])
  | (?P<num>0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<op>\.\.\.|\.\.|==|~=|<=|>=|[{}()\[\]=,;.:+\-*/%#<>^])
""", re.S | re.X)


def tokenize(text):
    pos, out = 0, []
    n = len(text)
    while pos < n:
        m = TOKEN_RE.match(text, pos)
        if not m:
            raise SyntaxError("bad char %r at %d" % (text[pos], pos))
        pos = m.end()
        kind = m.lastgroup
        if kind == "ws":
            continue
        val = m.group(kind)
        if kind == "str":
            val = bytes(val[1:-1], "utf-8").decode("unicode_escape", errors="replace")
        elif kind == "longstr":
            kind, val = "str", val[2:-2]
        elif kind == "num":
            val = int(val, 16) if val.startswith("0x") else (float(val) if ("." in val or "e" in val.lower()) else int(val))
        out.append((kind, val))
    return out


class Call:
    __slots__ = ("fn", "args")

    def __init__(self, fn, args):
        self.fn, self.args = fn, args


class Parser:
    def __init__(self, tokens):
        self.t, self.i = tokens, 0

    def peek(self, k=0):
        j = self.i + k
        return self.t[j] if j < len(self.t) else ("eof", None)

    def take(self, val=None):
        tok = self.peek()
        if val is not None and tok[1] != val:
            raise SyntaxError("expected %r got %r at token %d" % (val, tok, self.i))
        self.i += 1
        return tok

    def skip_function(self):
        # positioned after 'function'; skip params and body up to the matching 'end'
        depth = 1
        while depth:
            kind, val = self.take()
            if kind == "eof":
                raise SyntaxError("unterminated function")
            if kind == "name":
                if val in ("function", "if", "do"):
                    depth += 1
                elif val == "end":
                    depth -= 1
        return None

    def value(self):
        v = self.simple()
        while self.peek()[1] == "..":
            self.take()
            rhs = self.simple()
            v = (v if isinstance(v, str) else "") + (rhs if isinstance(rhs, str) else "")
        return v

    def simple(self):
        kind, val = self.peek()
        if kind == "op" and val == "-" and self.peek(1)[0] == "num":
            self.take()
            return -self.take()[1]
        if kind in ("str", "num"):
            self.take()
            return val
        if kind == "op" and val == "{":
            return self.table()
        if kind == "op" and val == "(":
            self.take()
            if self.peek()[1] == "function":
                # (function(t) ... return t end)( node ): keep the node
                self.take()
                self.skip_function()
                self.take(")")
                self.take("(")
                inner = self.value()
                while self.peek()[1] == ",":
                    self.take()
                    self.value()
                self.take(")")
                return inner
            inner = self.value()
            self.take(")")
            return inner
        if kind == "name":
            if val == "function":
                self.take()
                return self.skip_function()
            if val in ("true", "false", "nil"):
                self.take()
                return {"true": True, "false": False, "nil": None}[val]
            name = self.take()[1]
            while self.peek()[1] in (".", ":"):
                self.take()
                name += "." + self.take()[1]
            if self.peek()[1] == "(":
                self.take()
                args = []
                while self.peek()[1] != ")":
                    args.append(self.value())
                    if self.peek()[1] == ",":
                        self.take()
                self.take(")")
                return Call(name, args)
            return ("ref", name)
        raise SyntaxError("unexpected %r at token %d" % ((kind, val), self.i))

    def table(self):
        self.take("{")
        arr, fields = [], {}
        while self.peek()[1] != "}":
            k0, v0 = self.peek()
            if k0 == "op" and v0 == "[":
                self.take()
                key = self.value()
                self.take("]")
                self.take("=")
                fields[key] = self.value()
            elif k0 == "name" and self.peek(1)[1] == "=" and self.peek(2)[1] != "=":
                self.take()
                self.take("=")
                fields[v0] = self.value()
            else:
                arr.append(self.value())
            if self.peek()[1] in (",", ";"):
                self.take()
        self.take("}")
        if fields:
            if arr:
                fields["_arr"] = arr
            return fields
        return arr


def load_category(path):
    text = open(path, encoding="utf-8-sig").read()
    aliases = {}
    m = re.search(r"^local ([\w,]+)=([\w.,]+);", text, re.M)
    if m:
        for alias, target in zip(m.group(1).split(","), m.group(2).split(",")):
            aliases[alias] = target.split(".")[-1].replace("Create", "")
    start = re.search(r"categories\.(\w+)=", text)
    if not start:
        return None, None
    tokens = tokenize(text[start.end():])
    tree = Parser(tokens).value()
    return start.group(1), to_node(tree, aliases)


def to_node(v, aliases):
    """Turns Call trees into dict nodes: {"_k": kind, "_id": id, fields..., "g": [children]}."""
    if isinstance(v, Call):
        kind = aliases.get(v.fn, v.fn)
        args = v.args
        node = {"_k": kind}
        fields = None
        if args and isinstance(args[0], (int, float)):
            node["_id"] = args[0]
            rest = args[1:]
        else:
            rest = args
        for a in rest:
            if isinstance(a, dict):
                fields = a
            elif isinstance(a, list):
                node["g"] = to_node(a, aliases)
            elif isinstance(a, (int, float)) and "_id2" not in node:
                node["_id2"] = a  # e.g. s(sourceID, itemID, {...})
        for k, val in (fields or {}).items():
            node[k] = to_node(val, aliases) if k == "g" else val
        return node
    if isinstance(v, list):
        return [to_node(x, aliases) for x in v if x is not None]
    if isinstance(v, dict):
        return {k: to_node(x, aliases) for k, x in v.items()}
    return v


FAVOR = 3402  # currency ID of Merchant's Favor


# --- extraction --------------------------------------------------------------------------------------------------

def gone(node):
    u = node.get("u")
    if isinstance(u, int) and u in (1, 2):
        return True
    rwp, awp = node.get("rwp"), node.get("awp")
    if isinstance(rwp, (int, float)) and rwp <= GAME:
        return True
    if isinstance(awp, (int, float)) and awp > GAME:
        return True
    return False


def ints(v):
    if isinstance(v, list):
        return [x for x in v if isinstance(x, int)]
    if isinstance(v, int):
        return [v]
    return []


def packed_coords(node):
    """ATT packs a spot into one number: map ID * 10^10 + x% * 10^7 + y% * 100. Returns [(map, x, y)]."""
    out = []
    for c in ints(node.get("coords")):
        spot = (c // 10**10, c // 10**6 % 10**4 / 10, c % 10**6 / 100)
        if spot[0] and spot[1] <= 100 and spot[2] <= 100:
            out.append(spot)
    return out


def node_maps(node):
    maps = []
    coords = node.get("coords")
    if isinstance(coords, dict):
        maps += [k for k in coords if isinstance(k, int)]
    maps += [m for m, _, _ in packed_coords(node)]
    maps += ints(node.get("maps"))
    if isinstance(node.get("mapID"), int):
        maps.append(node["mapID"])
    return maps


def parse_cost(cost):
    """ATT cost: {{"g",copper}} or {{"i",itemID,count}}, {{"c",currencyID,count}}."""
    out = []
    if isinstance(cost, int):
        return [("g", cost, 1)]
    if isinstance(cost, list):
        for c in cost:
            if isinstance(c, list) and len(c) >= 2 and isinstance(c[0], str):
                out.append((c[0], c[1], c[2] if len(c) > 2 else 1))
    return out


def reputation(node, anc):
    """[factionID, reputation needed] of a thing, its own or that of what it's under. None when anyone may have it."""
    for n in [node] + anc[::-1]:
        rep = n.get("minReputation")
        if isinstance(rep, list) and len(rep) == 2:
            return rep if rep[1] > 0 else None
    return None


class Extract:
    def __init__(self):
        self.recipes = {}   # spellID -> dict
        self.item_spell = {}

    def rec(self, spell):
        r = self.recipes.get(spell)
        if not r:
            r = self.recipes[spell] = {"items": [], "skill": None, "prof": None, "w": [], "lvl": None}
        return r

    def add_source(self, spell, src):
        r = self.rec(spell)
        key = repr(sorted(src.items()))
        if key not in {repr(sorted(s.items())) for s in r["w"]}:
            r["w"].append(src)

    def walk(self, category, node, anc):
        if not isinstance(node, dict) or gone(node):
            return
        kind = node.get("_k")
        if kind == "Item" and isinstance(node.get("spellID"), int) and node.get("f") == 55:
            self.recipe_item(category, node, anc)
        elif kind == "Recipe" and isinstance(node.get("_id"), int):
            self.recipe_spell(category, node, anc)
        anc.append(node)
        for child in node.get("g") or []:
            self.walk(category, child, anc)
        anc.pop()

    def context(self, category, node, anc):
        """Where a thing under these ancestors comes from."""
        maps, npc, quest, obj, header, inst = [], None, None, None, None, None
        for a in reversed(anc):
            k = a.get("_k")
            if not maps:
                maps = node_maps(a)
            if k == "Map" and isinstance(a.get("_id"), int) and not maps:
                maps = [a["_id"]]
            if k == "NPC" and npc is None and isinstance(a.get("_id"), int) and a["_id"] > 0:
                npc = a
            if k == "Quest" and quest is None:
                quest = a
            if k == "Object" and obj is None:
                obj = a
            if k == "CustomHeader" and header is None:
                header = a.get("_id")
            if k == "Instance" and inst is None:
                inst = a
        zone = None
        for a in anc:
            if a.get("_k") == "Map" and isinstance(a.get("_id"), int):
                zone = a["_id"]  # deepest map
        return {"maps": maps or ([zone] if zone else []), "npc": npc, "quest": quest, "obj": obj,
                "header": header, "inst": inst, "zone": zone}

    def faction(self, *nodes):
        for n in nodes:
            if isinstance(n, dict) and n.get("r") in (1, 2):
                return n["r"]
        return None

    def recipe_item(self, category, node, anc):
        self.classify(category, node, anc, node["spellID"], node["_id"])

    def note(self, spell, item, node):
        r = self.rec(spell)
        if item and item not in r["items"]:
            r["items"].append(item)
            self.item_spell[item] = spell
        if isinstance(node.get("requireSkill"), int):
            r["prof"] = r["prof"] or node["requireSkill"]
        if isinstance(node.get("learnedAt"), int):
            r["skill"] = r["skill"] or node["learnedAt"]
        if isinstance(node.get("lvl"), int):
            r["lvl"] = r["lvl"] or node["lvl"]
        return r

    def classify(self, category, node, anc, spell, item):
        """A recipe (item or spell node) found somewhere other than the profession catalogues: where it's had."""
        self.note(spell, item, node)
        if category in ("Craftables", "Professions"):
            return  # catalogues, not sources
        ctx = self.context(category, node, anc)
        maps = node_maps(node) or ctx["maps"] or ([ctx["zone"]] if ctx["zone"] else [])
        fa = self.faction(node, ctx["npc"], ctx["quest"])
        cost = parse_cost(node.get("cost"))
        if ctx["quest"] is not None:
            src = {"k": "q", "q": ctx["quest"].get("_id")}
        elif ctx["npc"] is not None and (ctx["header"] == H_VENDORS or cost or node.get("isLimited")):
            src = {"k": "v", "n": [ctx["npc"]["_id"]]}
            gold = [c[1] for c in cost if c[0] == "g"]
            if gold:
                src["c"] = gold[0]
            for kind, thing, count in cost:
                if kind == "c" and thing == FAVOR:
                    src["f"] = count
                elif kind == "i":
                    src.setdefault("it", []).append([thing, count])
            if node.get("isLimited"):
                src["l"] = 1
            spots = packed_coords(ctx["npc"])
            if len(spots) == 1:
                src["xy"] = list(spots[0][1:])
        elif ints(node.get("crs")):
            src = {"k": "d", "n": ints(node.get("crs"))[:6]}
        elif ctx["obj"] is not None:
            src = {"k": "o", "o": ctx["obj"].get("_id")}
        elif category == "WorldDrops" or ctx["header"] == H_WORLD_DROPS:
            src = {"k": "w"}
        elif ctx["npc"] is not None:
            # A recipe without an item under an NPC who isn't a vendor is taught by that NPC.
            src = {"k": "d" if item else "t", "n": [ctx["npc"]["_id"]]}
        elif category == "Instances":
            src = {"k": "i"}
        elif ctx["header"] in (H_ZONE_DROPS, H_RARES, H_COMMON_BOSS_DROPS) or category == "Zones":
            src = {"k": "d"}
        elif category == "Holidays":
            src = {"k": "x", "h": "Holiday"}
        else:
            src = {"k": "x"}
        if category == "Instances" and src["k"] == "d":
            src["k"] = "i"
        if maps and src["k"] != "w":
            src["m"] = sorted(set(m for m in maps if isinstance(m, int)))[:6]
        if fa:
            src["fa"] = fa
        rep = reputation(node, anc)
        if rep:
            src["r"] = rep
        self.add_source(spell, src)

    def recipe_spell(self, category, node, anc):
        spell = node["_id"]
        item = node.get("itemID") if isinstance(node.get("itemID"), int) else None
        if category == "Professions":
            self.note(spell, item, node)["listed"] = True
            return
        self.classify(category, node, anc, spell, item)

    def finish(self):
        # Listed in the profession with no recipe item and no other source: a trainer teaches it.
        for spell, r in self.recipes.items():
            if r.get("listed") and not r["items"] and not r["w"]:
                r["w"].append({"k": "t"})


# --- output ------------------------------------------------------------------------------------------------------

def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(int(v)) if float(v).is_integer() else repr(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(v, list):
        return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ",".join("%s=%s" % (k, lua(x)) for k, x in v.items()) + "}"
    raise TypeError(v)


ORDER = {"t": 0, "v": 1, "q": 2, "i": 3, "d": 4, "o": 5, "w": 6, "x": 7}

HEADER = """-- Forever Tradeskilling :: SourceDB
-- GENERATED by tools/gen_sources.py from AllTheThings' Forever data (%s). Don't edit by hand.
-- Every profession recipe by spell ID: i = recipe items that teach it, s = skill needed, p = profession skill line,
-- w = where it's learned from. A source: k = t trainer | v vendor | q quest | i dungeon | d drop | o object |
-- w world drop | x other; n = NPC IDs, m = uiMap IDs, q = quest ID, o = object ID, c = cost in copper,
-- l = limited supply, fa = 1 Horde | 2 Alliance only, xy = the vendor's spot on the map, f = cost in Merchant's Favor,
-- it = {item ID, count} it also costs, r = {faction ID, reputation needed, counted from the start of Neutral}.
--
-- Derived from the AllTheThings add-on's data, used under its MIT License:
-- Copyright (c) 2026 AllTheThings WoW Addon
-- Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
-- documentation files (the "Software"), to deal in the Software without restriction, including without limitation
-- the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
-- to permit persons to whom the Software is furnished to do so, subject to the following conditions:
-- The above copyright notice and this permission notice shall be included in all copies or substantial portions of
-- the Software.
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO
-- THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
-- TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
-- SOFTWARE.

local _, ns = ...
ns.SourceDB = {
"""


def main():
    root = sys.argv[1]
    version = sys.argv[2] if len(sys.argv) > 2 else "unknown version"
    ex = Extract()
    for name in CATEGORIES:
        path = os.path.join(root, name + ".lua")
        if not os.path.exists(path):
            print("missing %s" % path, file=sys.stderr)
            continue
        cat, tree = load_category(path)
        if tree is None:
            continue
        ex.walk(cat, tree, [])
    ex.finish()

    out = [HEADER % version]
    kinds = {}
    for spell in sorted(ex.recipes):
        r = ex.recipes[spell]
        if not r["items"] and not r["w"]:
            continue
        entry = {}
        if r["items"]:
            entry["i"] = sorted(r["items"])
        if r["skill"]:
            entry["s"] = r["skill"]
        if r["prof"]:
            entry["p"] = r["prof"]
        if r["w"]:
            entry["w"] = sorted(r["w"], key=lambda s: ORDER.get(s["k"], 9))
            for s in r["w"]:
                kinds[s["k"]] = kinds.get(s["k"], 0) + 1
        out.append("[%d]=%s,\n" % (spell, lua(entry)))
    out.append("}\n")
    sys.stdout.write("".join(out))
    print("recipes: %d, sources by kind: %s" % (len(out) - 2, kinds), file=sys.stderr)


if __name__ == "__main__":
    main()
