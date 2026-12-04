<!-- coderabbit-ai-generated:v1 -->

# Home slideshow

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:acf6f1bf99302fa9d6776254991d85ca7f10bddc01c956cbf1f390ce6c27d5cc -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:ac062e9e7e9676ff86e0765b0a9ffed66be7491bc7a4187d88b70570e806dd4b -->

The Home screen includes referral and campaign earnings slides. Tapping them opens referrals and tasks. A verified administrator editor can add up to eight PNG or JPEG slides (512 KiB each), change visibility and order, and remove any slide, including the built-in ones. After the advanced slideshow migration, deletion moves slides to the recycle bin; editors can restore them as drafts or permanently delete them. Administrators can download each slide as an image, including the two built-in slides. Admin changes require MFA; viewers can inspect and download slides. User Home refreshes slides approximately every 60 seconds and on app resume. While the service is unavailable, the last loaded slides remain visible; on the first failed load, bundled defaults appear.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:91a5641e8ad724e14f1bd4297bd9941b655a8d30fbda483e2bd171a940e267d0 -->

Apply `supabase/migrations/20261120121454_home_slideshow.sql` to the intended Supabase project after earlier migrations, then distribute updated user and Windows admin builds. The migration creates two enabled defaults and does not modify campaigns or referral balances. Applied to project `stpxbshwdiupigymakfy` on 2026-11-20; the local filename matches hosted migration history. Existing updated clients can use it after refreshing the page. Images are stored in a private table; authenticated active users read enabled slides through an RPC, and administrator operations enforce MFA and editor role on the server. Check migration history before applying.

<!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:0759e76a506397fdfa1d20a96fa336e9e5e6570491c3bd41f75b554dd2cd6edd -->

Apply `supabase/migrations/20261120135541_delete_any_home_slide.sql` after earlier migrations, then distribute the updated Windows admin app to delete built-in slides. This migration was applied to project `stpxbshwdiupigymakfy` on 2026-11-20. Existing admin apps can continue deleting uploaded slides.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:62fc16913d62af00006b85d7523a1d9f7dc5ea493d5ca64a6ab2cbaada1bba02 -->

## Slideshow studio

Apply `supabase/migrations/20261204030000_home_slideshow_studio.sql` after all earlier migrations and distribute the updated Windows administrator and Android user apps. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:839a4f4615a7b672675a3d5b6e298a4260de3aaf7204ea1edf7347c795f198f9 -->

On 2026-12-04, this migration was applied to project `stpxbshwdiupigymakfy` and recorded as version `20261204031428`. Check migration history before applying it in another project; the hosted version differs from the local filename.

<!-- /coderabbit-ai-generated:v1 --> The existing `home_slides()` response shape is preserved. Once a schedule is configured, the server filters slides for older clients too; updated clients refresh roughly every 60 seconds or when resumed, and previously loaded slides may remain while offline. Older user apps do not support custom slide actions or analytics.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:7f76eddc3f9eb735068762f375ff64e489d73eb5ce8145f3a46ef625af0c24cd -->

Editors can save an image as a draft, then edit its title, image, destination, schedule and publishing status. Start and end are entered in the administrator device's local time and stored in UTC; start is inclusive and end is exclusive. Hidden and draft slides do not appear on Home. Existing built-in slides retain their referral and task actions and their localized artwork text; editing their title changes the administrator label. Uploaded slides can open Tasks, Wallet, Referrals or Campaigns. The phone preview is an approximation; verify the final result on a device. Drag handles reorder the full unfiltered list; up/down controls remain available. The eight-image and 512 KiB stored-image limits remain in force.

<!-- /coderabbit-ai-generated:v1 -->

Select a PNG or JPEG up to 5 MiB and 4096 pixels per side, then use Crop & compress to create a 2.25:1 PNG under the stored-image limit. The slider adjusts the crop position; use the preview to confirm it before saving. Compression can reduce image resolution. Editing and publishing still require an MFA-verified editor; viewers can inspect, preview and download.

The library shows distinct signed-in users who viewed or clicked each slide in the last 30 UTC calendar days. Counts are approximate client-reported interactions, include only updated clients, and are not a billing or audit record. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:fe7188600974799ae5727d548b670482285afa88291fe55baf4c59bc0db40327 -->

Per-user daily activity is kept in a private table; after the advanced migration, deleting a slide preserves its activity in the recycle bin until permanent deletion. Activity is removed when its user is deleted, and older live records are pruned when further slide activity is recorded.

<!-- /coderabbit-ai-generated:v1 --> A click also counts as a view. An offline or unavailable service can miss events.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:ac92f094a7c5ae3d72244b64e3cdd9a4d9a00be5690b5fc5adeb51dcde34df4e -->

Use a wide image around a 2.25:1 aspect ratio for best results.

## Advanced slideshow

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:2513f9b6b3db2a63739a73eb5b8534629d68cdae937a8fd8428f363bdc6a7556 -->

Apply `supabase/migrations/20261204040000_home_slideshow_advanced.sql` after earlier migrations, then distribute updated Windows admin and Android user builds. The migration was applied to project `stpxbshwdiupigymakfy` on 2026-12-04 and recorded as version `20261204052441`; the hosted version differs from the local filename. Check migration history before applying it in another project. Older admin clients calling Delete also move slides to the recycle bin, even though their confirmation says permanent. Older user apps show the default image and open the generic Tasks screen for a targeted campaign.

<!-- /coderabbit-ai-generated:v1 -->

The slideshow preview shows currently visible slides in order with English or Malayalam artwork. For uploaded images, add a Malayalam image in Edit; other languages and missing translations use the default image. Both images have the same 512 KiB limit. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:80b2ac56f4b69d335ba56b8bd589a7d8cab9c58adee349c61d20d7e40a540421 -->

Select an active campaign under the Tasks destination to focus it in the user app. During the campaign publication delay, users who cannot yet see the campaign open the generic Tasks screen; if a previously supplied target cannot be loaded, the app shows an unavailable message.

<!-- /coderabbit-ai-generated:v1 --> The campaign picker displays active campaigns in pages of 30.

Duplicate creates a draft without a schedule. The calendar lists starts and ends in the administrator device's local time and identifies published slides ending within seven days while the calendar is open; it does not send background notifications. Performance reports use unique signed-in viewers and clickers over 7, 14 or 30 UTC calendar days. CTR is clickers divided by viewers, and the existing client-reported counts are approximate.

Delete moves a slide and its retained activity into the recycle bin. Restore creates a draft at the end of the list, retaining recent activity and schedule; restore of an image requires a free slot among the eight live image slides. Permanent deletion from the bin removes the slide and its retained activity. Recycled slides have no automatic expiry. Editors still need MFA for every change. Preview is approximate; test the Windows build and Android app on devices after deployment.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 --> Uploaded images are validated on the client before display; the database checks file signature and size. The backend does not prove that uploaded content is suitable or accurate. Test actual sign-in, admin MFA, upload, download and Home refresh on Windows and Android after deployment.
