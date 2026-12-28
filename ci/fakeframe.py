#!/usr/bin/env python3
"""A pretend frame: answers over HTTP as the real one does, so that the app's tests and screenshots run on a Mac without a frame.

    python3 ci/fakeframe.py --port 8080

Python 3 alone (no package to install), one file and the pictures next to it (fakeframe/). It listens on 127.0.0.1 and keeps
everything in memory: a change is there until the program ends or a reset. The answers have the keys, the types, the nulls and the
left-out keys of the real server; the numbers nobody looks at (memory, frame times) are made up.

What a test can ask for. Each is an option of the command line and a key of POST /_test, a JSON object. Only this server knows that
path; it needs no header and no PIN and is answered whatever else is wrong. It answers with all of them as they are now, as GET /_test.

    {"reset": true}                            the first state again and the options of the command line; other keys apply after it
    --pin 1234         {"pin": "1234"}         a PIN is set (null: none)
    --delay 0.4        {"delay": 0.4}          every answer waits that many seconds; [0.1, 2] is a range
    --loss 0.1         {"loss": 0.1}           that share of the requests is dropped: closed without an answer, nothing done
    --silent 2         {"silent": 2}           the next n requests get no answer, nothing done
    --lose 1           {"lose": 1}             the next n changes are made and their answers dropped (true: one)
    --busy 3           {"busy": 3}             the next n heavy reads (pictures, lists) answer 503 with Retry-After
    --lose /show=1     {"lose": {"path": "/show", "times": 1}}   these three for one path only (busy: any path then). Without a path
                                               the app's next /state may eat what was meant for something else
    --gone 10          {"gone": 10}            nothing answers for that many seconds
    --starting 20      {"starting": 20}        the frame starts for that many seconds (true: until false): 503 for most reads and
                                               all changes; in the last third it takes commands and keeps them ("queued": true)
                       {"restart": true}       the frame starts again, for 1 s or that many seconds: every once= of /control is forgotten,
                                               cartridges get other ids, a note and media.move are gone, the screen is on
    --unknown-name     {"unknownName": true}   the frame does not know the name it was asked by: 421
    --can sharp,screen {"can": ["sharp"]}      server changes that not every frame has, each by its word; null (the first state): none,
                                               and no app.id and app.can in /state
                         sharp       /preview.png?w= over 270 (here 540 across at most) and the header X-EO2-Key
                         large       /thumb?f=webp&s=960 for a piece of type "image": 540 x 960, "pending" with the thumbnail the first time;
                                     for the others the thumbnail. With the PIN when one is set. Without it s=960 is not known and the usual 169 x 300 comes
                         coverrow    /cover?shape=row&k0=..k2=: up to three uprights side by side; without it the four keys are missing: 400
                         pack        /pictures.pack?v=&from=: a soft picture (64 px) of every piece in one answer; without it 404. A piece that
                                     is still being drawn and one that was uploaded are not in it. With the PIN when one is set; 304 for
                                     the ETag, which is its name
                         clips       /clips.json: which pieces and which cartridges have a moving preview, and the word "cartridge" in
                                     /arcade/cartridges; without it 404. With the PIN when one is set; 304 for the ETag
                         anyhost     numbers of private networks as Host
                         screen      /control?action=screen&on=1|0; without it on= is not read and the screen turns over
                         showfor     /show?seconds= (10 to 86400), for this one showing; without it not read
                         uploadonce  /upload?once=: a repeat gets the first answer, also after a restart; an upload that ends early is
                                     refused. Without it such a file is kept as if it were whole, and a repeat makes a second one, "-2"
    --pending-thumbs 5 {"pendingThumbs": 5}    every thumbnail is "being drawn" that many seconds from its first request (true: until
                                               false); without it that is so for one piece, the first 4 s
    --pack-speed 500   {"packSpeed": 500}      /pictures.pack gives that many bytes a second (0: all at once), also while one is on its way
    --pack-cut 3000    {"packCut": 3000}       the next answer of /pictures.pack ends after that many bytes, the connection with it; or
                                               {"after": 3000, "times": 2}. "Not built yet" is busy: {"path": "/pictures.pack", "times": 1}
    --pack-more 200    {"packMore": 200}       the pack has that many records more, of pieces that are not in the library: as many pictures
                                               as a real frame has, for the page of the wait
    --pack-stays       {"packStays": true}     the pack stays as it is at the next request for it, whatever changes: the real frame makes it anew
                                               some minutes after a change
    --max-upload-mb 1  {"maxUploadMB": 1}      an upload larger than that is refused with 413 (200)
    --build 30         {"build": 30}           a piece takes that many seconds to get ready (null: its own time)
    --fail-show TEXT   {"failShow": "TEXT"}    the next piece asked for by name fails with that text
    --interval 5       {"interval": 5}         the wall moves on after that many seconds (null: as it is set)
    --game             {"game": true}          a game hangs, in its second of three; or {"games", "done", "leftSeconds"}
    --note TEXT        {"note": "TEXT"}        a note hangs until it is taken down (null: none)
    --notice           {"notice": true}        a message of the frame itself hangs over the art (media.notice)
    --music            {"music": true}         music has taken the wall, until POST /nowplaying/dismiss
    --update 1.5.0     {"update": "1.5.0"}     that version waits to be installed (null: none)
    --no-cartridges    {"noCartridges": true}  the arcade holds none
    --empty            {"empty": true}         nothing is on the frame
    --paintings        {"paintings": true}     four real paintings hang and nothing else: for pictures to show to people
    --groups other     {"groups": "other"}     the Collection has six other groups, which no app can know by name (or "today")
    --seed 7           {"seed": 7}             the same seed: the same losses, waits and order of pieces

    GET /_test/log     the requests since the reset, oldest first: {"requests": [{"method", "path", "query", "status", "changed"}]};
                       status null: no answer; changed: something was asked to change and that was done, not only repeated

As the real one does it: the screen, a note taken down and music sent away change about half a second after the answer; /playlist makes no
media.move; the first /clip.json of the piece on the wall says "clip": null with "again": 8, the next one has it (a file elsewhere: 5; a
scene elsewhere has been filmed before: at once); box and mask come only with wall=1; a heart, Less or another gallery sends a piece
away that was hung by hand and is in no gallery on the wall (a heart and Less only while "can" is null: a newer server lets it hang).

Not like the real one: a picture is a WebP (the four in one of /cover a PNG), whatever f= says; a filter's or a note's preview shows the sample
picture, not the piece or the words asked for; the
file of a sample picture is the 540 x 960 WebP, that of the sample video its moving preview; there are no web pages, and no route the app
does not use (404).
"""
import argparse
import base64
import collections
import datetime
import gzip
import hashlib
import http.server
import json
import os
import random
import re
import socket
import socketserver
import struct
import sys
import threading
import time
import urllib.parse
import zlib

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fakeframe")
VERSION = "1.4.0"
LATER_S = 0.5           # the screen, a note taken down and music sent away: that long after the answer
ASK_S = 0.25            # how long a command waits for the player: media.move says "asked"
MOVE_KEPT_S = 30        # media.move stays that long after its end
HISTORY = 20            # how far Previous goes back
DAY0 = 1767225600       # the files' dates start here, one hour apart: the same t= in every run

# ---- the groups of the Collection -------------------------------------------------------------------------------------------------
# The one place that knows them: /collection.json, /library.json and /playlists read this table. A gallery that is
# in no list (one that was made while the server runs) goes where most of its pieces are, or to the first group.
GROUPS = {
    "today": [
        {"id": "pictures", "name": "Pictures", "short": "Pictures", "line": "To look at: still, or nearly still",
         "galleries": ["Favourites", "Quiet shores", "Night skies", "High country", "Shapes and colour"]},
        {"id": "living", "name": "Scenes", "short": "Scenes", "line": "To watch: it keeps moving",
         "galleries": ["Slow water", "Small worlds"]},
        {"id": "games", "name": "Games", "short": "Games", "line": "To watch play out: it ends", "galleries": ["Games after dinner"]},
        {"id": "clocks", "name": "Clocks", "short": "Clocks", "line": "To read: the time, the weather, notes, your home",
         "galleries": ["Hours"]}],
    # Six groups, another order, names and ids nobody has seen: one long name, one without "line", one without a gallery.
    "other": [
        {"id": "numerals", "name": "Numbers and hands", "short": "Numbers", "line": "What a glance is for", "galleries": ["Hours"]},
        {"id": "w-07", "name": "Everything that goes on moving for as long as somebody is in the room", "short": "Goes on moving",
         "line": "Slow, and never the same twice", "galleries": ["Slow water", "Small worlds"]},
        {"id": "empty_shelf", "name": "Empty shelf", "short": "Shelf", "line": "Nothing stands here yet", "galleries": []},
        {"id": "outdoors", "name": "Out of doors", "short": "Outdoors", "galleries": ["Quiet shores", "High country"]},
        {"id": "after8", "name": "After eight", "short": "After 8", "line": "For when the lamps are on",
         "galleries": ["Games after dinner", "Night skies"]},
        {"id": "Zz.misc", "name": "Odds & ends", "short": "Odds", "line": "The rest of it",
         "galleries": ["Favourites", "Shapes and colour"]}],
}

FACETS = [
    ("src", "Who", [("mine", "Mine"), ("pack", "Catalog"), ("frame", "The frame")], False),
    ("res", "Look", [("dots", "Dots"), ("full", "Full size")], False),
    ("subject", "Subject", [("nature", "Nature"), ("city", "City & retro"), ("abstract", "Abstract"), ("rooms", "Rooms"),
                            ("characters", "Characters")], False),
    ("origin", "Where", [("europe", "Europe"), ("americas", "Americas"), ("japan", "Japan")], True),
    ("era", "When", [("before1800", "Before 1800"), ("1800s", "1800s"), ("since1900", "Since 1900")], True),
    ("kind", "What", [("paintings", "Paintings"), ("prints", "Prints"), ("photos", "Photos"), ("posters", "Posters & signs"),
                      ("plates", "Plates & maps"), ("generative", "Generative")], True),
    ("plays", "Plays", [("part", "A part of the day"), ("holiday", "Holidays & dates"), ("weather", "Follows the weather")], False)]

# ---- the pieces -------------------------------------------------------------------------------------------------------------------
# (picture, album, file, type, title, what else). Every picture of these is drawn for this server. A credit that names a painter is on a
# stand-in, never on a painting.
DRAWN = {"credit": "Drawn for the tests", "licence": "CC0-1.0", "link": "https://example.org/pictures"}
STAND_IN = {"credit": "A stand-in, not the painting", "licence": "CC0-1.0", "link": "https://example.org/stand-ins"}
PIECES = [
    ("low-tide", "Quiet shores", "low-tide.jpg", "image", "Low tide, evening",
     {"credit": DRAWN, "tags": ["subject:nature", "kind:paintings"], "favourite": True}),
    ("harbour", "Quiet shores", "harbour.jpg", "image", "The harbour before rain",
     {"credit": dict(STAND_IN, artist="J. M. W. Turner", date="about 1840"),
      "tags": ["subject:nature", "kind:paintings", "origin:europe", "era:1800s"]}),
    ("lighthouse", "Quiet shores", "lighthouse.jpg", "image",
     "The long road to the lighthouse, seen from the dunes on the last warm day of the year",
     {"credit": DRAWN, "tags": ["subject:nature", "kind:posters"]}),
    ("cliffs", "Quiet shores", "cliffs.jpg", "image", "White cliffs at noon",
     {"credit": dict(STAND_IN, artist="Caspar David Friedrich", date="1818"),
      "tags": ["subject:nature", "kind:paintings", "origin:europe", "era:1800s"]}),
    ("two-moons", "Night skies", "two-moons.jpg", "image", "Two moons over the lake", {"credit": DRAWN, "tags": ["subject:nature"]}),
    ("comet", "Night skies", "comet.jpg", "image", "Comet above the pines",
     {"credit": DRAWN, "tags": ["subject:nature"], "when": {"parts": ["evening", "night"]}, "whenOff": True}),
    ("aurora", "Night skies", "northern-lights.mp4", "video", "Northern lights, first night",
     {"credit": DRAWN, "tags": ["subject:nature"], "clip": True}),
    ("trails", "Night skies", "star-trails.jpg", "image", "Star trails", {"tags": ["subject:nature"]}),      # no credit
    ("ridges", "High country", "blue-ridges.jpg", "image", "Blue ridges, morning mist",
     {"credit": dict(DRAWN, date="2024"), "tags": ["subject:nature", "kind:prints"], "alive": True}),
    ("canyon", "High country", "red-canyon.jpg", "image", "Red canyon",
     {"credit": dict(DRAWN, date="2024"), "tags": ["subject:nature", "kind:prints", "origin:americas"]}),
    ("orchard", "High country", "orchard.jpg", "image", "The orchard in October",
     {"credit": dict(DRAWN, date="2024"), "tags": ["subject:nature", "kind:paintings"], "less": True}),
    ("snow-line", "High country", "snow-line.jpg", "image", "Snow line",
     {"credit": dict(STAND_IN, artist="Katsushika Hokusai", date="about 1831"),
      "tags": ["subject:nature", "kind:prints", "origin:japan", "era:1800s"]}),
    ("foggy", "High country", "foggy-field.jpg", "image", "Foggy field", {"credit": DRAWN, "tags": ["subject:nature"], "hidden": True}),
    ("circles", "Shapes and colour", "circles.png", "image", "Circles on ochre", {"credit": DRAWN, "tags": ["subject:abstract"]}),
    ("paper", "Shapes and colour", "stacked-paper.png", "image", "Stacked paper", {"credit": DRAWN, "tags": ["subject:abstract"]}),
    ("turns", "Shapes and colour", "quarter-turns.png", "image", "Quarter turns",
     {"credit": DRAWN, "tags": ["subject:abstract", "kind:generative"]}),
    (None, "Shapes and colour", "torn-page.png", "image", "Torn page",
     {"tags": ["subject:abstract"], "error": "cannot identify image file 'torn-page.png'"}),
    ("rain", "Scenes", "window_rain.py#window_rain", "scene", "Rain on the window",
     {"tags": ["subject:city", "plays:weather"], "weather": True}),
    ("waves", "Scenes", "paper_waves.py#paper_waves", "scene", "Paper waves",
     {"tags": ["subject:nature"], "clip": True, "sceneHold": {"loops": 2}}),
    ("koi", "Scenes", "koi_pond.py#koi_pond", "scene", "Koi pond, from above", {"tags": ["subject:nature"], "clip": True}),
    ("lanterns", "Scenes", "lantern_river.py#lantern_river", "scene", "Lantern river", {"tags": ["subject:nature"], "clip": True}),
    ("boats", "Scenes", "small_worlds.py#paper_boats", "scene", "Paper boats",
     {"tags": ["subject:nature"], "dots": (54, 96), "loop": True, "clip": True}),
    ("globe", "Scenes", "small_worlds.py#snow_globe", "scene", "Snow globe",
     {"tags": ["subject:rooms", "plays:holiday"], "dots": (48, 80), "clip": True, "when": {"dates": ["12-01..02-28"]},
      "whenOff": True}),
    ("koi", "Scenes", "koi_pond.py#koi_dots", "scene", "Koi pond, in dots",             # (two that lists show under another piece)
     {"tags": ["subject:nature"], "dots": (54, 96), "twinOf": "local:Scenes/koi_pond.py#koi_pond"}),
    ("clock", "Scenes", "slow_clock.py#slow_clock_small", "scene", "Slow clock, small", {"layoutOf": "local:Scenes/slow_clock.py#slow_clock"}),
    ("cabinet", "Scenes", "corner_arcade.py#corner_arcade", "scene", "The cabinet in the corner",
     {"tags": ["subject:city"], "games": True, "arcade": True, "hold": {"games": 1}}),
    ("marbles", "Scenes", "marble_run.py#marble_run", "scene", "Marble run",
     {"tags": ["subject:rooms"], "games": True, "clip": True, "sceneHold": {"games": 1}}),
    ("clock", "Scenes", "slow_clock.py#slow_clock", "scene", "Slow clock", {}),
    ("weather", "Web", "weather_board.web.json", "web", "Weather board", {"tags": ["plays:weather"], "pending": True}),
    (None, "Uploads", "new_scene.py#new_scene", "scene", "New scene", {"error": "needs your OK", "needsConfirm": True}),
]
CLIP_MS = 2400

# In the place of the four of one folder, with "paintings". The pictures are CC0 from the Art Institute of Chicago, cut to 9:16.
CHICAGO = "Art Institute of Chicago"


def painting(pic, title, artist, date, number):
    return "painting-" + pic, title, {"artist": artist, "date": date, "credit": CHICAGO, "licence": "Public domain (CC0)",
                                      "link": "https://www.artic.edu/artworks/%d" % number}


PAINTINGS_IN = "Quiet shores"
PAINTINGS = [painting("shower", "Sudden Shower over Shin-\u014chashi Bridge", "Utagawa Hiroshige", "1857", 26545),
             painting("moonlight", "Moonlight, \u00d6rebro", "Gustaf Fj\u00e6stad", "1897", 265481),
             painting("furukawa", "Furukawa River, Hiroo", "Utagawa Hiroshige", "1856", 34029),
             painting("drum-bridge", "Drum Bridge and Yuhi Hill at Meguro", "Utagawa Hiroshige", "1857", 26615)]

# The galleries that are more than a folder: the frame's own, and one somebody made. Favourites comes by itself, with the first heart.
GALLERIES = [
    ("Slow water", {"include": ["local:Scenes/window_rain.py#*", "local:Scenes/paper_waves.py#*", "local:Scenes/koi_pond.py#*",
                                "local:Scenes/lantern_river.py#*"], "builtin": True}),
    ("Small worlds", {"include": ["local:Scenes/small_worlds.py#*"], "builtin": True, "pixelMode": True}),
    ("Games after dinner", {"include": ["local:Scenes/corner_arcade.py#*", "local:Scenes/marble_run.py#*"], "builtin": True}),
    ("Hours", {"include": ["local:Scenes/slow_clock.py#*", "local:Web/weather_board.web.json"], "builtin": True}),
    ("Night skies", {"include": ["Night skies"], "intervalMinutes": 30, "share": 20, "atMostEvery": 2, "look": "evening",
                     "cover": "local:Night skies/comet.jpg"}),
]
FIRST_WALL = ["Quiet shores", "Night skies", "Slow water", "Games after dinner"]
FIRST_PIECE = "local:Quiet shores/low-tide.jpg"
STORAGE_FOLDERS = ("scenes", "web")         # folders of code: their pieces are shown in the galleries, not as a folder

SYSTEMS = {"pocket": "Pocket handheld", "colour": "Colour handheld", "wide": "Wide handheld", "living": "Living-room console",
           "sixteen": "Sixteen-bit console"}
CARTRIDGES = [                              # invented, all of them; "clip": whose moving picture stands for it
    {"title": "Moss Runner", "system": "pocket", "state": "plays", "how": "bot", "clip": "marbles"},
    {"title": "Kite Season", "system": "colour", "state": "plays", "how": "demo", "clip": "boats"},
    {"title": "Cloud Postman and the Seventeen Letters of Winter", "system": "wide", "state": "nocore"},
    {"title": "The Copper Well", "system": "living", "state": "plays", "how": "bot", "clip": "lanterns"},
    {"title": "Harbor Nine", "system": "sixteen", "state": "fault"}]

# ---- the frame's lists: words and ids as the real server sends them ----------------------------------------------------------------
ORDERS = [
    ("shuffle", "Shuffle", "Every piece once a round, in a new order each round. More of this (♡) comes up twice as often, Less of "
     "this half as often.", True),
    ("weighted", "New and favourites first", "Like Shuffle, but new pieces, rarely shown ones and your favourites come up sooner. "
     "More of this (♡) comes up twice as often, Less of this half as often.", True),
    ("mix", "Mix folders", "Takes turns between folders and integrations, so one big folder does not drown the rest. Inside a "
     "folder, More of this (♡) comes up twice as often, Less of this half as often.", True),
    ("off", "In order", "Folder by folder, the same every round. More of this (♡) and Less of this do not change it.", True),
    ("shares", "By share", "Takes turns between the galleries that hang, each by its share of the time. Inside a gallery, More of "
     "this (♡) comes up twice as often, Less of this half as often.", False)]
ORDERS = [dict(zip(("id", "name", "help", "gallery"), o)) for o in ORDERS]
MODES = ["off", "shuffle", "weighted", "mix", "shares"]

FAMILIES = [
    ("original", "Original", "No filter: the picture as it is."),
    ("pixel", "Pixel", "LED dots and the screens of old handhelds, terminals and TVs."),
    ("light", "Light", "Light on the picture: a gallery's picture light, a warm evening."),
    ("film", "Film", "The colours and grain of film stocks."),
    ("print", "Print", "Inks on paper: toned prints, duotones, halftone screens."),
    ("mat", "Mat", "A passe-partout around the picture, as if it were framed.")]
PIXEL_FILTERS = [                           # id, name, group, words, milliseconds a frame
    ("led", "LED dots", "LED", "Round LED dots with a soft glow: the frame's own look.", 7.1),
    ("clean", "Clean squares", "LED", "Square pixels edge to edge: no gap, no glow.", 7.1),
    ("neon", "Neon", "LED", "Small bright dots in a strong halo, colours pushed.", 8.3),
    ("vfd", "Vacuum fluorescent", "LED", "Cyan phosphor segments glowing on black, like a VFD clock.", 8.2),
    ("lcd", "LCD grid", "LCD", "Square pixels with thin dark grid lines, like a modern handheld's LCD filter.", 7.1),
    ("handheld_green", "Green handheld screen", "LCD", "Four shades of pea green, dithered, light grid lines and a slow LCD's ghosting.", 8.3),
    ("handheld_grey", "Grey handheld screen", "LCD", "A sharper screen's grey-olive four shades, dithered, lighter ghosting.", 8.5),
    ("handheld_glow", "Lit handheld screen", "LCD", "A backlit screen's glowing teal-green four shades, undithered.", 8.3),
    ("handheld_colour", "Colour handheld screen", "LCD", "Like an unlit colour screen (lighter, softer colours), grid.", 8.7),
    ("handheld_wide", "Wide handheld screen", "LCD", "Washed LCD colours with visible RGB sub-pixel stripes and a grid.", 8.4),
    ("crt", "CRT scanlines", "CRT", "Each row a bright beam with a dark scanline under it.", 8.3),
    ("grille", "CRT aperture grille", "CRT", "Scanlines through R|G|B phosphor stripes.", 8.2),
    ("slotmask", "CRT slot mask", "CRT", "Staggered R|G|B phosphor slots and soft scanlines: a TV set.", 8.2),
    ("amber", "Amber monochrome", "CRT", "Amber phosphor terminal: brightness only, scanlines, afterglow.", 8.2),
    ("green", "Green monochrome", "CRT", "P1 green phosphor terminal: brightness only, scanlines, afterglow.", 8.3),
    ("paper", "E-ink paper", "Paper", "16 greys printed on warm paper, with e-ink's faint ghosting.", 8.2),
    ("fantasy", "Fantasy console", "Paper", "A fantasy console's sixteen colours, ordered dithering, a fine grid.", 9.1),
    ("custom", "Custom", "Custom", "Every parameter yours: starts from the mode you were in.", None)]
MAT_NOTE = ("Live pieces keep their size: the mat covers their edges (narrower round clocks and faces that keep a margin).")
OTHER_FILTERS = [                           # id, name, family, words, cost, the parts it is made of
    ("gallery", "Gallery light", "light", "A warm picture light: the middle lit, the edges falling softly into shade, like a painting "
     "on a museum wall.", "light", ["colour", "light"]),
    ("evening", "Evening", "light", "Warm and quiet for the night: less blue, softer contrast, a little dimmer.", "colour", ["colour"]),
    ("film_warm", "Warm colour", "film", "A portrait film: warm skin, gentle contrast, lifted shadows and a fine grain.", "still",
     ["colour", "grain"]),
    ("film_cool", "Cool colour", "film", "A slide film's cooler cast: green-cyan shadows, crisp highlights and a fine grain.", "still",
     ["colour", "grain"]),
    ("film_bw", "Black & white", "film", "A classic black-and-white film: deep blacks, bright whites and a visible grain.", "still",
     ["colour", "grain"]),
    ("garden", "Garden", "print", "A tritone in sage and petal pink, the shadows in a deep garden green.", "colour", ["colour"]),
    ("sepia", "Sepia", "print", "A toned silver print: warm browns on cream.", "colour", ["colour"]),
    ("cyanotype", "Cyanotype", "print", "A sun print: Prussian blue on white paper.", "colour", ["colour"]),
    ("riso", "Risograph", "print", "Two inks through halftone screens slightly off register: blue for the darks, fluorescent pink "
     "for the warm colours.", "still", ["screen"]),
    ("newsprint", "Newsprint", "print", "Black ink in a coarse halftone screen on newsprint.", "still", ["screen"]),
    ("mat_linen", "Linen", "mat", "A linen passe-partout with a cream bevel.", "mat", ["mat"]),
    ("mat_white", "White", "mat", "A bright white mat, the classic.", "mat", ["mat"]),
    ("mat_black", "Black", "mat", "A black mat with a white core: the picture glows inside it.", "mat", ["mat"]),
    ("mat_sage", "Sage", "mat", "A sage-green mat from the Garden palette, with a cream bevel.", "mat", ["mat"])]
# What a filter keeps on each kind of piece, and the words for it
TAKES = {"photo": ("colour", "light", "mat", "grain", "screen"), "grid": ("colour",), "livehd": ("colour", "light", "mat"),
         "video": ("colour", "light", "mat")}
KIND_WORDS = {"photo": "this picture", "grid": "dot scenes", "livehd": "this live piece", "video": "this video"}
LOOK = {"gap": 0.2, "shape": "round", "glow": 0.25, "bloom": True, "antialias": True, "gamma": 1.0, "contrast": 1.0,
        "saturation": 1.0, "brightness": 0.0, "background": "#000000", "mask": "none", "maskStrength": 0.5, "matrix": "none",
        "tint": "none", "palette": "none", "dither": False, "ghost": 0.0}
DENSITIES = [27, 36, 45, 54, 72, 90, 108]
PIXEL_OPTIONS = {"shapes": ["round", "square", "scanline"], "masks": ["none", "stripes", "grille", "slot"],
                 "palettes": [{"id": "handheld_green", "name": "Handheld green", "kind": "luma",
                               "colors": ["#081810", "#396139", "#84a563", "#c6de8c"]},
                              {"id": "grey4", "name": "4 greys", "kind": "luma",
                               "colors": ["#000000", "#555555", "#aaaaaa", "#ffffff"]}],
                 "matrices": [{"id": "sepia", "name": "Sepia"}, {"id": "grey", "name": "Grey (Rec. 601)"}]}

NOTE_STYLES = [
    ("led", "LED letters", "The frame's own LED letters over the art.", "#ffffff"),
    ("typewriter", "Typewriter", "A typed sheet of paper with a date line and uneven ink.", "#2b2622"),
    ("marquee", "Ticker", "An LED ticker board; the words scroll across it.", "#ffb030"),
    ("chalkboard", "Chalkboard", "Chalk capitals on a green slate in a wooden frame.", "#f2efe4"),
    ("neon", "Neon sign", "Glowing neon tubes on a dark brick wall.", "#ff4fa3"),
    ("postit", "Post-it", "A yellow note stuck askew on the wall, in ballpoint.", "#1d3a8a"),
    ("headline", "Headline", "The front page: the note as the newspaper's headline.", "#151310")]
NOTE_EFFECTS = [
    ("none", "None", "The note appears."), ("type", "Typing", "Typed in, a letter at a time."), ("fade", "Fade", "Fades in."),
    ("slide", "Slide", "Slides in from the right."),
    ("blink", "Blink", "One word blinks: the word in *asterisks*, else the last one."),
    ("sweep", "Sweep", "A highlight sweeps across the words every few seconds.")]
DAY_PARTS = [("morning", "Morning", "06:00", "09:00", "Hours", ""), ("day", "Day", "09:00", "18:00", "Quiet shores", ""),
             ("evening", "Evening", "18:00", "22:00", "Night skies", ""), ("night", "Night", "22:00", "06:00", "", "off")]
WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
SEASONS = {12: "winter", 1: "winter", 2: "winter", 3: "spring", 4: "spring", 5: "spring", 6: "summer", 7: "summer", 8: "summer",
           9: "autumn", 10: "autumn", 11: "autumn"}
OCCASIONS = [                               # id, name, groups, days before, days after
    ("halloween", "Halloween", ["international", "us"], 7, 0), ("thanksgiving-us", "Thanksgiving", ["us"], 6, 3),
    ("christmas", "Christmas", ["christian", "us"], 24, 1), ("new-year", "New Year", ["international", "us"], 1, 0),
    ("valentines", "Valentine's Day", ["international", "us"], 3, 0), ("easter", "Easter", ["christian", "us"], 7, 0),
    ("independence-us", "Fourth of July", ["us"], 2, 0)]
OCCASION_GROUPS = [("international", "International"), ("christian", "Christian"), ("us", "United States")]

# ---- who may ask for what ----------------------------------------------------------------------------------------------------------
CHANGING_GETS = ("/control", "/show", "/pixel/clear")
PROTECTED_GETS = ("/file", "/screen.png", "/preview.png", "/preview.gif", "/clip.webp", "/filter/preview.webp", "/library.json",
                  "/pictures.pack", "/clips.json", "/log.json", "/when", "/occasions", "/wall.json", "/arcade/cartridges", "/arcade/play", "/settings.json", "/config",
                  "/setup/profile.json")
HEAVY_GETS = ("/thumb", "/pictures.pack", "/cover", "/preview.png", "/preview.gif", "/clip.json", "/clip.webp", "/screen.png",
              "/filter/preview.webp", "/scene.gif", "/pixel/swatch.png", "/pixel/text.png", "/notes/preview.webp", "/collection.json", "/library.json",
              "/scenes.json", "/arcade/cartridges", "/packs/preview", "/sources/preview", "/moments/still.jpg", "/admin/wipe")
STARTING_OK = ("/state", "/health", "/", "/index.html", "/log.json", "/login", "/logout", "/config", "/settings.json", "/welcome.json")
CSRF_MSG = ("this request needs the header X-Requested-With: eo2 (or X-EO2-PIN): it keeps other web pages on your network from driving "
            "the frame through your browser")
PHASES = ("installing the bundled scenes", "loading the plugins", "loading the library")
QUEUED_ACTIONS = ("next", "previous", "prev", "back", "skipnext", "skip_next", "screen", "pixel", "filter")
CODE_NEEDS_PIN = ("scenes and web pages are code that runs on the frame: set a PIN first (Settings > PIN), then upload and confirm it "
                  "in the Library")

USAGE = {
    "pixel": "POST /pixel with JSON {rows|hex|rgb|text, dwell, style, effect, ...}, an image, raw RGB bytes, or text=...; DELETE "
             "/pixel or /pixel/clear to resume rotation",
    "playlist": "POST /playlist?albums=<name1>|<name2> (playlist or album names, a union; empty albums = everything; backend= and "
                "token= are accepted and ignored)",
    "playlists": "POST /playlists JSON {name, oldName?, include: [...], exclude: [...], intervalMinutes, pixelMode, shuffle}; DELETE "
                 "/playlists?name= (or POST /playlists/delete?name=); select with POST /playlist?albums=<name>",
    "filters": "POST /filter?id=<filter id|original|saved look>&scope=wall|gallery|piece&target=<gallery name|piece key> (id='' "
               "clears a gallery's or piece's); POST /filter/toggle (Original <-> the last filter); GET "
               "/filter/preview.webp?id=&w=120[&k=<piece key>]",
    "notes": "POST /notes {style, effect} sets the defaults; POST /pixel text=&style=&effect= for one note; GET "
             "/notes/preview.webp?text=&style=&effect=&w=160[&dots=1]",
    "schedule": "POST /schedule JSON {parts: [{id, name, from, to, enabled, playlist, filter, pixelMode, displayMode, screen}]}; "
                "evaluated once a minute, applied at the boundaries only",
    "shuffle": "POST /shuffle?mode=off|shuffle|weighted|mix|shares|toggle (the global mode; a playlist's shuffleMode overrides it "
               "while selected, except under shares: GET|POST /shares); /control?action=shuffle toggles off/shuffle"}


# ---- small things ------------------------------------------------------------------------------------------------------------------

class Refused(Exception):
    """A request that is answered with {"ok": false, "msg": ...} and this status."""

    def __init__(self, msg, status=400, **more):
        Exception.__init__(self, msg)
        self.msg, self.status, self.more = msg, status, more


def quote(s):
    return urllib.parse.quote(s, safe="")


def truth(v, default=False):
    if v is None or v == "":
        return default
    return v if isinstance(v, bool) else str(v).strip().lower() in ("1", "true", "yes", "on")


def empty(v):
    return v is None or (isinstance(v, str) and v.strip().lower() in ("", "null", "none"))


def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(t))


def read_picture(name):
    try:
        with open(os.path.join(HERE, name), "rb") as f:
            return f.read()
    except OSError:
        return None


def png(width, height, data, alpha=False):
    """RGB bytes (or RGBA) as a PNG: the one picture format Python writes by itself."""
    row = width * (4 if alpha else 3)
    rows = b"".join(b"\0" + data[y * row:(y + 1) * row] for y in range(height))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6 if alpha else 2, 0, 0, 0)) +
            chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))


TILE = 150


def tile_rows(name):
    """The square of a piece for a gallery's cover, as TILE rows of RGB bytes. The files <name>-q.png are written for this reader: a
    palette, 8 bits, no row filters. A piece without one (an upload) gets a plain grey square."""
    data, rows = read_picture("%s-q.png" % name) if name else None, None
    if data:
        at, palette, packed = 8, b"", b""
        while at < len(data):
            n, kind = struct.unpack(">I4s", data[at:at + 8])
            body = data[at + 8:at + 8 + n]
            palette, packed = (body, packed) if kind == b"PLTE" else (palette, packed + body) if kind == b"IDAT" else (palette, packed)
            at += n + 12
        raw = zlib.decompress(packed)
        colours = [palette[i:i + 3] for i in range(0, len(palette), 3)]
        rows = [b"".join(colours[c] for c in raw[y * (TILE + 1) + 1:(y + 1) * (TILE + 1)]) for y in range(TILE)]
    return rows or [b"\x2e\x2e\x32" * TILE] * TILE


def cover_picture(names):
    """The 2 x 2 picture of a gallery's card."""
    a, b, c, d = [tile_rows(n) for n in names]
    return png(2 * TILE, 2 * TILE, b"".join([x + y for x, y in zip(a, b)] + [x + y for x, y in zip(c, d)]))


def cover_row(names):
    """Up to three pieces side by side, 126 x 224 each with 3 between them, cut out of their squares; clear where there is none."""
    columns = [33 + x * 84 // 126 for x in range(126)]
    squares, clear = [tile_rows(n) for n in names], bytes(4)
    rows = []
    for y in range(224):
        lines = [s[y * TILE // 224] for s in squares]
        parts = [b"".join(line[3 * x:3 * x + 3] + b"\xff" for x in columns) for line in lines]
        rows.append((clear * 3).join(parts + [clear * 126] * (3 - len(parts))))
    return png(384, 224, b"".join(rows), alpha=True)


def multipart(body, ctype):
    """(fields, files) of a multipart form: {name: text} and [(file name, bytes)]."""
    m = re.search(r'boundary="?([^";]+)"?', ctype)
    if not m:
        raise Refused("multipart body without a boundary")
    fields, files = {}, []
    for part in body.split(b"--" + m.group(1).encode())[1:]:
        if part[:2] == b"--" or b"\r\n\r\n" not in part:
            continue
        head, data = part.split(b"\r\n\r\n", 1)
        head = head.decode("utf-8", "replace")
        data = data[:-2] if data.endswith(b"\r\n") else data
        name, fname = re.search(r'\bname="([^"]*)"', head), re.search(r'filename="([^"]*)"', head)
        if fname:
            files.append((os.path.basename(fname.group(1).replace("\\", "/")), data))
        elif name:
            fields[name.group(1)] = data.decode("utf-8", "replace")
    return fields, files


def clean_hold(v):
    """A piece's "Show for" from {"loops" | "seconds" | "games": n}, None for none."""
    for kind, low, high in (("loops", 1, 100), ("seconds", 5, 86400), ("games", 1, 20)):
        if not empty(v.get(kind)):
            try:
                return {kind: max(low, min(high, int(float(v[kind]))))}
            except (TypeError, ValueError):
                raise Refused("%s must be a number" % kind)
    return None


def hold_text(h):
    kind, n = next(iter(h.items()))
    if kind == "seconds":
        return "%d min" % (n // 60) if n >= 120 and n % 60 == 0 else "%d s" % n
    return "%d %s" % (n, kind if n != 1 else kind[:-1])


def minutes(hhmm):
    m = re.match(r"^(\d{1,2}):(\d{2})$", str(hhmm or "").strip())
    if not m or int(m.group(1)) > 23 or int(m.group(2)) > 59:
        raise Refused("time %r is not HH:MM" % str(hhmm))
    return int(m.group(1)) * 60 + int(m.group(2))


def filter_effect(fid, kind):
    """What a filter does to a piece of this kind: {applies, parts, dropped, short, note}."""
    f = next((f for f in OTHER_FILTERS if f[0] == fid), None)
    if f is None:
        return {"applies": "full", "parts": [] if fid == "original" else ["dots"], "dropped": [], "short": "", "note": ""}
    keep = [p for p in f[5] if p in TAKES[kind]]
    lost = [p for p in f[5] if p not in TAKES[kind]]
    if not lost:
        return {"applies": "full", "parts": keep, "dropped": [], "short": "", "note": ""}
    if not keep:
        why = "dot scenes keep their own look" if kind == "grid" else "too much work for every frame"
        return {"applies": "none", "parts": [], "dropped": lost, "short": "No effect here",
                "note": "%s: no effect on %s (%s)." % (f[1], KIND_WORDS[kind], why)}
    only_colour = keep == ["colour"]
    short = "Colours only" if only_colour else "Without %s" % lost[0]
    what = "colours only" if only_colour else "without its %s" % lost[0]
    return {"applies": "partial", "parts": keep, "dropped": lost, "short": short, "note": "%s: %s on %s." % (f[1], what, KIND_WORDS[kind])}


def filter_list():
    out = [{"id": "original", "name": "Original", "family": "original", "desc": "No filter: the picture as it is, at full resolution.",
            "cost": "none", "liveOk": True, "live": "full", "liveNote": "", "pixelArt": "original"}]
    for fid, name, group, desc, ms in PIXEL_FILTERS:
        f = {"id": fid, "name": name, "family": "pixel", "group": group, "desc": desc, "cost": "pixel", "liveOk": True, "live": "full",
             "liveNote": "", "pixelArt": "dots"}
        if ms is not None:
            f["frameMs"] = ms
        out.append(f)
    for fid, name, family, desc, cost, parts in OTHER_FILTERS:
        live, note = "full", MAT_NOTE if family == "mat" else ""
        if "grain" in parts:
            live, note = "partial", "Live pieces show its colours without the grain."
        elif "screen" in parts:
            live, note = "original", "Live pieces show this as Original."
        out.append({"id": fid, "name": name, "family": family, "desc": desc, "cost": cost, "liveOk": live != "original", "live": live,
                    "liveNote": note, "pixelArt": "original" if family == "mat" or "screen" in parts else "colours"})
    return out


FILTERS = filter_list()
FILTER = {f["id"]: f for f in FILTERS}


def occasion_day(oid, year):
    """The day of an occasion in a year."""
    if oid == "thanksgiving-us":            # the fourth Thursday of November
        first = datetime.date(year, 11, 1)
        return first + datetime.timedelta(days=(3 - first.weekday()) % 7 + 21)
    if oid == "easter":                     # the Gregorian computus
        a, b, c = year % 19, year // 100, year % 100
        h = (19 * a + b - b // 4 - (b - (b + 8) // 25 + 1) // 3 + 15) % 30
        k = (32 + 2 * (b % 4) + 2 * (c // 4) - h - c % 4) % 7
        m = (a + 11 * h + 22 * k) // 451
        return datetime.date(year, (h + k - 7 * m + 114) // 31, (h + k - 7 * m + 114) % 31 + 1)
    month, day = {"halloween": (10, 31), "christmas": (12, 25), "new-year": (1, 1), "valentines": (2, 14), "independence-us": (7, 4)}[oid]
    return datetime.date(year, month, day)


def window_text(a, b):
    if a == b:
        return "%d %s" % (a.day, MONTHS[a.month - 1])
    if (a.year, a.month) == (b.year, b.month):
        return "%d–%d %s" % (a.day, b.day, MONTHS[b.month - 1])
    return "%d %s – %d %s" % (a.day, MONTHS[a.month - 1], b.day, MONTHS[b.month - 1])


# ---- the frame ---------------------------------------------------------------------------------------------------------------------

CONDITIONS = {"pin": None, "delay": [0.0, 0.0], "loss": 0.0, "silent": None, "lose": None, "gone": 0.0, "busy": None, "starting": 0.0,
              "unknownName": False, "can": None, "pendingThumbs": 0.0, "packSpeed": 0.0, "packCut": None, "packMore": 0,
              "packStays": False,
              "maxUploadMB": 200, "build": None, "failShow": None, "interval": None,
              "game": None, "note": None, "notice": None, "update": None, "music": False, "noCartridges": False, "empty": False, "paintings": False,
              "groups": "today", "seed": 1}
CAN = ("sharp", "anyhost", "screen", "showfor", "uploadonce", "large", "coverrow", "pack", "clips")
FOREVER = 1e9


def condition(k, v):
    """A condition's value as it is kept."""
    try:
        if k == "delay":
            v = [float(v[0]), float(v[1])] if isinstance(v, (list, tuple)) else [float(v or 0)] * 2
        elif k in ("gone", "starting", "pendingThumbs"):
            v = FOREVER if v is True else float(v or 0)
        elif k in ("loss", "packSpeed"):
            v = float(v or 0)
        elif k == "packCut":
            v = v if isinstance(v, dict) else {"after": int(v or 0)}
            v = {"after": int(v["after"]), "times": int(v.get("times", 1))}
            v = v if v["after"] > 0 and v["times"] > 0 else None
        elif k in ("silent", "lose", "busy"):
            if isinstance(v, str):              # (the command line: "2" or "/show=2")
                path, _, times = v.rpartition("=")
                v = {"path": path or None, "times": int(times)}
            v = v if isinstance(v, dict) else {"times": int(v or 0)}
            v = {"path": v.get("path"), "times": int(v.get("times", 1))}
            v = v if v["times"] > 0 else None
        elif k in ("seed", "maxUploadMB", "packMore"):
            v = int(v or 0)
        elif k in ("build", "interval"):
            v = None if v is None else float(v)
        elif k in ("unknownName", "music", "noCartridges", "empty", "paintings", "packStays"):
            v = truth(v)
        elif k == "can":
            v = None if v is None else [str(x) for x in (v.split(",") if isinstance(v, str) else v) if x]
            if v and any(x not in CAN for x in v):
                raise ValueError
        elif k == "groups":
            v = v or "today"
            GROUPS[v]
        elif k == "game":
            v = None if not v else dict({"games": 3, "done": 1, "leftSeconds": 240}, **(v if isinstance(v, dict) else {}))
        elif k == "notice":
            v = None if not v else dict({"kind": "message", "id": "message-1", "remainingSeconds": -1}, **(v if isinstance(v, dict) else {}))
        elif k in ("pin", "failShow", "note", "update"):
            v = str(v) if v else None
        else:
            raise Refused("unknown condition %r: one of %s, reset, restart" % (k, ", ".join(sorted(CONDITIONS))))
    except (TypeError, ValueError, KeyError, IndexError):
        raise Refused("bad value for %s: %r" % (k, v))
    return v


class Frame:
    """What the real frame's player, library and settings know, in memory. Every method is called with `lock` held. Time passes in
    tick(), which every request calls first: nothing here runs by itself, so nothing happens between two requests that a test could
    not see."""

    def __init__(self, given):
        self.lock = threading.RLock()
        self.given = given                      # the options of the command line: what a reset goes back to
        self.move_id = int(time.time())         # as the real one: ids only grow, through a restart (and a reset) too
        self.reset()

    # ---- the first state

    def reset(self):
        now = time.time()
        self.fake = dict(CONDITIONS)
        self.started = now
        self.starting_from = self.starting_until = self.gone_until = 0.0
        self.log = []
        self.asked = {}                         # how often a path was asked for: its next loss and wait come from it
        self.once = collections.OrderedDict()
        self.old_pack = None                    # what /pictures.pack gave first since "packStays"
        self.upload_once = {}                   # the first answers to /upload?once=; the real one keeps them in a file
        self.later = []                         # [(when, what)]: what a request asked for and tick() does
        self.enlarged = set()                   # pieces whose large picture is there
        self.filmed = set()                     # pieces whose moving preview is there
        self.wrong_pins = []
        self.interval_min, self.mode = 10, "shuffle"
        self.filter, self.last_filter = "original", "led"
        self.note_style, self.note_effect = "led", "none"
        self.screen_on, self.brightness = True, 75
        self.ambient = {"autoBrightness": True, "darkRaw": 180, "brightRaw": 700, "minBrightness": 15, "maxBrightness": 100,
                        "intervalSeconds": 5, "wakeOnLight": False, "wakeDeltaRaw": 150}
        self.parts = [{"id": i, "name": n, "from": a, "to": b, "playlist": g, "pixelMode": None, "displayMode": "", "screen": s,
                       "enabled": False} for i, n, a, b, g, s in DAY_PARTS]
        self.calendar = {"keep": [], "edits": {}, "skip": []}
        self.quiet_hours, self.extra_hosts, self.name = [], [], ""
        self.note = None                        # {text, style, effect, dwell, until}
        self.cart_salt = "%d" % self.move_id    # a cartridge's id is another one after a restart
        self.cart_ask = self.cart_on = None
        self.rng = random.Random(1)
        self.load_library()
        self.set_conditions(self.given)

    def load_library(self):
        """The sample pieces and galleries, and the wall with its first piece."""
        self.pieces, self.albums = collections.OrderedDict(), []
        self.pending = {}                       # key -> until when its thumbnail is being drawn
        self.fav, self.less, self.hidden, self.looks, self.holds, self.whens = {}, {}, {}, {}, {}, {}
        for i, (pic, album, name, kind, title, more) in enumerate(PIECES):
            self.add(pic, album, name, kind, title, DAY0 + 3600 * i, more)
        self.albums.sort(key=str.lower)
        self.defs = collections.OrderedDict((n, self.clean_def(d)) for n, d in GALLERIES)
        self.selected = list(FIRST_WALL)
        self.clear_wall()
        self.land_on(FIRST_PIECE, None, time.time())

    def clear_wall(self):
        """What hung (`seen`, with the place in it), what comes, and what is on its way: nothing."""
        self.seen, self.pos, self.queue, self.shown_round = [], -1, [], set()
        self.current = self.move = self.coming = self.show_for = None
        self.up_since = self.next_at = 0.0

    def set_conditions(self, o):
        """POST /_test. Everything is read before anything is changed: a mistake in one key leaves all as it was."""
        o = dict(o)
        clean = {k: condition(k, v) for k, v in o.items() if k not in ("reset", "restart")}
        again = condition("starting", 1.0 if o.get("restart") is True else o.get("restart"))
        if o.get("reset"):
            self.reset()
        if again:
            self.restart(again)
        now = time.time()
        for k, v in clean.items():
            before, self.fake[k] = self.fake[k], v
            if k == "starting":
                self.starting_from, self.starting_until = now, now + v if v else 0.0
            elif k == "gone":
                self.gone_until = now + v
            elif k == "seed":
                self.rng, self.asked, self.queue = random.Random(v), {}, []
            elif k == "interval" and self.next_at:
                self.next_at = now + self.hold_seconds()
            elif k == "build" and v is not None and self.coming:        # (also the one that is on its way)
                self.coming["seconds"] = v
            elif k == "note":
                self.note = {"text": v, "style": self.note_style, "effect": self.note_effect, "dwell": 0, "until": 0} if v else None
            elif k == "paintings" and v != before:
                self.load_library()
                if v:
                    for p, painting in zip([p for p in self.pieces.values() if p["album"] == PAINTINGS_IN], PAINTINGS):
                        p["pic"], p["title"], p["credit"] = painting
                    self.selected = [PAINTINGS_IN]
            elif k == "empty" and v != before:
                self.load_library()
                if v:
                    self.pieces.clear()
                    self.defs = collections.OrderedDict((n, d) for n, d in self.defs.items() if d["builtin"])
                    self.albums, self.selected, self.fav, self.less, self.hidden = [], [], {}, {}, {}
                    self.clear_wall()
            elif k == "game" and v:
                self.move = self.coming = None
                self.land_on(next(p["key"] for p in self.pieces.values() if p.get("games") and not p.get("arcade")), None, now)

    def restart(self, seconds):
        """The frame starts again. What it keeps in files (the library, the settings, the answers to uploads) is there; the rest is not."""
        now = time.time()
        self.started = self.starting_from = now
        self.starting_until = now + seconds
        self.once.clear()
        self.later, self.queue, self.wrong_pins = [], [], []
        self.note = self.move = self.coming = self.cart_ask = self.cart_on = None
        self.screen_on = True
        self.cart_salt = "%f" % now
        if self.current:
            self.seen, self.pos, self.shown_round = [self.current], 0, {self.current}
            self.next_at = now + seconds + self.hold_seconds()

    def hit(self, k, path, only=True):
        """Is this request one of those that `silent`, `lose` or `busy` were set for? `only`: what counts when no path was given."""
        c = self.fake[k]
        if c is None or (c["path"] != path if c["path"] else not only):
            return False
        c["times"] -= 1
        if c["times"] <= 0:
            self.fake[k] = None
        return True

    def add(self, pic, album, name, kind, title, mtime, more=None, data=None):
        """A piece into the library. Returns its key."""
        more = more or {}
        key = "local:%s/%s" % (album, name)
        p = {"key": key, "album": album, "name": name.split("#")[0], "type": kind, "title": title, "mtime": int(mtime), "pic": pic,
             "size": len(data) if data else 180000 + 7919 * (len(self.pieces) % 13), "tags": [], "error": None}
        p.update({k: v for k, v in more.items() if k not in ("favourite", "less", "hidden", "hold", "when", "pending", "whenOff")})
        p["data"], p["when0"], p["slowThumb"] = data, more.get("when"), bool(more.get("pending"))
        self.pieces[key] = p
        if album not in self.albums:
            self.albums.append(album)
        for flag, m in (("favourite", self.fav), ("less", self.less), ("hidden", self.hidden)):
            if more.get(flag):
                m[key] = mtime
        if more.get("hold"):
            self.holds[key] = dict(more["hold"])
        if more.get("whenOff"):                 # hung all day here, whatever it came with: the same wall at any hour
            self.whens[key] = {}
        return key

    def forget(self, key):
        """A piece leaves the library, with everything that was said about it."""
        for m in (self.pieces, self.fav, self.less, self.hidden, self.looks, self.holds, self.whens, self.pending):
            m.pop(key, None)

    # ---- what a piece is

    def piece(self, key):
        if key not in self.pieces:
            raise Refused("no such item in the library", 404)
        return self.pieces[key]

    @staticmethod
    def medium(p):
        if p["type"] in ("video", "gif") or p.get("loop"):
            return "moving"
        return "live" if p["type"] in ("scene", "web") else "still"

    @staticmethod
    def render_kind(p):
        """What the filters call it."""
        if p["type"] == "scene":
            return "grid" if p.get("dots") else "livehd"
        return "video" if p["type"] == "video" else "photo"

    @staticmethod
    def caps(p):
        scene = p["type"] == "scene"
        loops = p["type"] in ("gif", "video") or p.get("loop") or "loops" in (p.get("sceneHold") or {})
        has = [("loops", loops), ("games", p.get("games")),
               ("variation", scene), ("edit", p["type"] == "web"), ("console", p.get("arcade")), ("cartridges", p.get("arcade")),
               ("alive", p.get("alive")), ("weather", p.get("weather"))]
        return [c for c, yes in has if yes]

    def when_of(self, key):
        """(when, where it is from): somebody's own, else what the piece came with, else (None, None)."""
        if key in self.whens:
            return self.whens[key], "piece"
        p = self.pieces.get(key)
        return (p["when0"], "scene" if p["type"] == "scene" else "pack") if p and p["when0"] else (None, None)

    def hold_json(self, p):
        """The piece's "Show for": its own, else its scene's; nothing for the gallery's time."""
        o = {"games": True} if p.get("games") else {}
        h, src = (self.holds[p["key"]], "piece") if p["key"] in self.holds else (p.get("sceneHold"), "scene")
        if h:
            o.update({"hold": dict(h), "holdSource": src, "holdText": hold_text(h)})
        return o

    def flags_of(self, key):
        return {"favourite": key in self.fav, "hidden": key in self.hidden, "look": self.looks.get(key), "less": key in self.less}

    def brief(self, key):
        """{key, title, type, thumb, favourite?}; {key} alone for a piece that is gone or not known yet."""
        p = self.pieces.get(key)
        if p is None:
            return {"key": key}
        o = {"key": key, "title": p["title"], "type": "image" if p["type"] == "gif" else p["type"],
             "thumb": "/thumb?key=" + quote(key) + ("" if p["type"] == "web" else "&t=%d" % p["mtime"])}
        if key in self.fav:
            o["favourite"] = True
        return o

    # ---- the groups (GROUPS, the one table)

    def groups(self):
        return GROUPS[self.fake["groups"]]

    def group_ids(self):
        return [g["id"] for g in self.groups()]

    def listed_group(self, gallery):
        return next((g["id"] for g in self.groups() if gallery in g["galleries"]), None)

    def piece_group(self, p):
        """The group of a piece: that of the first gallery holding it that the table lists; else the first group."""
        holding = [p["album"]] + [n for n, d in self.defs.items() if self.holds_piece(d, p)]
        return next((g for g in map(self.listed_group, holding) if g), self.group_ids()[0])

    def gallery_group(self, name, d, pieces):
        ids = self.group_ids()
        for g in [d.get("wing")] + [self.listed_group(n) for n in [name] + (d.get("aka") or [])]:
            if g in ids:
                return g
        n = collections.Counter(self.piece_group(p) for p in pieces)
        best = max(ids, key=lambda i: n.get(i, 0))
        return best if n.get(best, 0) * 2 > len(pieces) else ids[0]

    # ---- the galleries

    def clean_def(self, d, base=None):
        """A gallery's definition from what was posted; what is left out keeps `base`'s values."""
        base, d = base or {}, d or {}

        def pick(k, default=None):
            return d[k] if k in d else base.get(k, default)

        def names(v):
            return [str(x).strip() for x in (v.split("|") if isinstance(v, str) else v or []) if str(x).strip()]

        def number(k, low, high):
            v = pick(k)
            if empty(v) or v is False:
                return None
            try:
                return max(low, min(high, int(float(v))))
            except (TypeError, ValueError):
                raise Refused("%s must be a number" % k)
        pixel = pick("pixelMode")
        out = {"include": names(pick("include")), "exclude": names(pick("exclude")), "intervalMinutes": number("intervalMinutes", 1, 1440),
               "pixelMode": None if empty(pixel) else truth(pixel), "shuffle": truth(pick("shuffle"), True),
               "builtin": bool(pick("builtin"))}
        for k, known, words in (("shuffleMode", MODES[:4], "shuffleMode must be one of %s" % ", ".join(MODES[:4])),
                                ("wing", self.group_ids(), "wing must be one of %s" % ", ".join(self.group_ids())),
                                ("look", FILTER, "unknown filter %r: original, a filter id (GET /filters.json) or a saved look" % pick("look"))):
            if not empty(pick(k)):
                if pick(k) not in known:
                    raise Refused(words)
                out[k] = pick(k)
        if number("share", 1, 100) is not None:
            out["share"] = number("share", 1, 100)
        if (number("atMostEvery", 0, 20) or 0) >= 2:
            out["atMostEvery"] = number("atMostEvery", 0, 20)
        if not empty(pick("cover")):
            out["cover"] = pick("cover")
        if not empty(pick("when")) and self.clean_when(pick("when"), "when: "):
            out["when"] = self.clean_when(pick("when"))
        if base.get("aka"):
            out["aka"] = list(base["aka"])
        return out

    def all_defs(self):
        """The galleries with a definition, Favourites (made of the hearts, while there are any) last."""
        if not self.fav or "Favourites" in self.defs:
            return self.defs
        out = collections.OrderedDict(self.defs)
        out["Favourites"] = {"include": sorted(self.fav, key=lambda k: -self.fav[k]), "exclude": [], "intervalMinutes": None,
                             "pixelMode": None, "shuffle": True, "builtin": True, "auto": True}
        return out

    @staticmethod
    def holds_piece(d, p):
        def match(rules):
            key, album = p["key"].lower(), p["album"].lower()
            return any(r.lower() in (album, key) or (r.endswith("*") and key.startswith(r[:-1].lower())) for r in rules)
        return match(d["include"]) and not match(d["exclude"])

    def gallery_name(self, name):
        """The gallery or folder somebody means: its name in any case, or one it had before."""
        low = str(name or "").strip().lower()
        for n in list(self.all_defs()) + self.albums:
            if n.lower() == low:
                return n
        return next((n for n, d in self.defs.items() if low in [a.lower() for a in d.get("aka") or []]), None)

    def gallery_pieces(self, name, hidden=False):
        d = self.all_defs().get(name)
        got = [p for p in self.pieces.values() if (self.holds_piece(d, p) if d else p["album"] == name)]
        return got if hidden else [p for p in got if p["key"] not in self.hidden and not p.get("needsConfirm")]

    def folders_shown(self):
        """The folders that are galleries of their own: not the folders of code, not one a gallery holds or is named like."""
        taken = {n.lower() for n in self.all_defs()} | {r.lower() for d in self.defs.values() for r in d["include"]}
        return [a for a in self.albums if a.lower() not in STORAGE_FOLDERS and a.lower() not in taken]

    def gallery_defs_on_wall(self):
        got = [self.all_defs().get(self.gallery_name(s)) for s in self.selected]
        return [d for d in got if d]

    # ---- the wall

    def wall_pieces(self):
        """What the rotation draws from, in library order, and how many pieces rest because it is not their time."""
        names = [n for n in (self.gallery_name(s) for s in self.selected) if n]
        keys = {p["key"] for n in names for p in self.gallery_pieces(n)} if names else None
        got = [p for p in self.pieces.values() if (keys is None or p["key"] in keys) and p["key"] not in self.hidden and
               not p.get("needsConfirm")]
        now = [p for p in got if self.suits(self.when_of(p["key"])[0])]
        return (now, len(got) - len(now)) if now else (got, 0)

    def gallery_of(self, key):
        """The gallery on the wall a piece came from."""
        names = [n for n in (self.gallery_name(s) for s in self.selected) if n]
        return next((n for n in names if any(p["key"] == key for p in self.gallery_pieces(n, hidden=True))), None)

    def effective_mode(self):
        own = [d["shuffleMode"] for d in self.gallery_defs_on_wall() if d.get("shuffleMode")]
        return own[0] if own and self.mode != "shares" else self.mode

    def interval(self):
        own = [d["intervalMinutes"] for d in self.gallery_defs_on_wall() if d.get("intervalMinutes")]
        return own[0] if own else self.interval_min

    def hold_seconds(self):
        """How long the piece on the wall stays."""
        if self.show_for is not None:
            return self.show_for
        if self.fake["interval"] is not None:
            return self.fake["interval"]
        h = self.hold_json(self.pieces[self.current]).get("hold") if self.current in self.pieces else None
        if h:
            kind, n = next(iter(h.items()))
            return {"seconds": n, "loops": n * 10, "games": n * 180}[kind]
        return self.interval() * 60

    def plan(self):
        """Fills the queue: the pieces of this round that have not hung yet; a new round when there are none."""
        pool = [p["key"] for p in self.wall_pieces()[0] if not p["error"]]
        self.queue = [k for k in self.queue if k in pool]
        if self.queue or not pool:
            return
        left = [k for k in pool if k not in self.shown_round and k != self.current]
        if not left:
            self.shown_round = set()
            left = [k for k in pool if k != self.current] or pool
        if self.effective_mode() != "off":
            self.rng.shuffle(left)
        elif self.current in pool:              # in order: on from the piece on the wall
            at = pool.index(self.current)
            left.sort(key=lambda k: (pool.index(k) <= at, pool.index(k)))
        self.queue = left

    def at(self):
        """The place in `seen` the wall is at or on its way to; None: on its way to a piece that is not in it."""
        going = self.move if self.move and self.move["end"] is None else self.coming
        return going["to"] if going else self.pos

    def next_coming(self):
        """Whether the piece of a Next is still being made ready. Previous then keeps the one that hangs."""
        m = self.move
        return m is not None and m["end"] is None and m["action"] == "next" and self.current is not None and m["key"] != self.current

    def stay(self):
        """Previous while the piece of a Next is being made ready: that one has not had its turn, and comes next."""
        m = self.move
        if m["to"] is None and m["key"] is not None:
            self.queue.insert(0, m["key"])
            self.shown_round.discard(m["key"])
        told = self.ask_move("previous", self.current, self.pos)
        self.move["stays"] = not self.pieces[self.current].get("games")     # (a game that was told to leave starts a new run)
        return told

    def up_next(self):
        """(key, "history" | "rotation") of what Next would show."""
        at = self.at()
        if at is not None and at < len(self.seen) - 1:
            return self.seen[at + 1], "history"
        self.plan()
        return (self.queue[0], "rotation") if self.queue else (None, None)

    def take_next(self):
        """(key, place in `seen`) of what comes next, taken off the queue."""
        key, source = self.up_next()
        if source == "history":
            return key, self.at() + 1
        if key is not None:
            self.queue.pop(0)
            self.shown_round.add(key)
        return key, None

    def ask_move(self, action, key, to=None, fail=None, cartridge=None, seconds=None):
        """Somebody asked for a piece: media.move, from "asked" to its end. The newest one counts. `seconds`: how long this one showing
        is. Returns what an answer says of it."""
        self.move_id += 1
        self.coming, self.note = None, self.note if action == "clear" else None
        self.move = {"id": self.move_id, "action": action, "key": key, "to": to, "at": time.time(), "state": "asked", "end": None,
                     "error": None, "fail": fail, "cartridge": cartridge, "seconds": seconds}
        return dict(self.brief(key), id=self.move_id)

    def move_json(self):
        m = self.move
        return m and dict(self.brief(m["key"]), id=m["id"], action=m["action"], state=m["state"], error=m["error"],
                          seconds=int(time.time() - m["at"]))

    def end_move(self, state, error=None):
        m = self.move
        if m is not None and m["end"] is None:
            m["state"], m["error"], m["end"] = state, error, time.time()

    def start_coming(self, key, to, now, fail=None, show_for=None):
        """A piece is being got ready; the one before it still hangs."""
        p = self.pieces.get(key)
        if p is None:
            return self.end_move("failed", "It is not in the collection any more")
        seconds = {"image": 0.5, "gif": 1.0, "video": 1.5, "web": 1.5}.get(p["type"], 2.0)
        self.coming = {"key": key, "to": to, "at": now, "seconds": seconds if self.fake["build"] is None else self.fake["build"],
                       "fail": fail or ("It could not be shown" if p["error"] else None), "show_for": show_for}

    def land_on(self, key, to, now, show_for=None):
        """The piece hangs."""
        if to is None:
            del self.seen[self.pos + 1:]
            self.seen.append(key)
            del self.seen[:-HISTORY - 1]
        self.pos = len(self.seen) - 1 if to is None else min(to, len(self.seen) - 1)
        self.current, self.show_for, self.requested = key, show_for, False
        self.shown_round.add(key)
        self.up_since, self.next_at = now, now + self.hold_seconds()
        ask, self.cart_on = self.cart_ask, None
        if self.pieces[key].get("arcade"):
            can = [c["id"] for c in self.cartridges() if c["state"] == "plays"]
            self.cart_on = ask["id"] if ask and ask["state"] == "starting" else self.rng.choice(can) if can else None
        if ask and ask["state"] in ("starting", "playing"):
            ask["state"] = "playing" if self.cart_on == ask["id"] else "over"

    def go_on(self, now):
        """The rotation's next piece is got ready."""
        key, to = self.take_next()
        if key is None:
            self.next_at = now + 60
        elif key == self.current:               # the only one: it stays
            self.next_at = now + self.hold_seconds()
        else:
            self.start_coming(key, to, now)

    def wall_changed(self, keep=False):
        """What the wall draws from changed. The piece that hangs goes when it is not in it any more. `keep`: the library was read again,
        and one that somebody asked for may stay; after a flag or another gallery the real one sends that away too."""
        pool = {p["key"] for p in self.wall_pieces()[0]}
        lost = self.current not in self.pieces or self.current in self.hidden
        self.queue = [k for k in self.queue if k in pool]
        if self.current is None:
            self.go_on(time.time())
        elif lost or (self.current not in pool and not (keep and self.requested)):
            self.seen = [k for k in self.seen if k != self.current and k in self.pieces]
            self.pos, self.coming = len(self.seen) - 1, None
            if not pool:
                self.clear_wall()
            else:
                self.go_on(time.time())

    def starting(self):
        """None, or (how far the start is, 0 to 1, its phase)."""
        now = time.time()
        if now >= self.starting_until:
            return None
        done = (now - self.starting_from) / max(0.001, self.starting_until - self.starting_from)
        return done, PHASES[min(2, int(done * 3))]

    def takes_commands(self):
        return self.starting() is None or self.starting()[0] >= 2 / 3.0

    def tick(self):
        """Time passed."""
        now, m = time.time(), self.move
        if self.starting():                     # what is asked for now is kept, and done first thing
            if m is not None and m["end"] is None:
                m["at"] = now
            return
        if m is not None and m["end"] is None and m["state"] == "asked" and now - m["at"] >= (LATER_S if m["action"] == "clear" else ASK_S):
            if m["action"] == "clear" or m["key"] is None:
                self.end_move("up" if m["key"] else "over")
            elif m.get("stays"):
                self.up_since, self.next_at = now, now + self.hold_seconds()
                self.end_move("up")
            else:
                m["state"] = "building"
                if m["cartridge"]:
                    m["cartridge"]["state"] = "starting"
                self.start_coming(m["key"], m["to"], m["at"] + ASK_S, m["fail"], m["seconds"])
        while self.later and now >= self.later[0][0]:
            self.later.pop(0)[1]()
        c = self.coming
        if c is not None and now - c["at"] >= c["seconds"]:
            self.coming = None
            mine = m is not None and m["end"] is None and m["key"] == c["key"]
            why = c["fail"] if c["key"] in self.pieces else "It is not in the collection any more"
            if why is None:
                self.land_on(c["key"], c["to"], now, c["show_for"])
                self.requested = mine
            elif mine and m["cartridge"]:
                m["cartridge"].update(state="failed", msg=why)
            if mine:
                self.end_move("failed" if why else "up", why)
            elif why:
                self.next_at = now
        if m is not None and m["end"] is not None and now - m["end"] > MOVE_KEPT_S:
            self.move = None
        if self.note is not None and self.note["until"] and now >= self.note["until"]:
            self.note, self.next_at = None, max(self.next_at, now + 1)
        idle = self.coming is None and (self.move is None or self.move["end"] is not None) and self.note is None
        if idle and self.current and self.screen_on and not self.fake["music"] and not self.fake["game"] and \
                not self.fake["notice"] and now >= self.next_at:
            self.go_on(now)

    # ---- when a piece plays

    def part_now(self):
        t = time.localtime()
        at = t.tm_hour * 60 + t.tm_min
        for p in self.parts:
            a, b = minutes(p["from"]), minutes(p["to"])
            if (a <= at < b) if a < b else (at >= a or at < b):
                return p
        return None

    @staticmethod
    def clean_when(v, prefix=""):
        """A when from JSON or form values: a dict, {} for always, None for none."""
        if isinstance(v, str):
            s = v.strip().lower()
            if s in ("", "none", "null", "clear", "default"):
                return None
            try:
                v = {} if s == "always" else json.loads(v)
            except ValueError:
                v = 0
        if v is None:
            return None
        if not isinstance(v, dict):
            raise Refused(prefix + 'a when is {"parts": [...], "dates": [...], "weekdays": [...]}, "always" or empty')
        items = {}
        for k, x in v.items():
            if k not in ("parts", "dates", "weekdays"):
                raise Refused(prefix + "unknown key %r in a when" % k)
            items[k] = [i.strip() for i in x.split(",") if i.strip()] if isinstance(x, str) else [x] if isinstance(x, int) else list(x or [])
        for d in items.get("dates", []):
            if not re.match(r"^(\d\d-\d\d(\.\.\d\d-\d\d)?|season:(spring|summer|autumn|winter)|holiday|%s)$" %
                            "|".join(o[0] for o in OCCASIONS), str(d)):
                raise Refused(prefix + "%r is not a date, a window or an occasion" % (d,))
        try:
            days = sorted({int(d) for d in items.get("weekdays", [])})
        except ValueError:
            raise Refused(prefix + "weekdays are 0 (Monday) to 6 (Sunday)")
        out = {"parts": [str(p).lower() for p in items.get("parts", [])], "dates": items.get("dates"), "weekdays": days}
        return {k: x for k, x in out.items() if x}

    def date_suits(self, d):
        today = datetime.date.today()
        md = today.strftime("%m-%d")
        if ".." in d:
            a, b = d.split("..")
            return a <= md <= b if a <= b else md >= a or md <= b
        if d.startswith("season:"):
            return SEASONS[today.month] == d[7:]
        return d == md or any(o["inForce"] for o in self.occasions_list() if d in (o["id"], "holiday"))

    def suits(self, w):
        if not w:
            return True
        part = self.part_now()
        return ((not w.get("parts") or (part is not None and part["id"] in w["parts"])) and
                (not w.get("weekdays") or datetime.date.today().weekday() in w["weekdays"]) and
                (not w.get("dates") or any(self.date_suits(d) for d in w["dates"])))

    def when_text(self, w):
        def day(d):
            return "%d %s" % (int(d[3:]), MONTHS[int(d[:2]) - 1])

        def date(d):
            if re.match(r"^\d\d-\d\d", d):
                return "–".join(day(x) for x in d.split(".."))
            return "in %s" % d[7:].capitalize() if d.startswith("season:") else \
                next((o[1] for o in OCCASIONS if o[0] == d), "any holiday")
        w, names = w or {}, {p["id"]: p["name"] for p in self.parts}
        bits = [", ".join(names.get(i, "%s (removed)" % i.capitalize()) for i in w.get("parts", [])),
                ", ".join(date(d) for d in w.get("dates", [])), ", ".join(WEEKDAYS[d] for d in w.get("weekdays", []))]
        return " · ".join(b for b in bits if b) or "Always"

    def when_json(self, key):
        (w, src), p = self.when_of(key), self.pieces.get(key)
        own, ok = p["when0"] if p else None, self.suits(w)
        o = {"key": key, "when": w, "source": src, "builtin": own or None,
             "builtinSource": ("scene" if p["type"] == "scene" else "pack") if own else None, "text": self.when_text(w), "suitsNow": ok,
             "resting": not ok and key != self.current and self.gallery_of(key) is not None, "inLibrary": p is not None}
        if not ok:
            part, today, why = self.part_now(), datetime.date.today(), []
            for k, words, now in (("parts", "plays in %s; it is %s", part["name"] if part else "in no part of the day"),
                                  ("dates", "plays %s; it is %s", "%d %s" % (today.day, MONTHS[today.month - 1])),
                                  ("weekdays", "plays on %s; it is %s", WEEKDAYS[today.weekday()])):
                if w.get(k) and not self.suits({k: w[k]}):
                    why.append(words % (self.when_text({k: w[k]}), now))
            o["why"] = "; ".join(why)
        return o

    def occasions_list(self):
        out, today = [], datetime.date.today()
        for oid, name, groups, lead, tail in OCCASIONS:
            for y in range(today.year, today.year + 3):
                day = occasion_day(oid, y)
                a, b = day - datetime.timedelta(days=lead), day + datetime.timedelta(days=tail)
                if b >= today:
                    break
            kept, skipped = oid in self.calendar["keep"], "%s@%s" % (oid, day.isoformat()) in self.calendar["skip"]
            out.append({"id": oid, "name": name, "groups": groups, "kept": kept, "lead": lead, "tail": tail,
                        "inForce": kept and not skipped and a <= today <= b, "from": a.isoformat(), "day": day.isoformat(),
                        "to": b.isoformat(), "window": window_text(a, b), "skipped": skipped})
        return out

    # ---- filters and the arcade

    def last_pixel(self):
        """The dots' own look: the one of the wall, or the last one it had."""
        return next((i for i in (self.filter, self.last_filter) if FILTER[i]["family"] == "pixel"), "led")

    def cartridges(self):
        out = []
        for c in CARTRIDGES if not self.fake["noCartridges"] else []:
            o = {"title": c["title"], "system": c["system"], "systemName": SYSTEMS[c["system"]], "state": c["state"]}
            if "how" in c:
                o["how"] = c["how"]
            if c["state"] == "fault":
                o["until"] = int(self.started) + 86400
            o["id"] = hashlib.sha1((self.cart_salt + c["title"]).encode()).hexdigest()[:16]
            if c["state"] == "plays":
                o["play"] = c["how"]
            if "clips" in (self.fake["can"] or []):
                o["cartridge"] = cartridge_name(c)
            out.append(o)
        return out

    def arcade_json(self):
        a = self.cart_ask
        return {"ok": True, "playing": self.cart_on, "asked": {k: a[k] for k in ("id", "state", "msg")} if a else None}


# ---- the documents -----------------------------------------------------------------------------------------------------------------

def utc(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))


class Documents:
    """The JSON the frame answers with, made from a Frame as it is now."""

    def __init__(self, f):
        self.f = f

    # ---- the wall

    def filter_now(self):
        """The filter on the wall and whose it is: the piece's, a gallery's or the wall's."""
        f, p = self.f, self.f.pieces.get(self.f.current)
        fid, scope, gallery = f.filter, "wall", None
        if p is not None:
            for s in f.selected:
                n = f.gallery_name(s)
                d = f.all_defs().get(n)
                if scope == "wall" and d and d.get("look") and f.holds_piece(d, p):
                    fid, scope, gallery = d["look"], "gallery", n
            if p["key"] in f.looks:
                fid, scope, gallery = f.looks[p["key"]], "piece", None
        o = {"id": fid, "name": FILTER[fid]["name"], "family": FILTER[fid]["family"], "scope": scope}
        if gallery:
            o["gallery"] = gallery
        if p is not None:
            kind = f.render_kind(p)
            e = filter_effect(fid, kind)
            o.update(kind=kind, applies=e["applies"], parts=e["parts"], short=e["short"], note=e["note"])
            if FILTER[fid]["family"] not in ("pixel", "original") and kind in ("livehd", "video"):
                o["live"] = {"full": "full", "partial": "partial", "none": "original"}[e["applies"]]
        return o

    def current(self):
        f, p = self.f, self.f.pieces[self.f.current]
        key, scene = p["key"], p["type"] == "scene"
        o = {"key": key, "type": "image" if p["type"] == "gif" else p["type"], "backendId": "local", "originalFileName": p["name"],
             "album": p["album"], "width": 1080, "height": 1920, "durationMs": 0, "local": True, "title": p["title"],
             "medium": f.medium(p)}
        if p.get("arcade"):
            o["caps"] = ["console", "cartridges"]
        if scene:
            if p.get("dots"):
                o.update(width=p["dots"][0], height=p["dots"][1])
            if p.get("loop"):
                o.update(durationMs=CLIP_MS)
            else:
                o.update(fps=20 if p.get("dots") else 30, resolution="grid" if p.get("dots") else "panel",
                         kind="live" if p.get("dots") else "livehd")
            if p.get("dots"):
                o["ownGrid"] = True
        elif p["type"] == "video":
            o["durationMs"] = 12000
        elif p.get("alive"):
            o["living"] = True
        if p.get("credit"):
            o["credit"] = dict({"title": p["title"]}, **p["credit"])
        gallery = f.gallery_of(key)
        if gallery:
            o["gallery"] = gallery
        elif f.selected:
            o["byHand"] = True
        o.update(f.flags_of(key))
        o.update(f.hold_json(p))
        w, src = f.when_of(key)
        if w is not None:
            o.update(when=w, whenSource=src, whenText=f.when_text(w))
            if src == "piece" and p["when0"]:
                o["whenBuiltin"] = p["when0"]
        o.update(suitsNow=f.suits(w), mtime=p["mtime"], filter=self.filter_now())
        if scene:
            o["seed"] = 20260000 + int(f.up_since) % 9999
            if p.get("loop"):
                o.update(variation="per_show", seedSwitches=0)
        return o

    def building(self, now):
        """(media.building, the item "build" of progress), both None while nothing is got ready."""
        f = self.f
        c = f.coming
        if c is None or c["key"] not in f.pieces:
            return None, None
        p, took = f.pieces[c["key"]], max(0.0, now - c["at"])
        kind = {"video": "video", "web": "web"}.get(p["type"], "photo" if p["type"] != "scene" else "loop" if p.get("loop") else "live")
        done = round(min(0.99, took / max(0.001, c["seconds"])), 3)
        left = max(0, int(round(c["seconds"] - took)))
        return ({"key": p["key"], "name": p["name"], "kind": kind, "progress": done, "startedAt": int(c["at"]), "seconds": int(took),
                 "placeholder": False},
                {"id": "build", "what": kind, "label": "Preparing", "name": p["title"], "since": int(c["at"]), "seconds": int(took),
                 "progress": done, "estimateSeconds": int(round(c["seconds"])), "remainingSeconds": left, "key": p["key"],
                 "moment": False})

    def media(self, now):
        f = self.f
        pool, resting = f.wall_pieces()
        names = [n for n in (f.gallery_name(s) for s in f.selected) if n in f.all_defs()]
        o = {"rotationAssets": len(pool), "screenOn": f.screen_on, "playlistFallback": False, "whenFallback": None, "resting": resting,
             "guests": [], "playlist": {"selected": list(f.selected), "playlists": names, "intervalMinutes": f.interval(),
                                        "shuffle": f.effective_mode() != "off", "shuffleMode": f.effective_mode(), "shuffleGlobal": f.mode},
             "nextRotationInSeconds": -1, "transition": {"mode": "auto", "ms": 600, "played": len(f.shown_round), "active": None},
             "building": self.building(now)[0], "move": f.move_json()}
        p = f.pieces.get(f.current)
        if p is not None:
            game = f.fake["game"] if p.get("games") else None
            hold = {} if f.show_for is not None else f.hold_json(p).get("hold") or {}
            left = max(0, int(round(f.next_at - now)))
            if game:                            # as asked for, and its clock stands still: a picture of it is the same every time
                o["game"] = {"games": game["games"], "done": game["done"], "leftSeconds": game["leftSeconds"], "minSeconds": 60,
                             "capInSeconds": 1800, "estimated": game["leftSeconds"] is not None}
            elif "games" in hold:
                one = max(1.0, (f.next_at - f.up_since) / hold["games"])
                over = min(hold["games"] - 1, int((now - f.up_since) / one))
                o["game"] = {"games": hold["games"], "done": over, "leftSeconds": int(max(0, f.up_since + one * (over + 1) - now)),
                             "minSeconds": 60, "capInSeconds": left + 600, "estimated": over == hold["games"] - 1}
            if "game" not in o:
                o["nextRotationInSeconds"] = left
            elif o["game"]["estimated"] and o["game"]["done"] == o["game"]["games"] - 1:
                o["nextRotationInSeconds"] = o["game"]["leftSeconds"]
            if "game" in o and p.get("arcade"):
                o["game"]["stalls"] = 0
            o["current"] = self.current()
        key, source = f.up_next()
        o["upNext"] = dict(f.brief(key), galleryName=f.gallery_of(key) or f.pieces[key]["album"], source=source,
                           medium=f.medium(f.pieces[key])) if key in f.pieces else None
        o["history"] = {"back": max(0, f.pos + (1 if f.next_coming() else 0)), "forward": max(0, len(f.seen) - 1 - f.pos)}
        if f.fake["notice"]:
            o["notice"] = dict(f.fake["notice"])
        if p is not None:
            o["scene"] = p["title"]
            if p["type"] == "video":
                o["video"] = {"path": p["name"], "width": 1080, "height": 1920, "fps": 30.0, "decoded": 300, "shown": 299, "queued": 2,
                              "error": None}
            elif p["type"] == "web":
                o["web"] = {"url": "https://example.org/weather", "refreshSeconds": 600, "rendered": True, "ageSeconds": 60,
                            "nextRefreshInSeconds": 540, "backend": "webkit", "renderMs": 900, "error": None, "pending": False}
        return o

    # ---- the whole state

    @staticmethod
    def pixel_mode(f):
        return dict({"enabled": FILTER[f.filter]["family"] == "pixel", "cols": 54, "rows": 96, "mode": f.last_pixel()}, **dict(
            LOOK, overrides={}, videos="thumbnail", nativeMax=256, look=None, looks=[], density=54))

    def pixel(self):
        f, n, now = self.f, self.f.note, time.time()
        o = {"active": n is not None}
        if n is not None:
            o.update(width=54, height=96, dwell=n["dwell"], remainingSeconds=max(0, int(n["until"] - now)) if n["until"] else -1,
                     text=n["text"], refresh=False, style=n["style"], effect=n["effect"], frames=1)
        own = self.filter_now() if f.current else None
        temporary = own is not None and own["scope"] != "wall"
        o.update(mode=self.pixel_mode(f), look=None, density=54, densityChoices=DENSITIES,
                 notes={"style": f.note_style, "effect": f.note_effect}, temporary=temporary)
        if temporary:
            o["effective"] = {"look": own["id"], "enabled": own["family"] == "pixel", "mode": f.last_pixel()}
        o["filter"] = own or {"id": f.filter, "name": FILTER[f.filter]["name"], "family": FILTER[f.filter]["family"], "scope": "wall"}
        o["render"] = {"frames": 900, "expectedMs": 33, "meanIntervalMs": 33, "maxIntervalMs": 35, "lateFrames": 0, "meanCompositeMs": 7,
                       "maxCompositeMs": 9, "fps": 30.0, "backend": "native", "gcSettleMs": None, "timing": {"kind": None}}
        o["usage"] = USAGE["pixel"]
        return o

    def ambient(self):
        f = self.f
        return {"available": True, "raw": 420, "smoothed": 418, "panelBrightness": f.brightness, "appliedBrightness": f.brightness,
                "settings": dict(f.ambient)}

    def app(self, port):
        f = self.f
        o = {"version": VERSION, "debug": False, "tsPlayer": False, "webPort": port, "webPorts": [port], "trustedNetwork": True,
             "uptimeSeconds": int(time.time() - f.started), "lastError": "", "pinSet": f.fake["pin"] is not None, "name": f.name,
             "setupPending": False, "needsConfirm": sum(1 for p in f.pieces.values() if p.get("needsConfirm"))}
        if f.fake["can"] is not None:
            o.update(id="eo2-1a2b", can=list(f.fake["can"]))
        return o

    def clock(self):
        return {"set": True, "source": "ntp", "time": utc(time.time()), "floor": utc(DAY0)}

    def state(self, port):
        f, now = self.f, time.time()
        device = {"manufacturer": "Electric Objects", "model": "EO2", "android": "linux-chroot", "platform": "EO2/linux"}
        capabilities = {"lightSensor": True, "screenBrightness": True, "brightnessButton": True, "powerButton": True,
                        "panelBacklight": True, "panelEnabled": f.screen_on, "pixel": True, "screenToggleKeyCode": -1}
        network = {"available": True, "wifi": {}}
        if f.starting():
            return self.state_starting(port, device, capabilities, network)
        lt, part, today = time.localtime(now), f.part_now(), datetime.date.today()
        build = self.building(now)[1]
        music = f.fake["music"]
        track = {"source": "push", "room": "Kitchen", "state": "playing", "kind": "music", "title": "Slow train home", "artist": "The Test "
                 "Tones", "album": "Samples", "series": "", "subtitle": "", "year": None, "durationSeconds": 214, "positionSeconds": 61,
                 "headline": "Slow train home", "hasArt": False, "ageSeconds": 2}
        pixel, media = self.pixel(), self.media(now)
        return {
            "device": device, "capabilities": capabilities, "pixel": pixel, "ambient": self.ambient(), "app": self.app(port),
            "clock": self.clock(), "buttons": {"available": True},
            "config": {"backends": [{"id": "local", "type": "local", "enabled": True, "albums": list(f.selected), "valid": True,
                                     "host": "library"}],
                       "host": "", "intervalMinutes": f.interval_min, "quietHours": list(f.quiet_hours), "timezone": "", "pixel": pixel["mode"],
                       "filter": {"id": "" if f.filter == "original" else f.filter, "last": f.last_filter, "adjust": {}, "cacheMB": 160},
                       "ambient": dict(f.ambient), "notes": {"style": f.note_style, "effect": f.note_effect}, "mqttHost": ""},
            "network": network, "media": media, "library": self.stats(),
            "web": {"renderer": "auto", "active": "local", "available": True, "reason": "", "renders": 1, "errors": 0, "lastError": "",
                    "queue": 0, "rendering": None},
            "sources": [], "update": {"state": "available" if f.fake["update"] else "up-to-date", "available": f.fake["update"] is not None,
                                      "version": f.fake["update"], "installed": VERSION, "checkedAt": int(f.started)},
            "telemetry": {"fps": 30.0, "web": {"connections": {"active": 1, "peak": 2, "refused": 0, "limit": 48},
                                               "heavy": {"waiting": 0, "served": 0, "refused": 0},
                                               "sends": {"slow": [], "slowCount": 0, "cut": 0, "active": 0}},
                          "stalls": {"count": 0, "longestMs": 0, "last": None, "now": None}},
            "world": {"time": time.strftime("%H:%M", lt), "date": time.strftime("%a %d %b", lt).upper(), "tz": "UTC", "timeSynced": True,
                      "location": None, "phase": "day", "sunrise": "06:30", "sunset": "18:30", "sunEstimated": True, "moon": "full",
                      "weather": {"available": False, "stale": False, "condition": None, "text": None, "temp": None, "hi": None, "lo": None,
                                  "unit": "C", "ageSeconds": None, "error": "no location set"}, "light": None, "vars": {},
                      "status": {"enabled": True, "lastFetch": None, "failures": 0, "error": None}},
            "moments": {"next": None, "active": None},
            "when": {"clockSet": True, "part": {"id": part["id"], "name": part["name"], "until": part["to"]} if part else None,
                     "season": SEASONS[today.month], "weekday": today.weekday(), "fallback": None, "resting": media["resting"],
                     "occasions": [o["id"] for o in f.occasions_list() if o["inForce"]]},
            "nowPlaying": {"enabled": music, "mode": "takeover", "track": track if music else None, "takeover": dict(
                {"showing": music, "suppressed": False, "count": int(music), "lastEnd": None}, **({"sinceSeconds": 60} if music else {}))},
            "progress": {"busy": build is not None, "items": [build] if build else [], "done": []},
            "memory": {"rssMB": 190.0, "availableMB": 500.0, "totalMB": 1000.0, "estimated": False},
            "emu": {"bad": 0, "still": 0, "saves": 0, "battery": 0}, "ui": "fakeframe"}

    def state_starting(self, port, device, capabilities, network):
        """The state of a frame that is not up yet: most blocks are there and empty."""
        f, now = self.f, time.time()
        since, phase = int(f.starting_from), f.starting()[1]
        return {
            "device": device, "capabilities": dict(capabilities, lightSensor=False, brightnessButton=False, powerButton=False,
                                                   panelBacklight=False),
            "pixel": {"active": False, "mode": {}, "look": None, "filter": None, "render": {}},
            "ambient": {"available": False, "raw": -1, "smoothed": -1, "panelBrightness": -1, "appliedBrightness": -1},
            "app": dict(self.app(port), uptimeSeconds=int(now - since), needsConfirm=0, starting=True, phase=phase), "clock": self.clock(),
            "buttons": {"available": False}, "config": {}, "network": network,
            "media": {"rotationAssets": 0, "screenOn": True, "playlistFallback": False, "nextRotationInSeconds": -1, "building": None,
                      "upNext": None, "history": {"back": 0, "forward": 0}, "starting": True},
            "library": {}, "web": {}, "sources": [], "update": {"state": "n/a"}, "telemetry": {"fps": 0.0}, "world": {}, "moments": None,
            "nowPlaying": None,
            "progress": {"busy": True, "items": [{"id": "start", "what": "restart", "label": "Starting", "name": phase, "since": since,
                                                  "seconds": int(now - since), "progress": None, "estimateSeconds": None,
                                                  "remainingSeconds": None}], "done": []},
            "memory": None, "ui": "fakeframe"}

    # ---- the collection

    def stats(self):
        f = self.f
        return {"files": len(f.pieces), "albums": len(f.albums), "bytes": sum(p["size"] for p in f.pieces.values()),
                "freeBytes": 3100000000, "diskBytes": 5800000000, "root": "library", "favourites": len(f.fav), "hidden": len(f.hidden),
                "needsConfirm": sum(1 for p in f.pieces.values() if p.get("needsConfirm")), "rescans": 1, "rescanning": False}

    def library(self):
        f, albums = self.f, collections.OrderedDict((a, []) for a in self.f.albums)
        for p in f.pieces.values():
            key = p["key"]
            o = {k: p[k] for k in ("key", "name", "type", "size", "mtime", "error", "title")}
            if p.get("credit"):
                o["credit"] = {k: p["credit"][k] for k in ("artist", "date", "credit", "licence", "link") if p["credit"].get(k)}
            for name, m in (("favourite", f.fav), ("less", f.less), ("hidden", f.hidden)):
                if key in m:
                    o[name] = True
            if key in f.holds:
                o["hold"] = dict(f.holds[key])
            w, src = f.when_of(key)
            if src == "piece" and p["when0"]:
                o["whenBuiltin"] = p["when0"]
            if w is not None:
                o["when"], o["whenSource"] = w, src
            if p.get("games"):
                o["games"] = True
            if p.get("needsConfirm"):
                o["needsConfirm"] = True
            if p.get("loop"):
                o["loop"] = True
            if p.get("alive"):
                o["alive"] = True
            if f.medium(p) != "still":
                o["medium"] = f.medium(p)
            if f.piece_group(p) != "pictures":
                o["wing"] = f.piece_group(p)
            if p.get("dots"):
                o["look"] = "dots"
            o.update({k: p[k] for k in ("twinOf", "layoutOf") if p.get(k) in f.pieces})
            if f.caps(p):
                o["caps"] = f.caps(p)
            albums[p["album"]].append(o)
        return {"albums": [{"name": a, "files": files} for a, files in albums.items()], "stats": self.stats(),
                "dayParts": [{k: p[k] for k in ("id", "name", "from", "to")} for p in f.parts]}

    @staticmethod
    def chips(galleries):
        out = []
        for fid, _, values, _ in FACETS:
            row = []
            for v, label in values:
                n = sum(1 for g in galleries if "%s:%s" % (fid, v) in g["tags"])
                if n:
                    row.append({"id": "%s:%s" % (fid, v), "facet": fid, "name": label, "n": n})
            if not all(c["n"] == len(galleries) for c in row):      # a chip every gallery has narrows nothing down
                out += row
        return out

    def collection(self, keys=True):
        f, on_wall = self.f, []
        chosen = [f.gallery_name(s) for s in f.selected]
        groups = {i: [] for i in f.group_ids()}
        defs = f.all_defs()
        for name in list(defs) + f.folders_shown():
            d = defs.get(name) or {}
            pieces = f.gallery_pieces(name)
            wall = name in chosen
            if not pieces and not wall and (d.get("builtin") or f.gallery_pieces(name, hidden=True)):
                continue                        # nothing to show yet, or every piece taken down
            kinds = collections.Counter(f.medium(p) for p in pieces)
            cover = [p for p in pieces if p["key"] == d.get("cover")]
            covers = [{"key": p["key"], "t": None if p["type"] == "web" else p["mtime"]}
                      for p in (cover + [p for p in pieces if p not in cover])[:4]]
            mine = bool(d.get("auto")) or not d.get("builtin")
            tags = collections.Counter(t for p in pieces for t in p["tags"])
            look = "dots" if pieces and all(p.get("dots") for p in pieces) else "full"
            g = {"name": name, "wing": f.gallery_group(name, d, pieces), "count": len(pieces),
                 "kinds": {k: kinds.get(k, 0) for k in ("still", "moving", "live")}, "covers": covers, "onWall": wall,
                 "auto": bool(d.get("auto")), "builtin": bool(d.get("builtin")), "folder": not d, "mine": mine,
                 "tags": ["src:" + ("mine" if mine else "frame"), "res:" + look] +
                 sorted(t for t, n in tags.items() if n * 4 >= len(pieces))}
            g.update({k: v for k, v in d.items() if k not in ("builtin", "auto")})
            g["wing"] = f.gallery_group(name, d, pieces)
            if keys:
                g["keys"] = [p["key"] for p in pieces]
            groups[g["wing"]].append(g)
            if wall:
                on_wall.append(name)
        shown = [p for p in f.pieces.values() if p["key"] not in f.hidden and not p.get("needsConfirm")]
        for gs in groups.values():
            gs.sort(key=lambda g: (not g["auto"], not g["builtin"]))
        every = [g for gs in groups.values() for g in gs]
        return {"wings": [dict({k: v for k, v in g.items() if k != "galleries"}, galleries=groups[g["id"]], chips=self.chips(groups[g["id"]]))
                          for g in f.groups()],
                "chips": self.chips(every), "facets": [dict({"id": i, "name": n}, **({"art": True} if art else {}))
                                                       for i, n, _, art in FACETS],
                "onWall": on_wall, "everything": not f.selected, "storage": len(f.hidden), "pieces": len(shown),
                "livePieces": sum(1 for p in shown if p["type"] in ("scene", "web")),
                "folded": sum(1 for p in shown if p.get("twinOf") in f.pieces or p.get("layoutOf") in f.pieces), "orders": ORDERS}

    def playlist(self, name, keys):
        f, d = self.f, dict(self.f.all_defs()[name])
        pieces = f.gallery_pieces(name)
        o = {"name": name}
        o.update({k: d.pop(k) for k in ("include", "exclude", "intervalMinutes", "pixelMode", "shuffle", "builtin")})
        o.update(count=len(pieces), active=name in [f.gallery_name(s) for s in f.selected], unlisted=False, hidden=False)
        wing = f.gallery_group(name, d, pieces)
        o.update(d, wing=wing, cover=d.get("cover"), look=d.get("look"))
        if keys:
            o["keys"] = [p["key"] for p in pieces]
        return o

    def playlists(self, keys):
        f = self.f
        return {"playlists": [self.playlist(n, keys) for n in f.all_defs()], "folders": list(f.albums), "selected": list(f.selected),
                "active": {"playlists": [f.gallery_name(s) for s in f.selected if f.gallery_name(s) in f.all_defs()],
                           "intervalMinutes": f.interval(), "shuffle": f.effective_mode() != "off"}, "usage": USAGE["playlists"]}

    def names(self):
        f = self.f
        o = {"albums": list(f.all_defs()) + [a for a in f.albums if a not in f.all_defs()], "playlists": list(f.all_defs()),
             "folders": list(f.albums)}
        old = {a: n for n, d in f.defs.items() for a in d.get("aka") or []}
        return dict(o, renamed=old) if old else o

    def pool(self, brief):
        got = self.f.wall_pieces()[0]
        if brief:
            return {"assets": [{k: p[k] for k in ("key", "title", "type", "mtime")} for p in got]}
        return {"assets": [{"key": p["key"], "name": p["name"], "type": "image" if p["type"] == "gif" else p["type"], "backendId": "local",
                            "album": p["album"], "title": p["title"], "mtime": p["mtime"]} for p in got]}

    def flagged(self, kind):
        f = self.f
        m = f.fav if kind == "favourites" else f.hidden
        out = []
        for key in sorted(m, key=lambda k: -m[k]):
            p = f.pieces.get(key)
            out.append({"key": key, "at": int(m[key]), "missing": p is None})
            if p is not None:
                out[-1].update(name=p["name"], album=p["album"], type="image" if p["type"] == "gif" else p["type"])
        return {kind: out, "count": len(out)}

    def flags(self, key):
        f = self.f
        return dict({"key": key, "counts": {"favourites": len(f.fav), "hidden": len(f.hidden), "looks": len(f.looks)}}, **f.flags_of(key))

    # ---- filters, notes, settings

    def filters(self):
        f, p = self.f, self.f.pieces.get(self.f.current)
        kind = f.render_kind(p) if p else None
        now = self.filter_now()
        return {"families": [dict(zip(("id", "name", "desc"), x)) for x in FAMILIES], "filters": FILTERS,
                "familyNames": {x[0]: x[1] for x in FAMILIES}, "current": f.filter, "last": f.last_filter, "onScreen": now,
                "piece": p["key"] if p else None, "pieceKind": kind,
                "effects": {i: filter_effect(i, kind or "photo") for i in FILTER},
                "pixel": {"mode": f.last_pixel(), "enabled": FILTER[f.filter]["family"] == "pixel", "overrides": {}, "params": LOOK,
                          "density": {"density": 54, "cols": 54, "rows": 96, "choices": DENSITIES, "min": 27, "max": 108},
                          "options": PIXEL_OPTIONS},
                "saved": [], "version": 2, "native": "none", "usage": USAGE["filters"]}

    def notes(self):
        f = self.f
        return {"styles": [dict(zip(("id", "name", "desc", "ink"), s)) for s in NOTE_STYLES],
                "effects": [dict(zip(("id", "name", "desc"), e)) for e in NOTE_EFFECTS], "style": f.note_style, "effect": f.note_effect,
                "usage": USAGE["notes"]}

    def schedule(self):
        f, day = self.f, self.f.part_now()
        on = [p for p in f.parts if p["enabled"]]
        t = time.localtime()
        at = t.tm_hour * 60 + t.tm_min
        edges = [(minutes(p[k]) - at) % 1440 or 1440 for p in on for k in ("from", "to")]
        return {"parts": [dict(p) for p in f.parts], "active": day["id"] if day and day["enabled"] else None,
                "dayPart": day["id"] if day else None, "applied": None, "nextBoundaryInMinutes": min(edges) if edges else None,
                "maxParts": 4, "usage": USAGE["schedule"]}

    def shuffle(self):
        f = self.f
        mode = f.effective_mode()
        return {"mode": f.mode, "effective": mode, "modes": MODES, "orders": ORDERS,
                "rotation": {"mode": mode, "cycleLength": len(f.wall_pieces()[0]), "shownThisCycle": len(f.shown_round), "groups": None},
                "stats": {"tracked": len(f.pieces), "shows": len(f.seen), "file": "library/.shown.json"}, "usage": USAGE["shuffle"]}

    def occasions(self):
        f = self.f
        return {"occasions": f.occasions_list(), "groups": [{"id": i, "name": n} for i, n in OCCASION_GROUPS], "calendar": f.calendar,
                "clockSet": True, "guests": [], "namesShown": False, "personalGuests": 0, "calendars": [], "people": []}

    def settings(self):
        """The settings the app reads, and thin blocks for the others."""
        f = self.f
        return {"libraryDir": "library", "cacheDir": "cache", "playlist": list(f.selected), "playlists": dict(f.defs),
                "playlistsInstalled": [n for n, d in f.defs.items() if d["builtin"]], "galleriesMigration": 0,
                "intervalMinutes": f.interval_min, "syncMinutes": 30, "sources": [], "shuffle": {"mode": f.mode},
                "pixel": self.pixel_mode(f), "filter": {"id": "" if f.filter == "original" else f.filter, "last": f.last_filter, "adjust": {},
                                                       "cacheMB": 160},
                "ambient": dict(f.ambient), "scenes": {"variation": "per_show", "keepSeeds": 3, "dissolveFrames": 6, "timeOfDay": True,
                                                       "arcadeSkin": "auto"},
                "transition": {"mode": "auto", "ms": 600}, "notes": {"style": f.note_style, "effect": f.note_effect},
                "display": {"renderWidth": 1920, "renderHeight": 1080, "doubleBuffer": True, "photosFullRes": True, "photoFit": "auto",
                            "photoSurround": "picture", "livingPhotos": True, "device": "none"},
                "web": {"ports": [8080], "port": 8080, "bind": "127.0.0.1", "extraHosts": list(f.extra_hosts), "playlistBackendId": "local",
                        "renderer": "auto", "remoteRenderer": "", "renderTimeout": 60.0, "pinSet": f.fake["pin"] is not None,
                        "pin": "***" if f.fake["pin"] else ""},
                "quietHours": list(f.quiet_hours), "schedule": [dict(p) for p in f.parts], "moments": [], "calendar": f.calendar,
                "calendars": [], "timezone": "", "tz": "", "name": f.name,
                "setup": {"done": True, "postponed": False, "steps": {}, "finishedAt": ""}, "prebuildScenes": True,
                "update": {"check": True}, "sourceTypes": [], "orders": ORDERS,
                "arcadeSkins": [{"id": "auto", "name": "Automatic (by the game's system)"}]}

    def clip(self, key, wall, allowed):
        f, p = self.f, self.f.pieces.get(key)
        if p is None:
            return None
        o = {"key": key, "moves": f.medium(p) != "still" and p["type"] != "web" or bool(p.get("alive")), "clip": None}
        if not allowed or not o["moves"]:
            return o
        on_wall = key == f.current
        if wall and not on_wall:
            return dict(o, again=5)
        name, data = clip_of(p)
        if key not in f.filmed and (on_wall or p["type"] == "video"):       # the question makes the frame film it
            f.filmed.add(key)
            return dict(o, again=8 if on_wall else 5)
        if data is not None:
            o["clip"] = {"url": "/clip.webp?key=%s&v=%s" % (quote(key), name), "ms": CLIP_MS, "loops": 4, "bytes": len(data),
                         "pixel": bool(p.get("dots")), "box": None, "mask": None}
            if wall and p.get("dots"):
                o["clip"].update(dot_mask(*p["dots"]))
        return o


def dot_mask(cols, rows, width=270, height=480):
    """Where the dots of a clip with one pixel a dot lie on the preview (None: all over it), and what makes dots of them: a white picture of
    round dots, as a data URL, that is multiplied into the enlarged clip."""
    cell = min(width // cols, height // rows)
    w, h = cell * cols, cell * rows
    dot = [[0] * cell for _ in range(cell)]
    for i in range(cell * cell * 16):           # each pixel by 16 points: within 0.42 of a cell from its middle, or in the dark between
        x, y = (i % (cell * 4) + 0.5) / 4, (i // (cell * 4) + 0.5) / 4
        dot[int(y)][int(x)] += 16 if (x / cell - 0.5) ** 2 + (y / cell - 0.5) ** 2 < 0.42 ** 2 else 2
    lines = [b"".join(bytes([min(255, v)] * 3) for v in line) * cols for line in dot]
    box = [round(v, 5) for v in ((width - w) / 2.0 / width, (height - h) / 2.0 / height, w / float(width), h / float(height))]
    return {"box": None if box == [0, 0, 1, 1] else box,
            "mask": "data:image/png;base64," + base64.b64encode(png(w, h, b"".join(lines) * rows)).decode()}


def clip_of(p):
    """(name, bytes) of a piece's moving preview; the name changes with its content."""
    data = read_picture("%s-clip.webp" % p["pic"]) if p.get("clip") else None
    return (hashlib.sha1(data).hexdigest()[:16], data) if data is not None else (None, None)


def cartridge_name(c):
    """The same after every start, where the id is another one."""
    return hashlib.sha1(("cartridge " + c["title"]).encode()).hexdigest()[:16]


def all_clips(f):
    """{key: (version, bytes, whether its pictures are the cells of a grid)}, of the pieces and of the cartridges."""
    out = {}
    for key, p in f.pieces.items():
        name, data = clip_of(p)
        if data is not None:
            out[key] = (name[:8], data, bool(p.get("dots")))
    cabinet = next((p for p in f.pieces.values() if p.get("arcade")), None)
    for c in CARTRIDGES if cabinet and not f.fake["noCartridges"] else []:
        if "clip" in c:
            name, data = clip_of({"pic": c["clip"], "clip": True})
            out["%s@%s" % (cabinet["key"], cartridge_name(c))] = (name[:8], data, c["clip"] == "boats")
    return out


# ---- the routes --------------------------------------------------------------------------------------------------------------------

FRAME = None            # the one Frame of this program
GET, POST = {}, {}


def route(table, *paths):
    def put(fn):
        for p in paths:
            table[p] = fn
        return fn
    return put


def bad_method(words):
    def answer(h, f, q):
        raise Refused(words, 405)
    return answer


for _path, _words in (("/filter", "POST /filter?id=&scope=wall|gallery|piece&target="), ("/look", "POST /look?key=&look="),
                      ("/hold", "POST /hold?key=&loops=N|seconds=N|games=N (none: the gallery's time)"),
                      ("/favourite", "POST /favourite?key=&on=1|0"), ("/hide", "POST /hide?key=&on=1|0"),
                      ("/less", "POST /less?key=&on=1|0"), ("/occasions/skip", "POST /occasions/skip?id=<occasion>[&undo=1]")):
    GET[_path] = bad_method(_words)


@route(GET, "/health")
def _health(h, f, q):
    h.send(200, "text/plain", "ok")


@route(GET, "/state")
def _state(h, f, q):
    h.json(Documents(f).state(h.server.server_address[1]), cache="no-store")


# (the simple reads: a document as it is)
for _path, _make in (("/pool", lambda d, q: d.pool(q.get("brief") == "1")), ("/albums", lambda d, q: d.names()),
                     ("/playlists", lambda d, q: d.playlists(q.get("keys") in ("1", "true"))), ("/filters.json", lambda d, q: d.filters()),
                     ("/notes", lambda d, q: dict(d.notes(), pages=[])), ("/schedule", lambda d, q: d.schedule()),
                     ("/shuffle", lambda d, q: d.shuffle()), ("/occasions", lambda d, q: d.occasions()),
                     ("/settings.json", lambda d, q: d.settings()), ("/favourites", lambda d, q: d.flagged("favourites")),
                     ("/hidden", lambda d, q: d.flagged("hidden")), ("/ambient", lambda d, q: d.ambient()), ("/pixel", lambda d, q: d.pixel()),
                     ("/arcade/play", lambda d, q: d.f.arcade_json()),
                     ("/arcade/cartridges", lambda d, q: dict(d.f.arcade_json(), cartridges=d.f.cartridges()) if any(
                         p.get("arcade") for p in d.f.pieces.values()) else {"ok": True, "cartridges": []}),
                     ("/playlist", lambda d, q: {"backends": [{"id": "local", "enabled": True, "albums": list(d.f.selected)}],
                                                 "usage": USAGE["playlist"]})):
    GET[_path] = (lambda make: lambda h, f, q: h.json(make(Documents(f), q)))(_make)


@route(GET, "/collection.json")
def _collection(h, f, q):
    h.json_cached(Documents(f).collection(q.get("keys") not in ("0", "false")))


@route(GET, "/library.json")
def _library(h, f, q):
    h.json_cached(Documents(f).library())


@route(GET, "/when")
def _when(h, f, q):
    if not q.get("key"):
        raise Refused("key required (GET /when?key=local:<Album>/<file>)")
    h.json(f.when_json(q["key"]))


# ---- pictures

def picture_of(p, size):
    """The WebP of a piece: "" (540 x 960), "-m" (270 x 480) or "-s" (169 x 300); an uploaded picture is its own."""
    if p is None:
        return None
    if p["data"] is not None:
        return p["data"] if p["type"] in ("image", "gif") else read_picture("pending.webp")
    return read_picture("%s%s.webp" % (p["pic"], size)) if p["pic"] else None


KEY_PLAIN = "".join(chr(c) for c in range(0x21, 0x7f) if chr(c) != "%")     # what the header X-EO2-Key leaves as it is


def picture_type(data):
    return "image/png" if data[:4] == b"\x89PNG" else "image/webp" if data[8:12] == b"WEBP" else "image/gif" if data[:3] == b"GIF" else \
        "image/jpeg"


def being_drawn(f, key):
    """How many seconds a piece's thumbnail still takes; 0 when it is there. The time runs from its first request."""
    p, seconds = f.pieces.get(key), f.fake["pendingThumbs"]
    if p is None or not (seconds or p["slowThumb"]):
        return 0
    until = f.pending.setdefault(key, time.time() + (seconds or 4.0))
    if not seconds and until - time.time() > 4.0:       # "true" was taken back
        return 0
    return max(0.0, until - time.time())


@route(GET, "/thumb")
def _thumb(h, f, q):
    p = f.pieces.get(q.get("key"))
    large = "large" in (f.fake["can"] or []) and p is not None and q.get("f") == "webp" and q.get("s") == "960"
    if large and not h.has_pin(f, q):
        return h.pin_required()
    large = large and p["type"] == "image"      # for the others it is the thumbnail, and no larger one follows
    data = picture_of(p, "" if large else "-s")
    if data is None:
        return h.send(404, "text/plain", "no thumbnail")
    if large and p["key"] not in f.enlarged:    # made when it is asked for the first time
        f.enlarged.add(p["key"])
        small = picture_of(p, "-s") or read_picture("pending.webp")
        return h.send(200, picture_type(small), small, cache="no-store", extra={"Retry-After": "2", "X-EO2-Thumb": "pending"})
    wait = being_drawn(f, p["key"])
    if wait:
        return h.send(200, "image/webp", read_picture("pending.webp"), cache="no-store",
                      extra={"Retry-After": str(max(5, min(120, int(wait)))), "X-EO2-Thumb": "pending"})
    h.picture(data, '"%d-%d"' % (p["mtime"], len(data)), "max-age=31536000, immutable" if q.get("t") else "max-age=3600")


def pack_order(f):
    """The pieces of the soft pictures' pack: what hangs, the covers of each gallery, the games, the rest."""
    hangs = [f.pieces[f.current]] if f.current in f.pieces else []
    covers = [p for name in list(f.all_defs()) + f.folders_shown() for p in f.gallery_pieces(name)[:4]]
    games = [p for p in f.pieces.values() if p.get("games")]
    seen = set()
    return [p for p in hangs + f.wall_pieces()[0] + covers + games + list(f.pieces.values()) if not (p["key"] in seen or seen.add(p["key"]))]


def pack_of(f):
    """The whole pack: "EO2PACK1", the number of records, and of each piece the hash of its key, its time and its picture."""
    records, hashes = [], set()
    for p in pack_order(f):
        name = hashlib.sha1(p["key"].encode("utf-8")).digest()[:8]
        data = read_picture(p["pic"] + "-xs.webp") if p["pic"] and p["data"] is None else None
        if data is None or name in hashes or (p["slowThumb"] or f.fake["pendingThumbs"]) and (
                p["key"] not in f.pending or being_drawn(f, p["key"])):
            continue
        hashes.add(name)
        records.append(name + struct.pack(">IH", int(p["mtime"]), len(data)) + data)
    for at in range(f.fake["packMore"] if records else 0):
        records.append(hashlib.sha1(b"more %d" % at).digest()[:8] + records[at * 7 % len(hashes)][8:])
    return b"EO2PACK1" + struct.pack(">I", len(records)) + b"".join(records)


@route(GET, "/pictures.pack")
def _pack(h, f, q):
    if "pack" not in (f.fake["can"] or []):
        return h.send(404, "text/plain", "not found")
    # As the real one does for some minutes after a change.
    f.old_pack = (f.old_pack or pack_of(f)) if f.fake["packStays"] else None
    data = f.old_pack or pack_of(f)
    name, start = hashlib.sha1(data).hexdigest()[:16], q.get("from") or ""
    start = int(start) if q.get("v") == name and start.isdigit() and int(start) < len(data) else 0
    etag = '"%s"' % name
    if etag in [x.strip() for x in (h.headers.get("If-None-Match") or "").split(",")]:
        return h.not_changed(etag, "no-store")
    h.trickle(data[start:], {"ETag": etag, "X-EO2-Pack": name, "X-EO2-Pack-From": str(start), "X-EO2-Pack-Size": str(len(data))})


def file_of(p):
    """(bytes, content type) of a piece's file: made up for a scene and a page, the largest there is for a sample picture."""
    ext = os.path.splitext(p["name"])[1].lower()
    if p["data"] is not None:
        kinds = {".mp4": "video/mp4", ".m4v": "video/mp4", ".mov": "video/quicktime", ".webm": "video/webm", ".py": "text/plain; charset=utf-8",
                 ".json": "application/json; charset=utf-8", ".png": "image/png", ".gif": "image/gif", ".webp": "image/webp",
                 ".jpg": "image/jpeg", ".jpeg": "image/jpeg"}
        return p["data"], kinds.get(ext, "application/octet-stream")
    if ext == ".py":
        same = [n for _, _, n, _, _, _ in PIECES if n.split("#")[0] == p["name"]]
        return ('"""%s: a scene of the pretend frame."""\n\n' % p["title"] + "".join(
            "\ndef %s(t):\n    return []\n" % n.split("#")[1] for n in same)).encode(), "text/plain; charset=utf-8"
    if ext == ".json":
        page = {"name": p["title"], "url": "https://example.org/weather", "refreshSeconds": 600, "width": 1080, "height": 1920, "enabled": True}
        return json.dumps(page, indent=2).encode(), "application/json; charset=utf-8"
    if p["pic"] is None:
        return b"not a picture", {".png": "image/png"}.get(ext, "image/jpeg")
    data = clip_of(p)[1] if p["type"] == "video" else read_picture(p["pic"] + ".webp")
    return data, picture_type(data)


@route(GET, "/file")
def _file(h, f, q):
    p = f.pieces.get(q.get("key"))
    if p is None:
        return h.send(404, "text/plain", "not found")
    data, ctype = file_of(p)
    more, status, size = {"Accept-Ranges": "bytes"}, 200, len(data)
    m = re.match(r"^bytes=(\d*)-(\d*)$", (h.headers.get("Range") or "").strip())
    if (h.headers.get("Range") or "").strip().startswith("bytes="):
        if not m or not (m.group(1) or m.group(2)):
            raise Refused("bad Range header")
        a = int(m.group(1)) if m.group(1) else max(0, size - int(m.group(2)))
        b = min(size - 1, int(m.group(2))) if m.group(1) and m.group(2) else size - 1
        if a >= size or a > b:
            return h.send(416, "text/plain", "range not satisfiable", extra={"Content-Range": "bytes */%d" % size})
        data, status = data[a:b + 1], 206
        more["Content-Range"] = "bytes %d-%d/%d" % (a, b, size)
    more["Content-Disposition"] = 'inline; filename="%s"' % p["name"].encode("ascii", "replace").decode().replace('"', "_")
    h.send(status, ctype, data, cache="max-age=60", extra=more, plain=True)


@route(GET, "/cover")
def _cover(h, f, q):
    shape = q.get("shape") if "coverrow" in (f.fake["can"] or []) else None
    if shape not in (None, "row"):
        return h.send(400, "text/plain", "shape: row, or none for the square of four")
    keys = [q.get("k%d" % i) for i in range(3 if shape else 4)]
    if shape:
        keys = [k for k in keys if k]
    if not keys or not all(keys):
        return h.send(400, "text/plain", "one to three keys: k0..k2" if shape else "four keys: k0..k3")
    pieces = [f.pieces.get(k) for k in keys]
    if any(p is None or picture_of(p, "-s") is None for p in pieces):
        return h.send(404, "text/plain", "no thumbnail")
    data, wait = (cover_row if shape else cover_picture)([p["pic"] for p in pieces]), max(being_drawn(f, k) for k in keys)
    if wait:
        return h.send(200, "image/png", data, cache="no-store",
                      extra={"Retry-After": str(max(5, min(120, int(wait)))), "X-EO2-Thumb": "pending"})
    h.picture(data, '"c-%s"' % hashlib.sha1("|".join([shape or ""] + keys).encode()).hexdigest()[:16],
              "max-age=31536000, immutable" if q.get("t") else "max-age=3600")


@route(GET, "/preview.png")
def _preview(h, f, q):
    """What the wall shows. Without the server change "sharp" never more than 270 across."""
    try:
        w = int(q.get("w") or 270)
    except ValueError:
        w = 270
    sharp, p, key = "sharp" in (f.fake["can"] or []), f.pieces.get(f.current), None
    if not f.screen_on:
        data = png(270, 480, bytes(270 * 480 * 3))
    elif f.fake["notice"]:
        data = read_picture("pending.webp")
    elif f.note is not None:
        data = read_picture("note-%s.webp" % f.note["style"])
    elif f.fake["music"]:
        data = read_picture("paper-m.webp")
    else:
        data = picture_of(p, "" if sharp and w > 270 else "-m") or read_picture("pending.webp")
        key = f.current if p is not None and not p["error"] else None
    h.send(200, picture_type(data), data, cache="no-store",
           extra={"X-EO2-Key": urllib.parse.quote(key, safe=KEY_PLAIN)} if sharp and key and q.get("w") else None)


@route(GET, "/clip.json")
def _clip_json(h, f, q):
    o = Documents(f).clip(q.get("key"), q.get("wall") == "1", h.has_pin(f, q)) if q.get("key") else None
    if o is None:
        return h.send(404, "text/plain", "no such piece" if q.get("key") else "no clip")
    h.json(o, cache="no-store")


@route(GET, "/clip.webp")
def _clip(h, f, q):
    name, data, _ = all_clips(f).get(q.get("key"), (None, None, None))
    if data is None:
        return h.send(404, "text/plain", "no clip")
    # (/clip.json has a longer name for the same one)
    h.picture(data, '"%s"' % name, "private, max-age=31536000, immutable" if (q.get("v") or "")[:8] == name else "private, no-cache")


@route(GET, "/clips.json")
def _clips(h, f, q):
    if "clips" not in (f.fake["can"] or []):
        return h.send(404, "text/plain", "not found")
    h.json_cached({"clips": {key: [name, len(data), CLIP_MS, int(cells)] for key, (name, data, cells) in all_clips(f).items()}})


@route(GET, "/filter/preview.webp")
def _filter_preview(h, f, q):
    data = read_picture("filter-%s.webp" % q["id"]) if q.get("id") in FILTER else None
    if data is None:
        return h.send(404, "text/plain", "unknown filter")
    h.picture(data, '"%s"' % hashlib.sha1(data + (q.get("k") or "").encode()).hexdigest()[:16], "max-age=86400" if q.get("k") else "no-cache")


@route(GET, "/notes/preview.webp")
def _note_preview(h, f, q):
    style, effect = note_choice(q.get("style") or f.note_style, q.get("effect") or f.note_effect, "bad preview")
    h.send(200, "image/webp", read_picture("note-%s.webp" % style), cache="max-age=120",
           extra={"X-EO2-Note": "%s/%s/%s" % (style, effect, "dots" if q.get("dots") == "1" else "full")})


# ---- changes to the wall

@route(GET, "/control")
@route(POST, "/control")
def _control(h, f, q):
    action, once = q.get("action"), q.get("once")
    if once and once in f.once:                 # the same tap sent again, its answer was lost on the way
        h.repeated = True
        return h.json(f.once[once])
    fired, move = control(f, action, q)
    o = {"ok": fired, "action": action, "fired": fired}
    if fired and action in QUEUED_ACTIONS and f.starting():
        o["queued"] = True
    if move:
        o["move"] = move
    if once:
        f.once[once] = o
        while len(f.once) > 64:
            f.once.popitem(last=False)
    h.changed = fired
    h.json(o)


def control(f, action, q):
    """(whether it was done, what an answer says of the move)."""
    if action == "next":
        key, to = f.take_next()
        return True, f.ask_move("next", key, to)
    if action in ("previous", "prev", "back"):
        if f.next_coming():
            return True, f.stay()
        at = f.at()
        to = f.pos if at is None else at - 1    # (from a piece on its way back to the one that hangs)
        if to < 0 or not f.seen:
            return False, None
        return True, f.ask_move("previous", f.seen[to], to)
    if action in ("skipnext", "skip_next"):
        key, source = f.up_next()
        if key is None or source == "history" or q.get("key") not in (None, "", key):
            return False, None
        f.queue.pop(0)
        f.shown_round.add(key)
        return True, None
    if action == "screen":
        if "on" in q and "screen" in (f.fake["can"] or []) and q["on"] not in ("1", "0"):
            raise Refused("on: 1 (the screen on) or 0 (off); without it the screen is turned over")
        wanted = truth(q["on"]) if q.get("on") not in (None, "") and "screen" in (f.fake["can"] or []) else None

        def turn():
            on = not f.screen_on if wanted is None else wanted
            if on and not f.screen_on:
                f.next_at = time.time() + f.hold_seconds()
            f.screen_on = on
        f.later.append((time.time() + LATER_S, turn))
        return True, None
    if action == "brightness":
        level = next((b for b in (25, 50, 75, 100) if b > f.brightness), 25)
        try:
            level = max(0, min(100, int(float(q["level"])))) if q.get("level") else level
        except ValueError:
            return False, None
        f.brightness, f.ambient["autoBrightness"] = level, False
        return True, None
    if action == "autobrightness":
        f.ambient["autoBrightness"] = not f.ambient["autoBrightness"]
        return True, None
    if action == "shuffle":
        f.mode, f.queue = "shuffle" if f.mode == "off" else "off", []
        return True, None
    if action in ("filter", "pixel"):
        plain = f.filter == "original" or (action == "pixel" and FILTER[f.filter]["family"] != "pixel")
        set_wall_filter(f, (f.last_pixel() if action == "pixel" else f.last_filter) if plain else "original")
        return True, None
    return False, None


@route(GET, "/show")
@route(POST, "/show")
def _show(h, f, q):
    key, seed = q.get("key"), q.get("seed")
    if seed and not re.match(r"^\d{1,18}$", seed):
        raise Refused("seed must be a non-negative integer")
    if not f.screen_on:
        raise Refused("the screen is off", 404)
    f.piece(key)
    seconds = q.get("seconds") if "showfor" in (f.fake["can"] or []) else None      # (a frame without it does not know the word)
    if seconds is not None and not (re.match(r"^\d{1,6}$", seconds) and 10 <= int(seconds) <= 86400):
        raise Refused("seconds must be a whole number from 10 to 86400 (a day)")
    msg = "showing " + key + (" seed %s" % seed if seed else "") + (" for %d s" % int(seconds) if seconds else "")
    move = f.ask_move("show", key, None, f.fake["failShow"], None, int(seconds) if seconds else None)
    f.fake["failShow"] = None
    if f.starting():
        return h.ok(msg + " once the frame has started (kept until then)", queued=True, move=move)
    h.ok(msg, move=move)


@route(POST, "/arcade/play")
def _arcade_play(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    if not q.get("id"):
        raise Refused("id required (GET /arcade/cartridges)")
    arcade = next((p for p in f.pieces.values() if p.get("arcade")), None)
    if arcade is None:
        raise Refused("There is no arcade on this frame.", 404)
    cart = next((c for c in f.cartridges() if c["id"] == str(q["id"])), None)
    if cart is None:
        raise Refused("That cartridge is not on the frame any more.", 404)
    if cart["state"] in ("nocore", "fault"):
        raise Refused("It cannot run: the frame has no core for its system." if cart["state"] == "nocore" else
                      "It is left out for a while after a fault.", 409)
    if not f.screen_on:
        raise Refused("The frame's screen is off.", 409)
    f.cart_ask = {"id": cart["id"], "state": "asked", "msg": ""}
    f.ask_move("show", arcade["key"], None, f.fake["failShow"], f.cart_ask)
    f.fake["failShow"] = None
    h.json(dict(f.arcade_json(), msg="the arcade plays it now", **({"queued": True} if f.starting() else {})))


# ---- notes

def note_choice(style, effect, what="notes"):
    for v, known, word in ((style, NOTE_STYLES, "note style"), (effect, NOTE_EFFECTS, "note effect")):
        ids = [k[0] for k in known]
        if v not in ids:
            raise Refused("%s: unknown %s %r (one of %s)" % (what, word, v, ", ".join(ids)))
    return style, effect


@route(POST, "/notes")
def _notes_post(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    f.note_style, f.note_effect = note_choice(q.get("style") or f.note_style, q.get("effect") or f.note_effect)
    h.json(dict(Documents(f).notes(), ok=True, msg="notes: effect %s, style %s" % (f.note_effect, f.note_style)))


@route(POST, "/pixel")
def _pixel_post(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    if "text" not in q:
        raise Refused("no frame data: expected rows, hex, rgb or text")
    text = str(q["text"]).strip()
    if not text:
        raise Refused("text is empty")
    style, effect = note_choice(q.get("style") or f.note_style, q.get("effect") or f.note_effect)
    try:
        dwell = 60 if q.get("dwell") in (None, "") else max(0, int(float(q["dwell"])))
    except (TypeError, ValueError):
        raise Refused("dwell must be a number of seconds")
    f.note = {"text": text, "style": style, "effect": effect, "dwell": dwell, "until": time.time() + dwell if dwell else 0}
    h.ok("pixel: text 54x96 dwell=%d %s/%s" % (dwell, style, effect), width=54, height=96, dwell=dwell)


@route(GET, "/pixel/clear")
@route(POST, "/pixel/clear")
def _pixel_clear(h, f, q):
    if f.note is None:
        return h.ok("no pixel frame was showing")
    note = f.note

    def clear():
        if f.note is note:                      # (not one that was sent since)
            f.note, f.next_at = None, max(f.next_at, time.time() + 1)
    f.later.append((time.time() + LATER_S, clear))
    h.ok("pixel cleared", move=f.ask_move("clear", f.current, f.pos))


@route(POST, "/nowplaying/dismiss")
def _dismiss(h, f, q):
    def leave():
        f.fake["music"] = False
        f.next_at = max(f.next_at, time.time() + 1)
    f.later.append((time.time() + LATER_S, leave))
    h.ok("back to the wall")


# ---- what is said about a piece

@route(POST, "/favourite", "/less", "/hide")
def _flag(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    key, on = q.get("key"), truth(q.get("on"), True)
    if not key:
        raise Refused("key required")
    if key not in f.pieces and key not in f.hidden:
        raise Refused("no such item in the library", 404)
    mine, other, words = {"/favourite": (f.fav, f.less, ("added to favourites", "removed from favourites")),
                          "/less": (f.less, f.fav, ("less of this: it comes up half as often", "back to its usual share")),
                          "/hide": (f.hidden, {}, ("hidden: it will not be shown again", "shown again"))}[h.route_path]
    h.changed = on != (key in mine)
    if on:
        mine.setdefault(key, time.time())
        other.pop(key, None)
    else:
        mine.pop(key, None)
    if h.changed:
        f.wall_changed(keep=f.fake["can"] is not None)
    h.ok(words[0 if on else 1], **Documents(f).flags(key))


@route(POST, "/hold")
def _hold(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    if not q.get("key"):
        raise Refused("key required")
    p, hold = f.piece(q["key"]), clean_hold(q)
    f.holds.pop(p["key"], None)
    if hold:
        f.holds[p["key"]] = hold
    if p["key"] == f.current:
        f.show_for = None
        f.next_at = f.up_since + f.hold_seconds()
    o = dict({"key": p["key"], "hold": None, "holdSource": None, "holdText": ""}, **f.hold_json(p))
    o["sceneHold"] = p.get("sceneHold")
    src = o["holdSource"]
    h.ok("shows for the gallery's time" if not o["hold"] else "shows for " + o["holdText"] +
         ("" if src == "piece" else " (the scene's own length)"), **o)


def wall_filter_id(v):
    v = str(v or "").strip()
    if v and v not in FILTER:
        raise Refused("unknown filter %r: original, a filter id (GET /filters.json) or a saved look" % v)
    return v


def set_wall_filter(f, fid):
    f.filter = fid or "original"
    if f.filter != "original":
        f.last_filter = f.filter


@route(POST, "/look")
def _look(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    p, fid = f.piece(q.get("key")), wall_filter_id(q.get("look"))
    f.looks.pop(p["key"], None)
    if fid:
        f.looks[p["key"]] = fid
    h.ok("look %s tied to the piece" % fid if fid else "look cleared: the piece follows the frame's look", key=p["key"], **f.flags_of(p["key"]))


@route(POST, "/filter")
def _filter(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    scope, target = q.get("scope") or "wall", q.get("target") or q.get("key") or q.get("gallery")
    fid, more = wall_filter_id(q.get("id")), {}
    if scope == "wall":
        set_wall_filter(f, fid)
    elif scope == "gallery":
        name = f.gallery_name(target)
        if name is None:
            raise Refused("no gallery named %r" % (target or ""), 404)
        if name not in f.defs:                  # a folder gets a definition of its own with its first setting
            f.defs[name] = f.clean_def({"include": [name]})
        f.defs[name].pop("look", None)
        if fid:
            f.defs[name]["look"] = fid
        more = {"gallery": name, "look": fid or None}
    elif scope == "piece":
        p = f.piece(target or f.current)
        f.looks.pop(p["key"], None)
        if fid:
            f.looks[p["key"]] = fid
        more = {"key": p["key"], "look": fid or None}
    else:
        raise Refused("scope must be wall, gallery or piece")
    h.json(dict(Documents(f).filters(), ok=True, **more))


@route(POST, "/filter/toggle")
def _filter_toggle(h, f, q):
    set_wall_filter(f, f.last_filter if f.filter == "original" else "original")
    h.json(dict(Documents(f).filters(), ok=True))


@route(POST, "/when")
def _when_post(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    if not q.get("key"):
        raise Refused("key required")
    p = f.piece(q["key"])
    if "when" in q:
        w = f.clean_when(q["when"])
    elif truth(q.get("clear")):
        w = None
    elif truth(q.get("always")):
        w = {}
    else:
        w = f.clean_when({k: q[k] for k in ("parts", "dates", "weekdays") if q.get(k) not in (None, "")})
        if not w:
            raise Refused("POST /when?key=&parts=<ids>&dates=<days>&weekdays=<0-6> | always=1 | clear=1")
    f.whens.pop(p["key"], None)
    if w is not None:
        f.whens[p["key"]] = w
    f.queue = []
    o = f.when_json(p["key"])
    h.ok("plays: %s%s" % (o["text"], "" if o["source"] in ("piece", None) else " (the %s's own)" % o["source"]), **o)


# ---- galleries

@route(POST, "/playlist")
def _playlist_post(h, f, q):
    """A list with a | in it is cut at the |, else at the commas. A name nobody knows is kept, as the real one does."""
    raw = q.get("albums") or ""
    names = [n.strip() for n in raw.split("|" if "|" in raw else ",") if n.strip()]
    f.selected, f.queue = [f.gallery_name(n) or n for n in names], []
    f.wall_changed()
    h.ok("playlist: %s" % (names if names else "everything"))


@route(POST, "/playlists")
def _playlists_post(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    name, old = str(q.get("name") or "").strip(), f.gallery_name(q.get("oldName")) if q.get("oldName") else None
    if not name:
        raise Refused("name required")
    if len(name) > 60:
        raise Refused("name longer than 60 characters")
    if "|" in name or "," in name:
        raise Refused("name must not contain | , or control characters")
    same = next((n for n in f.defs if n.lower() == name.lower()), None)
    old = old if old in f.defs else same
    if same and same != old:
        raise Refused("a playlist named %r already exists" % same)
    before = f.defs.get(old)
    d = f.clean_def({k: v for k, v in q.items() if k not in ("name", "oldName", "builtin", "aka")}, before)
    if old and old.lower() != name.lower():     # the old name still opens it; what hangs and the parts of the day follow
        d["aka"] = ([old] + [a for a in d.get("aka") or [] if a.lower() not in (old.lower(), name.lower())])[:8]
        f.selected = [name if s == old else s for s in f.selected]
        for p in f.parts:
            p["playlist"] = name if p["playlist"] == old else p["playlist"]
    if old:
        f.defs = collections.OrderedDict((name, d) if n == old else (n, x) for n, x in f.defs.items())
    else:
        f.defs[name] = d
    f.queue = []
    f.wall_changed()
    h.ok("playlist %s saved" % name, playlist=Documents(f).playlist(name, True))


def delete_playlist(h, f, q):
    if not q.get("name"):
        raise Refused("name required")
    name = f.gallery_name(q["name"])
    if name not in f.defs:
        raise Refused("no playlist named %r" % q["name"], 404)
    del f.defs[name]
    f.selected, f.queue = [s for s in f.selected if s != name], []
    f.wall_changed()
    h.ok("playlist %s deleted" % name, name=name)


POST["/playlists/delete"] = delete_playlist


@route(POST, "/shuffle")
def _shuffle_post(h, f, q):
    mode = dict(q, **h.body_json(forms=True)).get("mode") or "toggle"
    if mode == "toggle":
        mode = "shuffle" if f.mode == "off" else "off"
    if mode not in MODES:
        raise Refused("mode must be one of %s (or toggle)" % ", ".join(MODES))
    f.mode, f.queue = mode, []
    h.json(dict(Documents(f).shuffle(), ok=True, msg="shuffle: %s" % mode))


# ---- settings

@route(POST, "/settings.json")
def _settings_post(h, f, q):
    """The keys the app sends (name, intervalMinutes, quietHours, web.extraHosts, web.pin); the others are read over."""
    o = h.body_json()
    web = o.get("web") if isinstance(o.get("web"), dict) else {}
    pin = web.get("pin")
    if pin not in (None, "", "***") and not re.match(r"^\d{4,12}$", str(pin)):
        raise Refused("the PIN has 4 to 12 digits")
    if "intervalMinutes" in o:
        try:
            f.interval_min = max(1, int(o["intervalMinutes"]))
        except (TypeError, ValueError):
            raise Refused("intervalMinutes must be a number")
        f.next_at = time.time() + f.hold_seconds()
    if "quietHours" in o:
        v = o["quietHours"]
        f.quiet_hours = [x.strip() for x in v.split("\n") if x.strip()] if isinstance(v, str) else [str(x) for x in v or []]
    if "extraHosts" in web:
        f.extra_hosts = [str(x).strip().lower() for x in web["extraHosts"] or [] if str(x).strip()]
    if pin is not None and pin != "***":
        f.fake["pin"] = str(pin) or None
    if "name" in o:
        f.name = str(o["name"])
    h.json(Documents(f).settings())


@route(POST, "/schedule")
def _schedule_post(h, f, q):
    """Replaces all parts. Read as JSON whatever the Content-Type says, also a bare list, as the real one does."""
    try:
        o = json.loads(h.body().decode("utf-8"))
    except ValueError:
        raise Refused("invalid JSON body")
    parts = o.get("parts") if isinstance(o, dict) else o
    if not isinstance(parts, list) or not all(isinstance(p, dict) for p in parts):
        raise Refused("schedule: a list of parts expected")
    if len(parts) > 4:
        raise Refused("schedule: at most 4 parts")
    out = []
    for i, p in enumerate(parts):
        try:
            a, b = ["%02d:%02d" % divmod(minutes(p.get(k)), 60) for k in ("from", "to")]
        except Refused as e:
            raise Refused("schedule: " + e.msg)
        out.append({"id": str(p.get("id") or "part%d" % (i + 1)), "name": str(p.get("name") or "Part %d" % (i + 1)), "from": a, "to": b,
                    "playlist": str(p.get("playlist") or ""), "pixelMode": p.get("pixelMode"), "displayMode": str(p.get("displayMode") or ""),
                    "filter": str(p.get("filter") or ""), "screen": str(p.get("screen") or ""), "enabled": truth(p.get("enabled"))})
    f.parts = out
    h.json(dict(Documents(f).schedule(), ok=True, msg="schedule saved"))


@route(POST, "/ambient")
def _ambient_post(h, f, q):
    q = dict(q, **h.body_json(forms=True))
    for short, name in (("min", "minBrightness"), ("max", "maxBrightness"), ("dark", "darkRaw"), ("bright", "brightRaw"),
                        ("interval", "intervalSeconds")):
        v = q.get(short, q.get(name))
        if v not in (None, ""):
            try:
                f.ambient[name] = int(float(v))
            except (TypeError, ValueError):
                raise Refused("%s must be a number" % name)
    auto = q.get("auto", q.get("autoBrightness"))
    if auto not in (None, ""):
        f.ambient["autoBrightness"] = truth(auto)
    h.json(Documents(f).ambient())


@route(POST, "/occasions")
def _occasions_post(h, f, q):
    o = h.body_json()
    for k, kind in (("keep", list), ("edits", dict), ("skip", list)):
        if isinstance(o.get(k), kind):
            f.calendar[k] = o[k]
    h.json(dict(Documents(f).occasions(), ok=True, msg="occasions saved"))


@route(POST, "/occasions/skip")
def _occasions_skip(h, f, q):
    o = next((o for o in f.occasions_list() if o["id"] == q.get("id")), None)
    if o is None:
        raise Refused("unknown occasion %r" % (q.get("id") or ""), 404)
    key, undo = "%s@%s" % (o["id"], o["day"]), truth(q.get("undo"))
    f.calendar["skip"] = [s for s in f.calendar["skip"] if s != key] + ([] if undo else [key])
    h.json(dict(Documents(f).occasions(), ok=True, msg="occasions saved"))


# ---- the library

KINDS = {".jpg": "image", ".jpeg": "image", ".png": "image", ".webp": "image", ".bmp": "image", ".gif": "gif", ".mp4": "video", ".m4v": "video",
         ".mov": "video", ".webm": "video", ".mkv": "video"}


@route(POST, "/upload")
def _upload(h, f, q):
    data, ctype = h.body(), h.headers.get("Content-Type") or ""
    once = q.get("once") if "uploadonce" in (f.fake["can"] or []) else None
    if once and not re.fullmatch(r"[A-Za-z0-9_-]{8,64}", once):
        raise Refused("once must be 8 to 64 letters, digits, - or _")
    if once and once in f.upload_once:
        h.repeated = True
        return h.json(f.upload_once[once])
    if h.cut and "uploadonce" in (f.fake["can"] or []):
        h.close_connection = True
        raise Refused("the upload was cut before its end: nothing was saved, send it again")
    album, files = q.get("album") or "Uploads", []
    if ctype.lower().startswith("multipart/form-data"):
        fields, files = multipart(data, ctype)
        album = fields.get("album") or album
    elif q.get("name"):
        files = [(os.path.basename(q["name"]), data)]
    if not files:
        raise Refused("send multipart/form-data or ?name=<file> with the raw body")
    album = re.sub(r"[/\\\0]", "_", album).strip(". ") or "Uploads"
    saved, failed, confirm = [], [], []
    for name, body in files:
        ext, code = os.path.splitext(name)[1].lower(), name.lower().endswith((".py", ".web.json"))
        if ext in (".heic", ".heif"):
            failed.append({"file": name, "error": "%s photos are not supported. Upload with the photo picker of this page (iPhone converts "
                           "to JPEG), or set Settings > Camera > Formats > Most Compatible." % ext[1:].upper()})
        elif code and not f.fake["pin"]:
            failed.append({"file": name, "error": CODE_NEEDS_PIN})
        elif not code and ext not in KINDS:
            failed.append({"file": name, "error": "unsupported file type"})
        else:
            stem, n = os.path.splitext(name)[0], 1
            while "local:%s/%s" % (album, name) in f.pieces:        # never over another file: a second one of the name gets -2
                n += 1
                name = "%s-%d%s" % (stem, n, ext)
            more = {"error": "needs your OK", "needsConfirm": True} if code else None
            kind = "web" if name.lower().endswith(".web.json") else "scene" if code else KINDS[ext]
            title = re.sub(r"[_\-]+", " ", os.path.splitext(name)[0]).strip()
            saved.append(f.add(None, album, name, kind, title[:1].upper() + title[1:], time.time(), more, body))
            confirm += [saved[-1]] if code else []
    f.albums.sort(key=str.lower)
    f.queue = []
    h.changed = bool(saved)
    if not saved:
        why = failed[0]["error"]
        return h.json({"ok": False, "msg": why if len(failed) == 1 else "nothing saved: " + why, "saved": [], "failed": failed,
                       "album": album, "needsConfirm": []}, 403 if why == CODE_NEEDS_PIN else 415)
    o = {"ok": True, "msg": "saved %d file(s)" % len(saved), "saved": saved, "failed": failed, "album": album, "needsConfirm": confirm}
    if once:
        f.upload_once[once] = o
    h.json(o)


@route(POST, "/library/delete")
def _delete(h, f, q):
    if q.get("key") not in f.pieces:
        raise Refused("not found", 404)
    for key in [k for k in f.pieces if k.split("#")[0] == q["key"].split("#")[0]]:     # the file goes, with every scene in it
        f.forget(key)
    f.wall_changed(keep=True)
    h.ok("deleted")


@route(POST, "/library/move")
def _move(h, f, q):
    p = f.pieces.get(q.get("key"))
    if p is None or not q.get("album"):
        raise Refused("not found", 404)
    album = re.sub(r"[/\\\0]", "_", q["album"]).strip(". ") or "Uploads"
    tail = p["key"].split("/", 1)[1]
    base, new, n = os.path.splitext(tail), "local:%s/%s" % (album, tail), 1
    while new in f.pieces:
        n += 1
        new = "local:%s/%s-%d%s" % (album, base[0], n, base[1])
    old = p["key"]
    f.pieces = collections.OrderedDict((new if k == old else k, v) for k, v in f.pieces.items())
    for m in (f.fav, f.less, f.hidden, f.looks, f.holds, f.whens, f.pending):
        if old in m:
            m[new] = m.pop(old)
    p.update(key=new, album=album, name=new.split("/", 1)[1].split("#")[0])
    f.albums = sorted(set(f.albums) | {album}, key=str.lower)
    f.seen = [new if k == old else k for k in f.seen]
    f.current = new if f.current == old else f.current
    f.wall_changed(keep=True)
    h.ok("moved", key=new)


# ---- the server --------------------------------------------------------------------------------------------------------------------

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version, sys_version = "eo2web/0.3", ""
    disable_nagle_algorithm = True
    timeout = 15                                # as the real one: an idle connection is closed

    def log_message(self, *a):
        pass

    # ---- answers

    def send(self, status, ctype, body, cache=None, extra=None, plain=False):
        body = body.encode("utf-8") if isinstance(body, str) else body
        self.status = status
        if self.drop_answer:                    # the change is made; whoever asked will never know
            self.status = None
            return self.hang_up()
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        if not plain and status == 200 and len(body) > 1024 and ctype.startswith(("text/", "application/json")) and \
                "gzip" in (self.headers.get("Accept-Encoding") or ""):
            body = gzip.compress(body, 5)
            self.send_header("Content-Encoding", "gzip")
            self.send_header("Vary", "Accept-Encoding")
        self.send_header("Content-Length", str(len(body)))
        if cache:
            self.send_header("Cache-Control", cache)
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def trickle(self, body, extra):
        """The head of an answer; its body goes out when the lock is free again, or everybody would wait for a slow one."""
        self.status = 200
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for k, v in extra.items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.rest = body

    def send_rest(self, f):
        """What `trickle` left, as fast as "packSpeed" is at each moment, and no further than "packCut" lets it."""
        body, self.rest = self.rest, None
        with f.lock:
            cut = f.fake["packCut"]
            if cut:
                body = body[:cut["after"]]
                f.fake["packCut"] = dict(cut, times=cut["times"] - 1) if cut["times"] > 1 else None
        while body:
            speed = f.fake["packSpeed"]
            n = max(1, int(speed / 10)) if speed else len(body)
            self.wfile.write(body[:n])
            body = body[n:]
            if speed and body:
                time.sleep(0.1)
        if cut:
            self.wfile.flush()
            self.hang_up()

    def json(self, o, status=200, cache=None, extra=None):
        self.send(status, "application/json", json.dumps(o), cache, extra)

    def ok(self, msg, **more):
        self.json(dict({"ok": True, "msg": msg}, **more))

    def picture(self, data, etag, cache):
        """A picture with an ETag: 304 when the one who asks has it."""
        if etag in [x.strip() for x in (self.headers.get("If-None-Match") or "").split(",")]:
            return self.not_changed(etag, cache)
        self.send(200, picture_type(data), data, cache, {"ETag": etag})

    def json_cached(self, o):
        body = json.dumps(o)
        etag = '"j-%s"' % hashlib.sha1(body.encode()).hexdigest()[:16]
        if etag in [x.strip() for x in (self.headers.get("If-None-Match") or "").split(",")]:
            return self.not_changed(etag, "no-cache")
        self.send(200, "application/json", body, "no-cache", {"ETag": etag})

    def not_changed(self, etag, cache):
        self.status = 304
        self.send_response(304)
        self.send_header("ETag", etag)
        self.send_header("Cache-Control", cache)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def drain(self):
        """Reads past a body that was refused, so that the answer arrives: a connection closed with bytes unread is reset."""
        left, end = int(self.headers["Content-Length"]), time.time() + 5
        while left > 0 and time.time() < end:
            got = self.rfile.read(min(left, 65536))
            left -= len(got) or left

    def hang_up(self):
        """Closes the connection without an answer, as a link that broke does."""
        self.close_connection = True
        try:
            self.connection.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    # ---- the request

    def body(self):
        """The body, read once."""
        if self.body_bytes is None:
            n = self.headers.get("Content-Length")
            if n is None and self.route_path == "/upload":
                self.close_connection = True
                raise Refused("uploads need a Content-Length (chunked bodies are not accepted)", 411)
            n = int(n) if n and n.strip().isdigit() else 0
            limit = FRAME.fake["maxUploadMB"] * 1024 * 1024 if self.route_path == "/upload" else 4 * 1024 * 1024
            if n > limit:
                self.close_connection = True    # not read: it must not be taken for the next request
                raise Refused("upload too large: %d MB, the limit is %d MB (web.maxUploadMB in the config)" % (n >> 20, limit >> 20)
                              if self.route_path == "/upload" else "request body too big (max %d KB)" % (limit // 1024), 413)
            self.body_bytes = self.read_body(n)
            self.cut = len(self.body_bytes) < n
        return self.body_bytes

    def read_body(self, n):
        """As much of n bytes as arrives before the connection ends or stands still."""
        got = []
        while n > 0:
            try:
                got.append(self.rfile.read1(min(n, 65536)))
            except (ConnectionError, socket.timeout, TimeoutError):
                break
            if not got[-1]:
                break
            n -= len(got[-1])
        return b"".join(got)

    def body_json(self, forms=False):
        """The body as a dict: JSON only with its Content-Type, a form where one is taken."""
        body = self.body()
        if not body.strip():
            return {}
        ct = (self.headers.get("Content-Type") or "").split(";")[0].strip().lower()
        if ct == "application/json":
            try:
                o = json.loads(body.decode("utf-8"))
            except ValueError:
                raise Refused("invalid JSON body")
            if not isinstance(o, dict):
                raise Refused("JSON object expected")
            return o
        if ct in ("", "text/plain") and body.lstrip().startswith(b"{"):
            raise Refused("JSON bodies need Content-Type: application/json", 415)
        if forms and ct in ("application/x-www-form-urlencoded", ""):
            return dict(urllib.parse.parse_qsl(body.decode("utf-8", "replace"), keep_blank_values=True))
        raise Refused("send JSON with Content-Type: application/json" + (" (or a form)" if forms else ""), 415)

    # ---- the gates

    def own_name(self, f, host):
        """Is `host` (from a Host or Origin header) a name of this frame?"""
        h = host.strip().lower()
        h = h[1:h.find("]")] if h.startswith("[") else h.rsplit(":", 1)[0] if h.count(":") == 1 else h
        h = h.rstrip(".")
        private = re.match(r"^(127|10|192\.168|172\.(1[6-9]|2\d|3[01])|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])|169\.254)\.[\d.]+$", h)
        if h in f.extra_hosts or (private and "anyhost" in (f.fake["can"] or [])):
            return True
        if f.fake["unknownName"]:
            return False
        return h in ("localhost", "127.0.0.1", "::1", "eo2.local", socket.gethostname().lower()) or \
            re.match(r"^eo2-[0-9a-z]{4}\.local$", h) is not None or h == str(self.connection.getsockname()[0])

    def has_pin(self, f, q):
        pin = f.fake["pin"]
        cookie = "eo2auth=" + hashlib.sha256(("eo2" + str(pin)).encode()).hexdigest()
        given = self.headers.get("X-EO2-PIN") or (q.get("pin") if self.command in ("GET", "HEAD") else None)
        return pin is None or given == pin or cookie in (self.headers.get("Cookie") or "")

    def gate(self, f, path, q, changing):
        """Everything that may stand before a route, in the real server's order. True: go on."""
        host = self.headers.get("Host")
        if f.hit("busy", path, self.command == "GET" and path in HEAVY_GETS):
            self.json({"ok": False, "busy": True, "msg": "the frame is busy, retry in a moment"}, 503, "no-store", {"Retry-After": "2"})
            return False
        if host is not None and not self.own_name(f, host):
            self.json({"ok": False, "msg": "the name %r is not one of this frame's names: open it as http://eo2.local:8080 or by its "
                       "address (a reverse proxy: add the name to web.extraHosts in the config)" % host.strip(), "host": host.strip()}, 421)
            return False
        if changing:
            origin = (self.headers.get("Origin") or "").strip()
            if origin and (origin == "null" or not self.own_name(f, urllib.parse.urlsplit(origin).netloc)):
                self.json({"ok": False, "msg": "cross-site request refused (Origin %s)" % origin, "origin": origin}, 403)
                return False
            if (self.headers.get("X-Requested-With") or "").strip().lower() != "eo2" and self.headers.get("X-EO2-PIN") is None:
                self.json({"ok": False, "msg": CSRF_MSG, "header": "X-Requested-With: eo2"}, 403)
                return False
        if not f.takes_commands() and path not in STARTING_OK:
            self.json({"ok": False, "starting": True, "busy": True, "msg": "the frame is starting (%s), retry in a moment" % f.starting()[1]},
                      503, None, {"Retry-After": "2"})
            return False
        if (changing or path in PROTECTED_GETS or path.startswith("/admin/")) and not self.has_pin(f, q):
            self.pin_required()
            return False
        return True

    def pin_required(self):
        self.json({"ok": False, "msg": "PIN required", "login": "/login"}, 401, None, {"X-EO2-Login": "/login"})

    # ---- one request

    def bad_link(self, f, path, method):
        """(seconds to wait, whether the request is lost). By the seed and by how often this path was asked for, so that the order in
        which requests of several connections arrive does not matter."""
        n = f.asked[(method, path)] = f.asked.get((method, path), 0) + 1
        r = random.Random("%d %s %s %d" % (f.fake["seed"], method, path, n))
        wait, lost = r.uniform(*f.fake["delay"]), r.random() < f.fake["loss"]
        if not lost:
            lost = f.hit("silent", path)
        return wait, lost or time.time() < f.gone_until

    def handle_one(self):
        u = urllib.parse.urlsplit(self.path)
        path, q = u.path, dict(urllib.parse.parse_qsl(u.query, keep_blank_values=True))
        self.route_path, self.body_bytes, self.status, self.drop_answer = path, None, None, False
        self.cut, self.rest = False, None
        self.changed, self.repeated = None, False
        f = FRAME
        if path in ("/_test", "/_test/log"):
            return self.test_route(f, path)
        method = "GET" if self.command == "HEAD" else self.command
        changing = (method != "GET" and path not in ("/login", "/logout")) or path in CHANGING_GETS
        entry = {"method": self.command, "path": path, "query": q, "status": None, "changed": False}
        with f.lock:
            f.log.append(entry)
            wait, lost = self.bad_link(f, path, method)
        if wait:
            time.sleep(wait)
        if lost:
            return self.hang_up()
        try:
            if method != "GET":
                self.body()                     # outside the lock: a slow upload must not stop the others
        except Refused as e:
            body_error = e
        else:
            body_error = None
        with f.lock:
            f.tick()
            try:
                if self.gate(f, path, q, changing):
                    if body_error is not None:
                        raise body_error
                    fn = {"GET": GET, "POST": POST}.get(method, {}).get(path)
                    if method == "DELETE":
                        fn = {"/pixel": _pixel_clear, "/playlists": delete_playlist, "/library/delete": _delete}.get(path)
                    if path == "/login" and method == "POST":
                        fn = login
                    if fn is None:
                        self.send(405 if method == "DELETE" else 404, "text/plain", "method not allowed" if method == "DELETE" else "not found")
                    else:
                        # (a change that is refused below is answered after all: there is nothing to be lost)
                        lose = f.fake["lose"]
                        self.drop_answer = lose is not None and (lose["path"] == path if lose["path"] else changing)
                        try:
                            fn(self, f, q)
                        except (ConnectionError, socket.timeout, TimeoutError):     # nobody waits for the answer any more
                            self.close_connection, self.status = True, None
                        if self.drop_answer:
                            f.hit("lose", path, changing)
                        entry["changed"] = changing and not self.repeated and self.changed is not False
                        f.tick()
            except Refused as e:
                self.drop_answer = False
                self.json(dict({"ok": False, "msg": e.msg}, **e.more), e.status)
            entry["status"] = self.status
        if self.rest is not None:
            self.send_rest(f)
        if body_error is not None and body_error.status == 413 and self.status == 413:
            self.wfile.flush()
            self.drain()

    def test_route(self, f, path):
        """/_test and /_test/log: outside of every gate and condition."""
        try:
            with f.lock:
                if path == "/_test/log":
                    return self.json({"requests": f.log}, cache="no-store")
                if self.command == "POST":
                    try:
                        o = json.loads(self.body().decode("utf-8") or "{}")
                    except ValueError:
                        o = None
                    if not isinstance(o, dict):
                        raise Refused("a JSON object expected")
                    f.set_conditions(o)
                f.tick()
                self.json(dict({"ok": True}, **f.fake), cache="no-store")
        except Refused as e:
            self.json({"ok": False, "msg": e.msg}, e.status)

    def guarded(self):
        try:
            self.handle_one()
        except (ConnectionError, socket.timeout, TimeoutError):
            self.close_connection = True

    do_GET = do_HEAD = do_POST = do_DELETE = guarded


def login(h, f, q):
    """The PIN page's form: a cookie, or 401; after five wrong ones within five minutes 429."""
    q, now = dict(q, **h.body_json(forms=True)), time.time()
    f.wrong_pins = [t for t in f.wrong_pins if now - t < 300]
    if len(f.wrong_pins) >= 5 and now - f.wrong_pins[-1] < 60:
        return h.send(429, "text/html; charset=utf-8", "too many wrong PINs")
    if f.fake["pin"] is not None and q.get("pin") != f.fake["pin"]:
        f.wrong_pins.append(now)
        return h.send(401, "text/html; charset=utf-8", "wrong PIN")
    cookie = "eo2auth=%s; Path=/; HttpOnly; SameSite=Strict" % hashlib.sha256(("eo2" + str(f.fake["pin"])).encode()).hexdigest()
    h.send(303, "text/html; charset=utf-8", "", extra={"Location": "/app", "Set-Cookie": cookie})


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    request_queue_size = 48

    def server_bind(self):                      # (HTTPServer looks its own name up, which can take seconds on a Mac)
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]

    def handle_error(self, request, client_address):
        if not isinstance(sys.exc_info()[1], ConnectionError):
            http.server.HTTPServer.handle_error(self, request, client_address)


def number_or_range(s):
    a, _, b = s.partition("-")
    return [float(a), float(b or a)]


def main():
    global FRAME
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1", help="the address to listen on (tests only)")
    ap.add_argument("--port", type=int, default=8080, help="0: a free one; it is printed")
    ap.add_argument("--pin")
    ap.add_argument("--delay", type=number_or_range, metavar="S[-S]")
    for k in ("loss", "gone", "starting", "pending-thumbs", "build", "interval", "pack-speed"):
        ap.add_argument("--" + k, type=float)
    for k in ("silent", "lose", "busy"):
        ap.add_argument("--" + k, metavar="[/PATH=]N")
    for k in ("seed", "max-upload-mb", "pack-cut", "pack-more"):
        ap.add_argument("--" + k, type=int)
    for k in ("fail-show", "note", "update", "can"):
        ap.add_argument("--" + k)
    for k in ("unknown-name", "game", "notice", "music", "no-cartridges", "empty", "paintings", "pack-stays"):
        ap.add_argument("--" + k, action="store_true", default=None)
    ap.add_argument("--groups", choices=sorted(GROUPS))
    a = ap.parse_args()
    given = {re.sub(r"_(.)", lambda m: m.group(1).upper(), k).replace("Mb", "MB"): v for k, v in vars(a).items()
             if k not in ("host", "port") and v is not None}
    FRAME = Frame(given)
    server = Server((a.host, a.port), Handler)
    print("pretend frame on http://%s:%d" % (a.host, server.server_address[1]), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
