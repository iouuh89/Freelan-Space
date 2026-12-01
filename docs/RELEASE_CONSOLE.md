<!-- coderabbit-ai-generated:v1 -->

# Release console deployment and operation

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:d8e859664c5a0faa23482e0e678cfd014b6bde016524154aaca30b1eae0061b5 -->

Apply `20261201082102_release_console.sql` after the earlier migrations, deploy the updated `app-release-upload` Edge Function, and deploy the updated APK validator service before distributing the new Windows admin build. The new verification action requires both server components; older admin builds can continue using the existing publish action. Deployments and database changes are separate from committing this code.

<!-- /coderabbit-ai-generated:v1 -->

Upload and verify a signed APK before publishing it. The validator checks size and SHA-256, signing certificate, package ID and version against the submitted details. Publication repeats verification against the staged object. A failed or interrupted publication can have committed: refresh history before retrying. Upload percentages indicate bytes sent, followed by server verification and publication.

A targeted release initially reaches one selected active member. Add further members from its history entry, or promote it to all active users. A newer global release prevents expansion of an older targeted release. Added recipients can receive the release on the user app's next refresh; promotion updates the referral link. Notification retries are idempotent.

The dashboard reports the latest published release and counts only active audience members who reported that build or newer after opening the app online. Missing reports are not evidence that installation failed. History uses server-side filters and paging. The release audit includes existing release records and recorded link and rollout events; timestamps or actors that were not historically recorded cannot be recovered.

Configure an R2 lifecycle policy to remove abandoned staging uploads, including uploads that were verified but never published. Existing upload and validator secrets remain server-side. Confirm the Windows build and the actual Supabase, validator and R2 configuration separately before production use.
