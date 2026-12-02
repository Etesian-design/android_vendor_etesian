#!/usr/bin/env python3
"""Writes the setup wizard's Gestures page animation (Lottie JSON), the N9's swipes on a phone outline:
an app is open; a finger swipes in from the left edge and the app follows it down into its card on the home screen, where
it keeps running; a tap opens it again; a finger swipes down from the top and the app goes with it, closed; it opens again.
  gestures_lottie.py <out.json>"""
import json, sys

FPS, W, OP = 60, 412, 420
GREY, SCREEN, CARD, APP, BAR, FINGER = (.55, .55, .55), (.08, .08, .08), (.30, .30, .30), (.24, .61, .91), (.55, .78, .96), (1, 1, 1)
EASE = {"i": {"x": [.4], "y": [1]}, "o": {"x": [.6], "y": [0]}}

def anim(*keys):  # keys: (frame, value); a value is a number or a list
    if len(keys) == 1: return {"a": 0, "k": keys[0][1]}
    k = [dict(t=t, s=v if isinstance(v, list) else [v], **EASE) for t, v in keys]
    k[-1] = {"t": keys[-1][0], "s": k[-1]["s"]}
    return {"a": 1, "k": k}

def rect(w, h, r, fill=None, stroke=None, sw=0):
    it = [{"ty": "rc", "d": 1, "p": {"a": 0, "k": [0, 0]}, "s": {"a": 0, "k": [w, h]}, "r": {"a": 0, "k": r}}]
    return group(it, fill, stroke, sw)

def ellipse(d, fill=None, stroke=None, sw=0):
    return group([{"ty": "el", "d": 1, "p": {"a": 0, "k": [0, 0]}, "s": {"a": 0, "k": [d, d]}}], fill, stroke, sw)

def group(it, fill, stroke, sw, at=(0, 0)):
    if fill: it.append({"ty": "fl", "c": {"a": 0, "k": [*fill, 1]}, "o": {"a": 0, "k": 100}, "r": 1})
    if stroke: it.append({"ty": "st", "c": {"a": 0, "k": [*stroke, 1]}, "o": {"a": 0, "k": 100}, "w": {"a": 0, "k": sw}, "lc": 2, "lj": 2})
    it.append({"ty": "tr", "p": {"a": 0, "k": list(at)}, "a": {"a": 0, "k": [0, 0]}, "s": {"a": 0, "k": [100, 100]},
               "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}})
    return {"ty": "gr", "it": it}

layers = []
def layer(name, shapes, p, s=((0, [100, 100]),), o=((0, 100),)):
    layers.insert(0, {"ty": 4, "nm": name, "ind": len(layers) + 1, "ip": 0, "op": OP, "st": 0, "sr": 1, "ao": 0, "bm": 0,
                      "ks": {"o": anim(*o), "r": anim((0, 0)), "p": anim(*[(t, [*v, 0]) for t, v in p]),
                             "a": anim((0, [0, 0, 0])), "s": anim(*[(t, [*v, 100]) for t, v in s])}, "shapes": shapes})

C = W / 2                                   # the phone: a 200 x 370 outline, its screen 184 x 354
SW, SH = 184, 354
CARDS = [(160, 118), (252, 118), (160, 290), (252, 290)]   # home: open apps as cards, two columns
K = 76 / SW * 100                           # a card is the app at this scale
layer("Device", [rect(200, 370, 26, stroke=GREY, sw=4), rect(SW, SH, 18, fill=SCREEN)], [(0, (C, C))])
for i, (x, y) in enumerate(CARDS[1:]):
    layer(f"Card {i + 1}", [rect(SW, SH, 26, fill=CARD)], [(0, (x, y))], s=[(0, (K, K))])
# the app: full screen, into its card (swipe from the left), back (tap), down and away (swipe from the top), open again
app = [group([{"ty": "rc", "d": 1, "p": {"a": 0, "k": [0, -SH / 2 + 22]}, "s": {"a": 0, "k": [SW, 44]}, "r": {"a": 0, "k": 0}}], BAR, None, 0),
       rect(SW, SH, 18, fill=APP)]
layer("App", app,
      p=[(0, (C, C)), (50, (C, C)), (95, CARDS[0]), (175, CARDS[0]), (205, (C, C)), (225, (C, C)), (275, (C, C + 120)),
         (344, (C, C + 120)), (345, (C, C))],
      s=[(0, (100, 100)), (50, (100, 100)), (95, (K, K)), (175, (K, K)), (205, (100, 100)), (225, (100, 100)),
         (275, (70, 70)), (344, (70, 70)), (345, (100, 100))],
      o=[(0, 100), (225, 100), (275, 0), (345, 0), (375, 100)])
# the finger
layer("Finger", [ellipse(30, fill=FINGER, stroke=GREY, sw=2)],
      p=[(0, (110, C)), (50, (110, C)), (95, (236, C)), (164, (236, C)), (165, CARDS[0]), (214, CARDS[0]),
         (215, (C, 36)), (225, (C, 36)), (275, (C, 300))],
      o=[(0, 0), (40, 0), (50, 85), (95, 85), (105, 0), (165, 0), (172, 85), (180, 85), (190, 0), (215, 0), (222, 85),
         (275, 85), (285, 0)])
json.dump({"v": "5.7.4", "fr": FPS, "ip": 0, "op": OP, "w": W, "h": W, "nm": "Etesian gestures", "ddd": 0, "assets": [],
           "layers": layers}, open(sys.argv[1], "w"), separators=(",", ":"))
