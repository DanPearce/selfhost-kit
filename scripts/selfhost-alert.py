#!/usr/bin/env python3
"""Submit a short operational alert through the server's mail transport."""

import os
import subprocess
import sys
from email.message import EmailMessage
from email.utils import formatdate
from pathlib import Path


def main():
    args = sys.argv[1:]
    if args == ["--test"]:
        subject = "Selfhost Kit test alert"
        body = "The server can send operational alerts."
    elif len(args) == 2 and args[0]:
        subject, body = args
    else:
        print("Usage: selfhost-alert subject message | --test", file=sys.stderr)
        return 64

    config = Path(os.environ.get("ALERT_CONFIG", "/etc/selfhost-kit/alert.conf"))
    try:
        settings = dict(
            (key, value)
            for line in config.read_text(encoding="utf-8").splitlines()
            for key, separator, value in [line.partition("=")]
            if separator and key in {"ALERT_FROM", "ALERT_TO"}
        )
    except (OSError, UnicodeError):
        print("Alert configuration unavailable.", file=sys.stderr)
        return 78

    sender = settings.get("ALERT_FROM")
    recipient = settings.get("ALERT_TO")
    if recipient == "off":
        print("Alerts disabled.")
        return 0
    if not sender or not recipient:
        print("Alert configuration is incomplete.", file=sys.stderr)
        return 78

    mailer = os.environ.get("SELFHOST_SENDMAIL", "/usr/sbin/sendmail")
    try:
        message = EmailMessage()
        message["From"] = sender
        message["To"] = recipient
        message["Subject"] = subject
        message["Date"] = formatdate(usegmt=True)
        message.set_content(body)
        subprocess.run(
            [mailer, "-oi", "-t"],
            input=message.as_bytes(),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=30,
            check=True,
        )
    except (OSError, ValueError, subprocess.SubprocessError):
        print("Alert delivery failed.", file=sys.stderr)
        return 75

    print("Alert submitted.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
