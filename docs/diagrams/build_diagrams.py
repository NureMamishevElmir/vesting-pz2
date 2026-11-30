"""Будує діаграми проєкту у форматі draw.io (.drawio) і рендерить PNG рушієм draw.io через headless Edge."""
import json
import os
import subprocess
from html import escape

HERE = os.path.dirname(os.path.abspath(__file__))
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

STATE = ("rounded=1;whiteSpace=wrap;html=1;arcSize=30;fillColor={fill};strokeColor={stroke};"
         "fontSize=13;fontStyle=1;")
BOX = ("rounded=1;whiteSpace=wrap;html=1;arcSize=6;fillColor={fill};strokeColor={stroke};fontSize=12;"
       "align=center;verticalAlign=middle;")
ARROW = ("edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;endArrow=block;endFill=1;strokeColor=#555555;"
         "fontSize=11;labelBackgroundColor=#ffffff;")
CURVE = "curved=1;html=1;endArrow=block;endFill=1;strokeColor=#555555;fontSize=11;labelBackgroundColor=#ffffff;"


class Model:
    def __init__(self):
        self.cells = ['<mxCell id="0"/>', '<mxCell id="1" parent="0"/>']
        self.n = 1

    def node(self, label, x, y, w, h, style):
        self.n += 1
        nid = f"n{self.n}"
        self.cells.append(f'<mxCell id="{nid}" value="{escape(label)}" style="{style}" vertex="1" parent="1">'
                          f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
        return nid

    def edge(self, s, t, label="", style=ARROW, points=None, extra=""):
        self.n += 1
        pts = ""
        if points:
            pts = '<Array as="points">' + "".join(f'<mxPoint x="{x}" y="{y}"/>' for x, y in points) + "</Array>"
        self.cells.append(f'<mxCell id="e{self.n}" value="{escape(label)}" style="{style}{extra}" edge="1" '
                          f'parent="1" source="{s}" target="{t}"><mxGeometry relative="1" as="geometry">{pts}'
                          f'</mxGeometry></mxCell>')

    def xml(self):
        return '<mxGraphModel grid="1" gridSize="10" page="0"><root>' + "".join(self.cells) + "</root></mxGraphModel>"


def states():
    m = Model()
    blue = STATE.format(fill="#dae8fc", stroke="#6c8ebf")
    start = m.node("", -110, 152, 26, 26, "ellipse;fillColor=#333333;strokeColor=#333333;")
    sch = m.node("Scheduled<br><span style='font-weight:normal;font-size:11px'>очікує старту / cliff</span>",
                 130, 135, 170, 60, blue)
    ves = m.node("Vesting<br><span style='font-weight:normal;font-size:11px'>лінійне розблокування</span>",
                 400, 135, 170, 60, STATE.format(fill="#fff2cc", stroke="#d6b656"))
    full = m.node("FullyVested<br><span style='font-weight:normal;font-size:11px'>усе розблоковано</span>",
                  670, 135, 170, 60, STATE.format(fill="#ffe6cc", stroke="#d79b00"))
    done = m.node("Completed<br><span style='font-weight:normal;font-size:11px'>усе забрано</span>",
                  670, 300, 170, 60, STATE.format(fill="#d5e8d4", stroke="#82b366"))
    rev = m.node("Revoked<br><span style='font-weight:normal;font-size:11px'>відкликано менеджером</span>",
                 265, 300, 170, 60, STATE.format(fill="#f8cecc", stroke="#b85450"))
    end = m.node("", 742, 430, 26, 26, "ellipse;shape=doubleEllipse;fillColor=#333333;strokeColor=#333333;")

    m.edge(start, sch, "createSchedule()")
    m.edge(sch, ves, "t ≥ start + cliff")
    m.edge(ves, full, "t ≥ start + duration")
    m.edge(full, done, "release() залишку")
    m.edge(ves, ves, "release()", CURVE, points=[(455, 95), (515, 95)],
           extra="exitX=0.3;exitY=0;entryX=0.7;entryY=0;")
    m.edge(sch, rev, "revoke()", points=[(215, 330)], extra="exitX=0.5;exitY=1;entryX=0;entryY=0.5;")
    m.edge(ves, rev, "revoke()", points=[(485, 330)], extra="exitX=0.5;exitY=1;entryX=1;entryY=0.5;")
    m.edge(rev, rev, "release()<br>розблокованої частини", CURVE, points=[(320, 410), (380, 410)],
           extra="exitX=0.3;exitY=1;entryX=0.7;entryY=1;")
    m.edge(done, end)
    return m.xml()


def contracts():
    m = Model()
    role = BOX.format(fill="#f5f5f5", stroke="#666666")
    ui = m.node("<b>Вебінтерфейс</b><br>HTML + ethers.js<br><i>frontend/</i>", 300, 20, 220, 70,
                BOX.format(fill="#e1d5e7", stroke="#9673a6"))
    mm = m.node("<b>MetaMask</b><br>підпис транзакцій", 600, 25, 160, 60, BOX.format(fill="#fff2cc", stroke="#d6b656"))
    users = m.node("<b>Користувачі</b><br>адміністратор · менеджер<br>зупинка · реєстратор · отримувач",
                   20, 20, 220, 70, role)
    c = BOX.format(fill="#dae8fc", stroke="#6c8ebf")
    vault = m.node("<b>VestingVault</b><br>AccessControl, Pausable<hr>"
                   "createSchedule · release · revoke<br>withdrawUnallocated · pause / unpause<br>"
                   "getSchedules · schedulesOf · stateOf", 270, 180, 280, 120, c)
    reg = m.node("<b>BeneficiaryRegistry</b><br>AccessControl<hr>register · deactivate · reactivate<br>"
                 "isActive · list", 20, 360, 250, 95, c)
    tok = m.node("<b>VestToken (ERC-20)</b><br>OpenZeppelin ERC20<hr>approve · transferFrom<br>transfer · balanceOf",
                 550, 360, 250, 95, c)

    m.edge(users, ui, "дії в браузері")
    m.edge(ui, mm, "eth_sendTransaction")
    m.edge(mm, vault, "транзакції", points=[(680, 140), (410, 140)], extra="exitX=0.5;exitY=1;entryX=0.5;entryY=0;")
    m.edge(vault, reg, "IBeneficiaryRegistry.isActive()", points=[(145, 240)],
           extra="exitX=0;exitY=0.5;entryX=0.5;entryY=0;")
    m.edge(vault, tok, "IERC20.safeTransferFrom()<br>IERC20.safeTransfer()", points=[(675, 240)],
           extra="exitX=1;exitY=0.5;entryX=0.5;entryY=0;")
    return m.xml()


def crop(png, pad=24):
    from PIL import Image, ImageChops
    img = Image.open(png).convert("RGB")
    l, t, r, b = ImageChops.difference(img, Image.new("RGB", img.size, "white")).getbbox()
    img.crop((max(0, l - pad), max(0, t - pad), min(img.width, r + pad), min(img.height, b + pad))).save(png)


def render(name, title, model):
    with open(os.path.join(HERE, f"{name}.drawio"), "w", encoding="utf-8") as f:
        f.write(f'<mxfile host="drawio"><diagram id="{name}" name="{title}">{model}</diagram></mxfile>')
    cfg = json.dumps({"xml": model, "toolbar": "", "nav": False, "lightbox": False, "border": 10})
    html = os.path.join(HERE, f"_{name}.html")
    with open(html, "w", encoding="utf-8") as f:
        f.write('<!doctype html><html><head><meta charset="utf-8"><style>body{margin:0;background:#fff}</style>'
                f'</head><body><div class="mxgraph" data-mxgraph="{escape(cfg, {chr(34): "&quot;"})}"></div>'
                '<script src="https://viewer.diagrams.net/js/viewer-static.min.js"></script></body></html>')
    png = os.path.join(HERE, f"{name}.png")
    subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2",
                    "--window-size=1000,700", "--virtual-time-budget=15000", f"--screenshot={png}",
                    "file:///" + html.replace("\\", "/")], check=True, capture_output=True)
    os.remove(html)
    crop(png)
    print("ok", png)


if __name__ == "__main__":
    render("states", "Діаграма станів графіка", states())
    render("contracts", "Схема взаємодії контрактів", contracts())
