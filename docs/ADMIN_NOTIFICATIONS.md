<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:d1c601a0b028ddf88a654732d0293953b90a795676a9e95f751ca01d851eca8e -->

# Administrator notifications

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:ef4f0be58d9eb5c6ba181267e21da97fe7e24b4bf716d0703afa955498574adf -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:cd7dd148eef03f991750b566ab85daeb345478f6c3d9b595b4a80a7c8e65745b -->

Editors can open **In-app notification** or **Push notification**. Select up to 100 users, all confirmed and unblocked users, users who signed in within 30 days, or users who joined within 30 days. Audience membership is checked when the notification is sent. Each page sends only its own channel. Enter an English title (1–80 characters) and message (1–500 characters), and optionally supply Malayalam, Hindi, Tamil or Arabic versions. The user app syncs its selected language; English is used when the user's language or a translation is unavailable. Editors provide translations.

Save private drafts and templates, send a test to one user, or schedule a notification using the computer's local time. Editors can cancel pending schedules from history. An optional action opens Tasks, Campaigns, Coin history, Support or App updates when notification shortcuts are enabled. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:fff72554cc6ebaf10a0b298fb7759a240a2fec5c83ab1abd9ed3224cebf14509 -->

History shows the latest 100 sends, including previous sends.

<!-- /coderabbit-ai-generated:v1 --> Push counts represent queued, provider-accepted and failed/unavailable device jobs; they do not confirm display on a device. Earlier sends have no job counts. Existing 72-hour inbox retention remains in effect.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

Admin-authored title and message are displayed in the user's app and in push notifications, including on the lock screen. This extends the earlier generic-only push content contract. Editors and existing MFA checks are enforced on the server; viewers and ordinary users cannot send. Requests are recorded once per editor/request ID. Retrying unchanged content on the same screen reuses the ID if the response was lost. After leaving the screen, verify activity before sending again. Existing worker retry/lease behavior may still produce duplicate device delivery.

## Rollout

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:45fbca495fbc685cc2c79f4b38e05948a69b386f8d8e9a6b48529b02d23e1c75 -->

Apply `supabase/migrations/20261111120532_admin_notifications.sql` after all earlier migrations. Its version matches the migration applied to the linked project.

<!-- /coderabbit-ai-generated:v1 --> It adds custom content, keeps the existing claim function and adds a service-only v2 claim function. Then deploy `push-delivery` with JWT verification enabled and the existing worker secrets/schedule. Distribute both updated Windows admin and Android user builds before sending messages. Older user apps do not display custom in-app message content, though phone notifications can show it. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:ef0e7d2355852f3747ffe4deae9dc948bb3ab3204d0d5a7aa965a63a63814569 -->

Keep the existing push-worker scheduler; the separate campaign scheduler only dispatches scheduled admin notifications.

<!-- /coderabbit-ai-generated:v1 -->

Run Flutter analyzer/tests, Node worker tests and the disposable PostgreSQL integration. On a physical Android device, sign in, enable notifications, send one message and one broadcast, and verify the title, content, in-app read state and behavior with push disabled. Local checks cannot establish Firebase delivery or actual device behavior.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:61ceccf02b903ec9e606b43e5c2bc7da7d191e6d2f21f3806381cc3d4996f629 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:5e1d112399ada88bd53bfb7f5785db94f3bc9c7e0f65bbb11640163b39a50766 -->

## Additional notification features

The audience controls can filter by language, recent sign-in, join date and push-enabled devices, exclude selected users, and optionally cap admin messages per user per UTC day. The cap defaults to no limit; it counts admin messages already recorded today. Advanced campaign dispatches serialize cap checks with each other, but older clients using the legacy send endpoint can race with the cap. Audience eligibility is evaluated at dispatch.

Use `{{name}}` in titles or messages to insert the recipient's name (or “there” if unavailable); the resulting text is limited to 80/500 characters. Editors can preview supplied translations, attach a PNG/JPEG up to 512 KiB, and link to a specific accessible task or campaign. Images are stored in a public bucket and must not contain confidential content. An attachment removed from a composer is not deleted from storage.

Recurring scheduled campaigns run daily or weekly until the selected end date, at fixed UTC intervals. Editing a pending occurrence replaces it atomically; cancelling it ends that recurrence. Shared templates are visible to editors but can only be changed or deleted by their owner. History can be searched and exported as CSV within its latest 100 entries. Read and action-click counts are recorded from the rollout onward; counts do not establish that a push was displayed.

### Deployment of additional features

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:4d5faef880257bb32ec5fe3f33fd452db571d5cd3435d8561ebfab09fb0d9145 -->

Apply `20261203050456_notification_insights.sql`, `20261203050508_notification_media.sql`, `20261203050521_notification_audience_rules.sql`, and `20261203050537_notification_recurrence.sql` in order, then deploy the updated `push-delivery` worker and distribute the updated admin and user applications. On 2026-12-03 these four migrations and push-delivery version 30 were deployed to project `stpxbshwdiupigymakfy`; both schedulers were active. Updated application builds and actual device delivery still need distribution and verification.

<!-- /coderabbit-ai-generated:v1 -->

## Campaign deployment

<!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:1409c595a72692b2b61033b51d5a35d5d8a67956f18ee56dce7bd0321096e9c4 -->

Apply all migrations through `20261203040047_admin_notification_campaigns.sql` before deploying the updated push worker and distributing updated admin and user apps. The migration registers a separate pg_cron job for scheduled campaigns when pg_cron is enabled. If pg_cron was enabled later, run `supabase/setup_admin_notification_schedule.sql` as the database owner. Scheduling is rejected if this job is inactive. On 2026-12-03, this migration and push-delivery version 29 were deployed to project `stpxbshwdiupigymakfy`; both the campaign scheduler and existing push scheduler were active. Actual device delivery and updated app builds still need verification and distribution.

<!-- /coderabbit-ai-generated:v1 -->

## Immediate background delivery

<!-- /coderabbit-ai-generated:v1 -->

The notification statement trigger wakes the private push worker through pg_net after queued rows are committed. One bulk notification insertion makes one wakeup, including admin broadcasts; replaying an idempotent send does not create duplicate notifications or wakeups. Vault supplies the existing URL, anon JWT and worker secret, with no client access to those values. The existing once-per-minute Cron schedule remains a retry fallback. Worker batches contain up to 100 jobs; a full batch schedules the next worker invocation through EdgeRuntime.waitUntil. Delivery is attempted promptly; network, FCM/Android permissions, connectivity and OS restrictions still control arrival time. Queue success or a worker HTTP 200 is not evidence that a device displayed the notification.

The worker sends a visible notification payload with HIGH Android priority and channel freelan_updates. The Android app creates that channel at high importance. HTTP v1 token targeting supports the app's cached FCM tokens as well as FIDs during the provider transition; do not pass legacy registration tokens in the fid field. The token field/Flutter compatibility APIs are intentionally retained while older devices migrate. Real background/terminated-state device delivery must be checked separately after installing a production-signed build and opting in. No automated test sends a message to an actual user.


<!-- /coderabbit-ai-generated:v1 -->