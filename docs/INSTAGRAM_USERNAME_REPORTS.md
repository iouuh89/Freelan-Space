<!-- coderabbit-ai-generated:v1 -->

# Instagram username ownership reports

In Profile → Instagram accounts, choose **Report a linked username** or **Report username** after a duplicate error. Enter the username and attach a PNG/JPEG screenshot (up to 5 MB) and an MP4 screen recording (up to 20 MB). Show that you control the Instagram account and keep passwords, recovery codes, and unrelated personal information out of both files. Check **My reports** for the review status.

In the Windows administrator console, open **Members & support → Instagram username reports**. MFA verified admins can inspect pending proof. Editors can reject a report, or open the recording, confirm ownership, and approve. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:4213af916fe9bd0f7199954e3b95cb6c3950fca92c8e49b9e0e7afb5b1153150 -->

With `20261206054600_instagram_release_on_approval.sql`, approval checks the previously reviewed ownership, removes the old Instagram link in the same transaction, and reserves the username exclusively for the reporter. The reporter can then add it through the existing confirmation and PIN flow. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:9ebf4f3ceebd6eef91dd398d1fc2b5c99c8b650a8b4cddddbb3417f1e6544b9a -->

The database prevents duplicate usernames regardless of case. The approval handoff migration was applied to project `stpxbshwdiupigymakfy` on 2026-12-06 as hosted version `20261206055520`, reusing the existing matching unique index.

<!-- /coderabbit-ai-generated:v1 --> Campaign records are unchanged and users still cannot directly edit or remove links. Existing approvals are reconciled against their reviewed ownership; the migration stops if any unresolved historical duplicate would otherwise require choosing an owner.

<!-- /coderabbit-ai-generated:v1 -->

The proof bucket is private. The review screen uses a short lived URL for the MP4; pending evidence is available only to authorized reviewers. The migration does not schedule physical file cleanup. Decide the project's retention window and remove expired or orphaned proof through the Storage API as part of operations.

Home now shows only published uploaded images. A cold start without a network connection has no slideshow until a successful fetch. A temporary refresh failure keeps the last images loaded in that Home session. The bundled artwork remains available in the legacy admin studio and does not appear in the user carousel.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:c2493f38fea3775b8b7675a53aa457d226ea8e8b4e6c36b6f41169137d03b526 -->

The migration `supabase/migrations/20261204110000_instagram_username_reports.sql` was applied to Supabase project `stpxbshwdiupigymakfy` on 2026-12-04 and registered as hosted version `20261204105829`. In another project, check migration history before applying it. Verify Storage upload, screenshot download, recording playback, and a complete review and claim with disposable accounts before distributing the updated user and Windows administrator apps.

<!-- /coderabbit-ai-generated:v1 -->
