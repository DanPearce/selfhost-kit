# 04. Alerts and monitoring

Server alerts cover failed deploys, failed backups and missed backups. An outside monitor can catch a server or network outage.

## Set up email

Use a mail transport with a `sendmail` command on the server. For a fresh Debian install, one option is `msmtp-mta` with an authenticated SMTP relay. Follow [the msmtp configuration guide](https://marlam.de/msmtp/msmtp.html#Examples) and your relay’s instructions for TLS. Keep any relay credentials in a root-only configuration file on the server.

Install the alert helper from this checkout:

```bash
sudo apt -y install python3 &&
sudo test -x /usr/sbin/sendmail &&
sudo install -d -m 0700 /etc/selfhost-kit &&
sudo install -m 0755 scripts/selfhost-alert.py /usr/local/bin/selfhost-alert &&
sudo touch /etc/selfhost-kit/alert.conf &&
sudo chmod 0600 /etc/selfhost-kit/alert.conf &&
sudoedit /etc/selfhost-kit/alert.conf
```

Expect the editor to open. Add one `NAME=value` line each for `ALERT_FROM` and `ALERT_TO`. Use a sender accepted by the relay and your monitoring inbox as the recipient. Use `ALERT_TO=off` to disable sending.

```bash
sudo /usr/local/bin/selfhost-alert --test
```

Expect `Alert submitted.` and a message titled `Selfhost Kit test alert` in the recipient's inbox. The status shows that the mail transport accepted the message. Check the inbox to verify delivery.

## Monitor the app from outside

Choose a service that can check a page body or health endpoint from a different network. Substitute your domain before running:

```bash
curl --fail --silent --show-error --max-time 15 https://notes.example.com/health/
```

Expect HTTP success and `{"status":"ready"}`. Set up a GET monitor for that URL and alert when the expected content is missing. Some apps handle HEAD differently, so verify which request the monitor sends. On a disposable setup, stop and restart the web service and confirm the outside monitor sends both notices.
