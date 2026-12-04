<!-- coderabbit-ai-generated:v1 -->

# User feature studio

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:074db9cb051eb9efc98624b0f7ab2e13439f20524f0fee58e15721c0407b202c -->

Apply `supabase/migrations/20261204060000_user_feature_studio.sql` after the earlier migrations and distribute updated Windows admin and Android user apps. On 2026-12-04, the migration was applied to project `stpxbshwdiupigymakfy` and recorded as version `20261204061803`; the hosted version differs from the local filename. Check migration history before applying it in another project. Existing global feature switches and their server-side authorization remain in place.

<!-- /coderabbit-ai-generated:v1 -->

## Controls

Editors can select several features for a transactional bulk enable or disable, <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:d18f31b5744d438f6e8d337a4f87055883bb206d186c3049a187e73a603ee46a -->

save up to 20 named snapshots of on/off and audience settings, and restore or delete snapshots. Restoring does not restore pending schedules or reward amounts.

<!-- /coderabbit-ai-generated:v1 --> A manual, bulk or snapshot change cancels pending schedules for the affected keys. Editors continue to require the existing MFA-backed server authorization; viewers can inspect the studio without changing settings.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:e437179a22f7476e0dc3d5d65b1b028fd7c81bc8a3c252f5d68d806191e8199e -->

Change history shows on/off and audience transitions recorded after this migration, with time, actor and source.

<!-- /coderabbit-ai-generated:v1 --> The existing administrative audit log continues to record single, bulk, scheduled, snapshot and audience actions. The details button describes each feature and notes relevant scheduled-job dependencies.

Audience visibility supports all users or users whose account was created within the last 30 days. It is available only for the listed interface features. The `user_feature_settings()` result applies the visibility rule for clients that read it; it is a presentation setting and does not restrict direct calls to existing server APIs. Users with older cached settings or open screens may continue to see a previous state until those settings are refreshed.

## Scheduling

Enable `pg_cron` and run `supabase/setup_user_feature_schedules.sql` as the database owner after applying the migration. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:b74b439a2976ad2da8626104f72e79a702d07e939f0f2132ee30d6d5e6a0f469 -->

The job runs every minute. On project `stpxbshwdiupigymakfy`, one active job was configured and its first run succeeded at 06:19 UTC on 2026-12-04, with no feature changes pending. An actual scheduled feature change has not yet been verified on that project. Scheduling is refused until the named job is active.

<!-- /coderabbit-ai-generated:v1 --> The editor picks a local date and time; the server stores UTC. Only one pending schedule per feature is kept; replacing it cancels the previous one. Manual changes cancel the affected pending schedule. A scheduled change is cancelled if its creator is no longer an editor when it is due. Check the job and its run history after deployment.

## Usage

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:26a3086d383a89e71b37aadf6e85997e4b45e0e2de72376a0f6136dabc684bb1 -->

The report counts distinct signed-in users with recorded accesses or actions in the last 30 UTC days. Instrumented events cover summary, campaign and spending insight access; report access; opening help articles; successful daily, badge, challenge and coupon claims; goal, draft, support reference, wallet export, notification, quiet-hours, session, instruction, note, preferred-task and reminder actions; first-task guide dismissal; and saving extra alert preferences. Other features are marked “Not tracked”. Counts are approximate and can miss offline or older clients. Activity is recorded independently after the action so analytics failure never blocks the action. Activity older than 30 days is pruned during later recordings and user deletion removes that user's activity.

<!-- /coderabbit-ai-generated:v1 -->

Verify the Windows and Android flows and scheduled execution on the target deployment before distribution.
