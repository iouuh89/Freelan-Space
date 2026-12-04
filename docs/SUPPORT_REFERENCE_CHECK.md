<!-- coderabbit-ai-generated:v1 -->

# Support reference lookup

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:b1b6b388c3ce8d35b97294f4a31aeb36ad797d2109c5263ea0576ab651d4d3db -->

Apply `supabase/migrations/20261204070000_support_reference_details.sql` after earlier migrations. On 2026-12-04, this migration was applied to project `stpxbshwdiupigymakfy` and recorded as version `20261204102854`; the hosted version differs from the local filename. Check migration history before applying to another project, and distribute the updated Windows administrator app.

<!-- /coderabbit-ai-generated:v1 -->

In Users Supports, a user message containing a complete `Reference:` line shows a Check button next to the reference for administrators, including read-only viewers. Existing messages are supported. <!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:716805b615feb6cc2752b2a7133a68559c09086a895dc35e4c9a7d6ab29434d0 -->

The dialog shows matching campaign details, the ticket owner's wallet transaction with related transfer or purchase fields when available, or the ticket owner's failed wallet payment receipt.

<!-- /coderabbit-ai-generated:v1 --> Missing or deleted records display a not-found message; failed requests can be retried.

The server requires administrator access with the existing MFA rules. It only looks up valid references that appear on a complete line in a message authored by the ticket owner, and it only returns that owner's campaign or ledger entries. Guest chats have no owner-bound lookup. References that do not match this format do not show the button. No support message or existing user-facing RPC response is modified.

Verify the deployed migration, administrator login, existing and new chats, campaign and transaction references, and the Windows app on a target device before distribution.
