import json
import os
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


env = os.environ
token = env["TELEGRAM_TOKEN"].strip()
recipient = env["TELEGRAM_TO"].strip()
if not token or not recipient:
    raise SystemExit("Set both TELEGRAM_TOKEN and TELEGRAM_TO repository secrets.")

result = env["BUILD_RESULT"]
if env.get("BUILD_SUBJECT"):
    lines = [f"{env['BUILD_SUBJECT']} {result}"]
else:
    target = env["TARGET_REPOSITORY"]
    if env["TARGET_REF"]:
        target += f" @ {env['TARGET_REF']}"
    lines = [f"Windows build {result} for {target}"]
if env.get("BUILD_DETAILS"):
    lines.append(env["BUILD_DETAILS"])
for key, label in (("AUTH_RESULT", "Auth write-back"), ("REFERENCE_RESULT", "Save reference")):
    if env[key] in ("failure", "cancelled"):
        lines.append(f"{label} {env[key]}")
lines.append(f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/actions/runs/{env['GITHUB_RUN_ID']}")

data = json.dumps({
    "chat_id": recipient,
    "text": "\n".join(lines),
    "link_preview_options": {"is_disabled": True},
}).encode()
request = Request(f"https://api.telegram.org/bot{token}/sendMessage",
                  data=data, headers={"Content-Type": "application/json"})
try:
    with urlopen(request, timeout=15) as response:
        if not json.load(response).get("ok"):
            raise SystemExit("Telegram did not confirm delivery.")
except HTTPError as error:
    raise SystemExit(f"Telegram rejected the notification (HTTP {error.code}).") from None
except (URLError, OSError, ValueError):
    raise SystemExit("Unable to confirm Telegram notification delivery.") from None
