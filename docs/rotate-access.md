# Rotate keys and credentials

Keep an authenticated recovery path open until the replacement works. There are separate keys for signing into the server, proving the server’s identity, deploying one app and accessing backups.

## Rotate an admin SSH key

From your workstation, replace the example address and choose a new local key filename. Leave your existing admin session open:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/selfhost-vps-next &&
ssh-copy-id -i ~/.ssh/selfhost-vps-next.pub operator@192.0.2.10 &&
ssh -t -o ControlPath=none -o IdentitiesOnly=yes -o PasswordAuthentication=no \
  -i ~/.ssh/selfhost-vps-next operator@192.0.2.10 'sudo -v && echo new-key-ok'
```

Expect `new-key-ok`. In the account’s authorised keys, remove the old key by matching its public key or fingerprint. Open a fresh session with the new key after the removal. If the old key may have leaked, revoke it as soon as a verified recovery path is ready.

## Rotate a deploy key or the server’s host key

For a deploy key, register the replacement public key with the same app-specific forced command. Replace the private key in that app’s GitHub Environment secret. Verify a deployment or use the [forced command check](guides/11-auto-deploy.md#give-each-app-one-key), then remove the old authorised key.

If the server presents a new host key, verify the new fingerprint from a trusted console first. Update both your workstation’s known host entry and the app’s pinned `DEPLOY_HOST_KEY` after verification. A fresh VPS may legitimately have a new host key. Check unexpected changes before accepting them.

## Rotate storage access or encryption

Create a new storage credential scoped to the backup destination. Check that it can upload and read a test backup, then do a restore before revoking the old credential. Keep separately stored read access and encryption settings available for recovery.

A new crypt password or salt creates a different encrypted store. Set up the new crypt remote and destination, copy through the old and new crypt remotes, and verify a restore from the new destination. Retain the old credential material until every backup you still need can be recovered through the new setup.
