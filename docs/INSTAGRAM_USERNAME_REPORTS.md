<!-- coderabbit-ai-generated:v1 -->

# Instagram username ownership reports

In Profile → Instagram accounts, choose **Report a linked username** or **Report username** after a duplicate error. Enter the username and attach a PNG/JPEG screenshot (up to 5 MB) and an MP4 screen recording (up to 20 MB). Show that you control the Instagram account and keep passwords, recovery codes, and unrelated personal information out of both files. Check **My reports** for the review status.

In the Windows administrator console, open **Members & support → Instagram username reports**. MFA verified admins can inspect pending proof. Editors can reject a report, or open the recording, confirm ownership, and approve. Approval reserves the reported username for the reporter. When that user adds the username again and confirms it through the existing PIN flow, the server transfers the matching link to them. Campaign records are unchanged. Direct editing or removal remains disabled. The server checks that the ownership snapshot still matches before transferring a linked username.

The proof bucket is private. The review screen uses a short lived URL for the MP4; pending evidence is available only to authorized reviewers. The migration does not schedule physical file cleanup. Decide the project's retention window and remove expired or orphaned proof through the Storage API as part of operations.

Home now shows only published uploaded images. A cold start without a network connection has no slideshow until a successful fetch. A temporary refresh failure keeps the last images loaded in that Home session. The bundled artwork remains available in the legacy admin studio and does not appear in the user carousel.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:c2493f38fea3775b8b7675a53aa457d226ea8e8b4e6c36b6f41169137d03b526 -->

The migration `supabase/migrations/20261204110000_instagram_username_reports.sql` was applied to Supabase project `stpxbshwdiupigymakfy` on 2026-12-04 and registered as hosted version `20261204105829`. In another project, check migration history before applying it. Verify Storage upload, screenshot download, recording playback, and a complete review and claim with disposable accounts before distributing the updated user and Windows administrator apps.

<!-- /coderabbit-ai-generated:v1 -->
