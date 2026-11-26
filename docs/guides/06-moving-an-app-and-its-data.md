# 06. Move an app and its data

Inventory the current app, configuration names, scheduled jobs, database version and storage. Choose a maintenance window for the final move. Keep the original service available for recovery until the new one has passed its checks.

1. Rehearse with a recent database dump in an isolated environment. Match the source PostgreSQL major version. Run migrations and test the app with restored data before touching the live service.
2. Pause writes at the source. Take a final PostgreSQL custom-format dump and move it over a verified connection. Store it outside Git and synced folders, then put an encrypted copy off the server.
3. Restore into an empty database on the new server. Use `pg_restore --exit-on-error --no-owner --no-acl` when you are migrating to new application roles. Check representative row counts and run the app's existing migrations.
4. Pass configuration through a private channel into owner-only files. If piping values over SSH, load your key into the agent first and use non-interactive SSH. Verify which configuration names are set without printing their values.
5. Switch DNS only after the new app is healthy. Check normal requests, data, background jobs, alerts and a backup restore. Retire the old app after the new service has run successfully and you can recover the data independently.

For managed PostgreSQL, follow your provider’s instructions to export a downloadable dump and check the PostgreSQL version recorded inside it. Check the old release command for work that should happen during deployment. Django migrations belong in source control. Run `migrate` during a deploy.
