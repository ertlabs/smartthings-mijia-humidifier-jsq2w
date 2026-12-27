# Mijia Smart Humidifier (Deerma JSQ2W) — SmartThings Edge Driver

A SmartThings Edge driver for the Xiaomi/Deerma humidifier (`deerma.humidifier.jsq2w`), controlled **entirely over your local network** with the MIoT protocol.

| | Without this driver | With this driver |
|---|---|---|
| In SmartThings at all | **no** | yes |
| Where control happens | Xiaomi's cloud, via the Xiaomi Home app | **your LAN, UDP port 54321** |
| Works if your internet is down | no | **yes** |
| Readings in SmartThings | **none** | temperature, humidity, tank state, water shortage, faults |
| Control from SmartThings | **none** | power, target humidity, fan level, mode, buzzer, indicator light, overwet protection |

## The problem this solves

The humidifier is a Wi-Fi device with no Matter and no Zigbee, so SmartThings cannot see it at all. The Xiaomi Home app reaches it through Xiaomi's cloud, which puts your own automations behind someone else's servers.

The device does answer on the local network over Xiaomi's MIoT protocol. That needs two things SmartThings cannot discover by itself: the device's **IP address** and its **token**. Supply those and everything runs on your LAN.

The reason to bother, beyond cutting out the cloud: this device knows when its tank is empty. Put `lowWater` in front of SmartThings and a dry tank becomes a notification instead of something you notice three days later.

## Supported device

```
Xiaomi model : deerma.humidifier.jsq2w
spec model   : deerma-jsq2w
MIoT URN     : urn:miot-spec-v2:device:humidifier:0000A00E:deerma-jsq2w:2
Protocol     : MIoT over miIO transport, UDP/54321, AES-128-CBC
```

**Check the model id before installing.** Xiaomi and Deerma reuse product names heavily, and `jsq2g`, `jsq5`, `990dw` and `ct500` are all different machines with their own property maps. Two quick ways to read the model without opening anything:

- The Xiaomi Cloud Tokens Extractor prints the model next to the token.
- Your router usually shows it in the DHCP hostname. Ours reported `deerma-humidifier-jsq2w_mibt7BE`.

If yours is not `deerma.humidifier.jsq2w`, this driver is the wrong one.

## Installation

1. Accept the channel invitation with the Samsung account that owns your hub:

   <https://bestow-regional.api.smartthings.com/invite/QG2o0wPxEl67>

2. Enroll your hub in the channel.
3. Under the enrolled hub, open **Available Drivers** and install *Mijia Smart Humidifier (Deerma JSQ2W)*.
4. Get the device's IP and token with [Xiaomi Cloud Tokens Extractor](https://github.com/PiotrMachowski/Xiaomi-cloud-tokens-extractor). Pick the same Xiaomi server region your Xiaomi Home app uses.
5. In the SmartThings app: **Add device → Scan nearby**. The driver creates one LAN device.
6. Open the new device's settings and fill in **IP Address** and **Token**.
7. Reserve the humidifier's IP in your router's DHCP. If the address changes the driver goes quiet without reporting an error.

### Building it yourself instead

```
smartthings edge:drivers:package .
smartthings edge:channels:assign <driver-id> --channel <your-channel-id>
smartthings edge:drivers:install <driver-id> --hub <your-hub-id> --channel <your-channel-id>
```

## Settings

| Preference | What it does |
|---|---|
| `IP Address` | The humidifier's address on your LAN. Reserve it in DHCP. |
| `Token` | The 32-character Xiaomi device token. Treat it like a password. |
| `Polling interval (seconds)` | How often the driver reads device state. 30–300, default 60. |
| `Create another device` | Creates a second device of the same model. Leave off unless you have two. |

## What it exposes

| Feature | Access | MIoT | Values |
|---|---:|---|---|
| Power | RW | `siid 2` / `piid 1` | on / off |
| Fault | R | `siid 2` / `piid 2` | none, insufficient water, water separation |
| Fan level | RW | `siid 2` / `piid 5` | levels 1–4 |
| Target humidity | RW | `siid 2` / `piid 6` | 40–70 %, step 1 |
| Status | R | `siid 2` / `piid 7` | idle, busy |
| Mode | RW | `siid 2` / `piid 8` | none, constant humidity |
| Humidity | R | `siid 3` / `piid 1` | % |
| Temperature | R | `siid 3` / `piid 7` | °C |
| Buzzer | RW | `siid 5` / `piid 1` | on / off |
| Indicator light | RW | `siid 6` / `piid 1` | on / off |
| Tank filled | R | `siid 7` / `piid 1` | yes / no — whether the tank holds water, **not** whether it is physically seated |
| Water shortage | R | `siid 7` / `piid 2` | yes / no |
| Overwet protection | RW | `siid 7` / `piid 6` | on / off |

Child lock is not exposed: the JSQ2W MIoT spec has no child-lock property.

Also present in the spec but not exposed by this driver: `siid 7 / piid 3` humidity-sensor fault, `piid 4` temperature-sensor fault, `piid 5` overwet-protect state (distinct from `piid 6`, the writable switch) and `piid 7` overtop-humidity.

**A naming trap.** The upstream README calls `siid 7 / piid 1` "Tank detected". The MIoT spec calls it `the-tank-filed` and types it as a bool: it reports whether the tank holds water, not whether the tank is in the machine. A tank that is seated but low reads `off` here. Do not build a "someone removed the tank" automation on it.

## Network notes

The driver runs on the hub and sends UDP straight to the humidifier, so **the two must be able to reach each other**. If your IoT devices sit on their own VLAN, the hub needs to be on that VLAN too, or inter-VLAN traffic to UDP/54321 must be allowed.

A warning worth repeating: Xiaomi devices answer the MIoT handshake reliably only from their **own subnet**. Probing one from a different VLAN can return nothing at all while the device is perfectly healthy — ICMP gets through, the MIoT probe does not. Do not read that silence as "local control is disabled". Test from a host on the same subnet.

## Custom capabilities

The ten custom capabilities live in **this account's own namespace** (`valleyresearch51028.deermaHumidifier*`), not a third party's — a driver built on someone else's custom capabilities breaks if they revise or withdraw them. Their definitions are in `capabilities/` and their presentations in `presentations/`, so the whole set can be recreated.

A custom capability needs two things: the capability itself (the data) and a *presentation* (how the app draws it). Without the presentation the SmartThings app renders nothing — the device page shows only the standard capabilities, with no error anywhere. The profile also lists, in its `deviceConfig` block, which capabilities appear on the dashboard, in the detail view and in automations.

A profile edit does not reach a device that is already paired: the device is pinned to the profile version it was created with, and the match is on the profile **name**. So a profile change that must reach paired devices needs a new profile *name* (here `…-v2`), and the driver moves the device across itself in both `init` and `infoChanged` (an installed-driver update sends `infoChanged`, not a fresh `init`).

## Credits

- **Transport** (`src/miot.lua`) is an independent implementation of Xiaomi's miIO/MIoT local protocol — the hello handshake, the 32-byte binary header, and the token-derived AES-128-CBC payload. The protocol is public and documented by projects such as [python-miio](https://github.com/rytilahti/python-miio); none of their code is used here.
- **`src/md5.lua`** is the MD5 core from [pure_lua_SHA](https://github.com/Egor-Skriptunoff/pure_lua_SHA) by Egor-Skriptunoff, MIT-licensed. The MIT notice is kept in the file header.
- The **device profile, the ten custom capabilities and `src/init.lua`** were written here from the published `deerma.humidifier.jsq2w` MIoT specification.

[wonjj6768/smartthings-miot-edge-driver](https://github.com/wonjj6768/smartthings-miot-edge-driver) also publishes a driver for this model and is worth a look. The code in this repository is an independent reimplementation: it shares none of their code and does not depend on their custom capabilities.

## Licence

MIT — see [LICENSE](LICENSE). `src/md5.lua` is MIT-licensed upstream (pure_lua_SHA) and keeps its own header notice.

Provided as is, with no warranty. The device token grants full local control of your humidifier — keep it as private as a password.
