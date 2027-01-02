# Daily totals: what the app sends to your server

**Settings → Send daily totals** sends the totals of a day to one address you
enter (#1674, #1293). It is off by default, and each profile has its own
address. This page documents the request, so you can write a receiver for it.

## The request

```http
POST /the/path/you/entered HTTP/1.1
Content-Type: application/json; charset=utf-8
Authorization: Bearer <your secret>

{
  "version": 1,
  "date": "2026-12-24",
  "day_starts_at": "00:00",
  "energy_kcal": 1840,
  "energy_goal_kcal": 2400,
  "carbs_g": 190.0,
  "carbs_goal_g": 360.0,
  "fat_g": 58.4,
  "fat_goal_g": 66.7,
  "protein_g": 132.0,
  "protein_goal_g": 90.0,
  "water_ml": 1500
}
```

The `Authorization` header is only there if you entered a secret. The app adds
no identifier. Like any HTTP request, it carries your IP address and a
`User-Agent` naming the Dart version.

| Field | Type | Meaning |
| :-- | :-- | :-- |
| `version` | integer | `1`. Raised only if an existing field changes its meaning or goes away. New fields can appear without a new version, so ignore what you do not know |
| `date` | `yyyy-MM-dd` | The diary day the totals belong to |
| `day_starts_at` | `HH:mm` | When a diary day starts on that phone, in its local time. With `04:00`, a snack at 02:00 belongs to the day before |
| `energy_kcal` | integer | Energy eaten |
| `energy_goal_kcal` | integer or `null` | The day's goal, including activities logged in the app. What is left is this minus `energy_kcal` |
| `carbs_g`, `fat_g`, `protein_g` | number | Eaten, in grams |
| `carbs_goal_g`, `fat_goal_g`, `protein_goal_g` | number or `null` | The day's goals, in grams |
| `water_ml` | integer | Water logged, in millilitres |

Values are always in kcal, grams and millilitres, whatever units the app shows.
A goal is `null` when the app has none for that day, for example a past day on
which only water was logged.

**Workouts from Apple Health and Health Connect are not in the goals.** The app
raises a day's goals by the energy of a workout. For imported workouts this
page's goals leave that out, because nothing read from those two leaves the
phone. They are then lower than the ones the app shows. On such a day the macro
goals are worked out from the remaining energy goal and your current macro
split. Macro goals set in grams stay as they are.

**A goal made from Apple Health's active energy is not sent**
([#1756](https://github.com/simonoppowa/OpenNutriTracker/issues/1756)). On an
iPhone where that is switched on, `energy_goal_kcal` is `null` for the days
whose goal was made that way, and so are the macro goals, unless they are set in
grams.

## Store it by date: the last one replaces

**`date` is the key.** The app sends a day again whenever something in it
changes, always with the complete totals. Overwrite what you have for that
date; do not add it up. The same totals can arrive more than once, for example
when your answer got lost.

A day arrives with all totals at zero after its last entry was deleted.

If several profiles send to the same server, give each its own path or secret.
Nothing in the JSON tells them apart.

## When it is sent

- About 10 seconds after the last change to a day's meals, activities, goals or
  water, or right when you leave the app.
- Only for today and the 6 days before. Importing a backup does not send your
  history. A meal planned for a later day is sent once that day has come and you
  open the app.
- When you turn it on, and when you press **Send now**: today.
- With several profiles, today and the days before it that have entries are
  sent whenever the app starts or a profile becomes the active one, even
  without a change. Changes to a profile that is not active are not sent until
  then.
- Never while the app is closed. There is no background service.

## What to answer

Any `2xx` status means it arrived; the body is ignored. Answer within 15
seconds.

| Answer | What the app does |
| :-- | :-- |
| `2xx` | Done |
| `5xx`, `408`, `429`, a timeout, or no connection | Tries again after 30 seconds, 2 minutes and 10 minutes, while it is running |
| `3xx` | Nothing more. Redirects are not followed, so neither the totals nor the secret reach another server |
| Any other `4xx` | Nothing more |

In every case but the first the day stays marked as unsent and is tried again
after the next change, when you leave the app or open it again, or with **Send
now**. After 6 days it is dropped. The settings page shows the last success and
the last error.

## Which addresses work

The rules are those of the AI features' own server
([`plaintext_destination_guard.dart`](../lib/core/utils/plaintext_destination_guard.dart)):

- `https://` to any address, with a certificate the phone trusts. Self-signed
  certificates are refused, and there is no way to switch that off.
- `http://` only to an address in a private network: `10.x`, `172.16.x` to
  `172.31.x`, `192.168.x`, link-local, loopback, and the IPv6 equivalents. A
  name is resolved for every request, and the request goes to the address that
  was checked. Tailscale's `100.x` addresses count as public and need `https`.
- No user name or password inside the address.

With `http://` others in the same network can read the totals and the secret.
And a private address is not unique: in another network, a different device can
have the same one and would receive both. `https` avoids both problems.

## What is stored, and where

The address and the secret are in the Android Keystore / iOS Keychain. They are
not in any export the app makes. Turning the setting off, resetting the profile
or deleting it removes them from the phone. What your server has already
received stays there.

## Try it

This prints every delivery (Python 3, on a computer in your network):

```python
from http.server import BaseHTTPRequestHandler, HTTPServer

class Receiver(BaseHTTPRequestHandler):
    def do_POST(self):
        print(self.rfile.read(int(self.headers["Content-Length"])).decode())
        self.send_response(204)
        self.end_headers()

HTTPServer(("", 8080), Receiver).serve_forever()
```

Enter `http://<the computer's address>:8080/` in the app.

In Home Assistant, a webhook trigger takes the request as it is; the fields are
in `trigger.json`. Services that expect a format of their own need something in
between that translates.
