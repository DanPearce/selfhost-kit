# 09. Lessons and common problems

- **Piping over SSH.** Load the key into the agent first and use `BatchMode=yes`, so SSH fails instead of prompting while reading piped input.
- **Diagnostic output.** Request specific settings or counts. Cloud-init user data and bootstrap logs can include credentials. Rotate any credential that appears in a log or message.
- **Public deploy output.** Capture tool output on the server. Print fixed statuses from the workflow. Keep connection details in GitHub Environment secrets.
- **Firewall direction.** Filter only inbound connections through the public interface. Test both that an outside request is blocked and that containers can still connect out. Check UDP as well as TCP.
- **Reading lists.** Process the last line even when it has no newline. Reject an empty or invalid address list and retain the last good one.
- **Restart and reboot.** Give long-running services a restart policy. If a proxy needs a fixed address, reserve it outside Docker's automatic allocation range. Reboot and check every site from outside the server.
- **Certificate checks.** Require two successfully parsed, non-empty keys before reporting that the public halves match. Prompt before reading from the clipboard so the person has time to copy the intended value.
- **Caddyfile bind mounts.** Copy new content into the existing file before reloading. Replacing the file with a rename can leave a running container attached to the old file.
- **Client addresses.** Forward client addresses only from trusted proxy ranges. Verify that an untrusted client cannot supply its own forwarded address.
- **Database changes.** Take a backup before applying migrations. An old image may need the old schema, so rehearse restoring data independently of code rollback.
- **Monitoring.** Verify a GET and its response body. A HEAD request can fail while the site is healthy.
