"""Будує діаграми проєкту у форматі draw.io (.drawio) і рендерить PNG рушієм draw.io через headless Edge."""
import json
import math
import os
import shutil
import subprocess
import tempfile
from html import escape

HERE = os.path.dirname(os.path.abspath(__file__))
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

BLUE = ("#dae8fc", "#6c8ebf")
GREEN = ("#d5e8d4", "#82b366")
PURPLE = ("#e1d5e7", "#9673a6")
ORANGE = ("#ffe6cc", "#d79b00")
YELLOW = ("#fff2cc", "#d6b656")
RED = ("#f8cecc", "#b85450")
FONT = "fontFamily=Helvetica;"


class D:
    def __init__(self):
        self.cells = ['<mxCell id="0"/>', '<mxCell id="1" parent="0"/>']
        self.n = 1
        self.maxx = self.maxy = 0

    def _id(self, p):
        self.n += 1
        return f"{p}{self.n}"

    def vertex(self, label, x, y, w, h, style, parent="1"):
        i = self._id("v")
        self.cells.append(f'<mxCell id="{i}" value="{escape(label)}" style="{style}" vertex="1" parent="{parent}">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        if parent == "1":
            self.maxx, self.maxy = max(self.maxx, x + w), max(self.maxy, y + h)
        return i

    def lane(self, title, x, y, w, h, c):
        return self.vertex(title, x, y, w, h, f"swimlane;startSize=40;html=1;whiteSpace=wrap;fillColor={c[0]};"
                           f"strokeColor={c[1]};swimlaneFillColor=#ffffff;fontStyle=1;fontSize=16;{FONT}")

    def comp(self, label, x, y, w, h, c):
        return self.vertex(label, x, y, w, h, f"shape=module;jettyWidth=26;jettyHeight=11;whiteSpace=wrap;html=1;"
                           f"spacingLeft=16;fillColor={c[0]};strokeColor={c[1]};fontSize=14;{FONT}")

    def klass(self, title, stereo, methods, x, y, w, c):
        head = f"«{escape(stereo)}»<br>{escape(title)}"
        size = 52
        per = max(1, int((w - 14) / 7.0))
        hm = sum(max(1, math.ceil(len(s) / per)) for s in methods) * 19 + 12
        i = self._id("c")
        self.cells.append(
            f'<mxCell id="{i}" value="{escape(head)}" style="swimlane;fontStyle=1;align=center;verticalAlign=top;'
            f'childLayout=stackLayout;horizontal=1;startSize={size};horizontalStack=0;resizeParent=1;resizeParentMax=0;'
            f'resizeLast=0;collapsible=0;marginBottom=0;html=1;whiteSpace=wrap;fillColor={c[0]};strokeColor={c[1]};'
            f'swimlaneFillColor=#ffffff;fontSize=14;{FONT}" vertex="1" parent="1">'
            f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{size + hm}" as="geometry"/></mxCell>')
        self.vertex("<br>".join(escape(m) for m in methods), 0, size, w, hm,
                    "text;strokeColor=none;fillColor=none;align=left;verticalAlign=top;spacingLeft=8;spacingTop=2;"
                    f"overflow=hidden;rotatable=0;whiteSpace=wrap;html=1;fontSize=13;{FONT}", parent=i)
        self.maxx, self.maxy = max(self.maxx, x + w), max(self.maxy, y + size + hm)
        return i

    def edge(self, s, t, label="", ex=None, ey=None, nx=None, ny=None, pts=None, color="#000000", dash=False,
             off=None):
        st = ("edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;endArrow=block;endFill=1;strokeWidth=1.3;"
              f"strokeColor={color};fontSize=13;fontStyle=1;labelBackgroundColor=#ffffff;fontColor=#000000;{FONT}")
        if dash:
            st += "dashed=1;"
        for k, v in (("exitX", ex), ("exitY", ey), ("entryX", nx), ("entryY", ny)):
            if v is not None:
                st += f"{k}={v};"
        p = ('<Array as="points">' + "".join(f'<mxPoint x="{x}" y="{y}"/>' for x, y in pts) + "</Array>") if pts else ""
        o = f'<mxPoint x="{off[0]}" y="{off[1]}" as="offset"/>' if off else ""
        self.cells.append(f'<mxCell id="{self._id("e")}" value="{escape(label)}" style="{st}" edge="1" parent="1" '
                          f'source="{s}" target="{t}"><mxGeometry relative="1" as="geometry">{p}{o}</mxGeometry></mxCell>')

    def xml(self):
        return '<mxGraphModel grid="1" gridSize="10" page="0"><root>' + "".join(self.cells) + "</root></mxGraphModel>"


def states():
    d = D()
    st = lambda t, sub, x, y, c: d.vertex(
        f"{t}<br><span style='font-weight:normal;font-size:12px'>{sub}</span>", x, y, 190, 64,
        f"rounded=1;arcSize=40;whiteSpace=wrap;html=1;fontStyle=1;fontSize=15;fillColor={c[0]};strokeColor={c[1]};{FONT}")
    start = d.vertex("", 20, 87, 30, 30, "ellipse;html=1;fillColor=#000000;strokeColor=#000000;")
    sch = st("Scheduled", "очікує старту / cliff", 220, 70, BLUE)
    ves = st("Vesting", "лінійне розблокування", 560, 70, YELLOW)
    full = st("FullyVested", "усе розблоковано", 900, 70, ORANGE)
    rev = st("Revoked", "відкликано менеджером", 390, 300, RED)
    done = st("Completed", "усе забрано", 900, 300, GREEN)
    end = d.vertex("", 978, 470, 34, 34, "ellipse;html=1;shape=endState;fillColor=#000000;strokeColor=#000000;")
    d.edge(start, sch, "createSchedule()")
    d.edge(sch, ves, "t ≥ start + cliff")
    d.edge(ves, full, "t ≥ start + duration")
    d.edge(full, done, "release() залишку")
    d.edge(done, end)
    d.edge(ves, ves, "release()", 0.3, 0, 0.7, 0, pts=[(617, 30), (693, 30)])
    d.edge(sch, rev, "revoke()", 0.5, 1, 0, 0.5, pts=[(315, 332)])
    d.edge(ves, rev, "revoke()", 0.5, 1, 1, 0.5, pts=[(655, 332)])
    d.edge(rev, rev, "release() розблокованої частини", 0.3, 1, 0.7, 1, pts=[(447, 410), (523, 410)])
    return d


def contracts():
    d = D()
    users = d.vertex("Користувачі", 40, 95, 44, 80, "shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;"
                     f"html=1;fillColor=#ffffff;strokeColor=#000000;fontSize=14;fontStyle=1;{FONT}")
    d.vertex("адміністратор, менеджер,<br>зупинка, реєстратор,<br>отримувач", -10, 205, 150, 60,
             f"text;html=1;align=center;verticalAlign=top;fontSize=12;fontColor=#555555;{FONT}")
    d.lane("Клієнт (браузер)", 210, 20, 740, 200, BLUE)
    ui = d.comp("Вебінтерфейс<br>HTML + ethers.js<br><i>frontend/</i>", 240, 90, 230, 90, BLUE)
    mm = d.comp("MetaMask<br>підпис транзакцій", 690, 90, 230, 90, BLUE)
    d.lane("Мережа Sepolia", 20, 300, 1040, 450, PURPLE)
    vault = d.klass("VestingVault", "AccessControl, Pausable",
                    ["+createSchedule(...)", "+release(id)", "+revoke(id)", "+withdrawUnallocated()",
                     "+pause() / unpause()", "+getSchedules() / schedulesOf() / stateOf()"], 380, 360, 330, PURPLE)
    reg = d.klass("BeneficiaryRegistry", "AccessControl",
                  ["+register(account)", "+deactivate(account)", "+reactivate(account)", "+isActive(account): bool",
                   "+list()"], 60, 560, 300, PURPLE)
    tok = d.klass("VestToken", "ERC-20, OpenZeppelin",
                  ["+approve(spender, amount)", "+transferFrom(from, to, amount)", "+transfer(to, amount)",
                   "+balanceOf(account)"], 730, 560, 300, PURPLE)
    d.edge(users, ui, "дії в браузері", 1, 0.5, 0, 0.5, pts=[(150, 135)])
    d.edge(ui, mm, "eth_sendTransaction", 1, 0.5, 0, 0.5)
    d.edge(mm, vault, "підписані транзакції", 0.5, 1, 0.75, 0, pts=[(805, 260), (627, 260)], color=PURPLE[1])
    d.edge(vault, reg, "isActive()", 0, 0.5, 0.5, 0, pts=[(210, 449)], color=PURPLE[1])
    d.edge(vault, tok, "safeTransferFrom()<br>safeTransfer()", 1, 0.5, 0.5, 0, pts=[(880, 449)], color=PURPLE[1])
    return d


def crop(png, pad=24):
    from PIL import Image, ImageChops
    img = Image.open(png).convert("RGB")
    l, t, r, b = ImageChops.difference(img, Image.new("RGB", img.size, "white")).getbbox()
    img.crop((max(0, l - pad), max(0, t - pad), min(img.width, r + pad), min(img.height, b + pad))).save(png)


def render(name, title, d):
    model = d.xml()
    with open(os.path.join(HERE, f"{name}.drawio"), "w", encoding="utf-8") as f:
        f.write(f'<mxfile host="drawio"><diagram id="{name}" name="{title}">{model}</diagram></mxfile>')
    tmp = os.path.join(tempfile.gettempdir(), "drawio_render")
    os.makedirs(tmp, exist_ok=True)
    cfg = json.dumps({"xml": model, "toolbar": "", "nav": False, "lightbox": False, "border": 10})
    html = os.path.join(tmp, f"_{name}.html")
    with open(html, "w", encoding="utf-8") as f:
        f.write('<!doctype html><html><head><meta charset="utf-8"><style>body{margin:0;background:#fff}</style>'
                f'</head><body><div class="mxgraph" data-mxgraph="{escape(cfg, {chr(34): "&quot;"})}"></div>'
                '<script src="https://viewer.diagrams.net/js/viewer-static.min.js"></script></body></html>')
    png = os.path.join(tmp, f"{name}.png")
    subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2",
                    f"--window-size={int(d.maxx) + 140},{int(d.maxy) + 120}", "--virtual-time-budget=15000",
                    f"--screenshot={png}", "file:///" + html.replace("\\", "/")], check=True, capture_output=True)
    os.remove(html)
    crop(png)
    shutil.copy(png, os.path.join(HERE, f"{name}.png"))
    print("ok", name)


if __name__ == "__main__":
    render("states", "Діаграма станів графіка", states())
    render("contracts", "Схема взаємодії контрактів", contracts())
