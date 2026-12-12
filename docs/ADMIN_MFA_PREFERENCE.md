<!-- coderabbit-ai-generated:v1 -->

# Administrator MFA preference

Administrator access previously required a verified factor and an AAL2 session for every business API. This change allows each administrator to turn that requirement off for their own account; the default remains on. With it off, a password-only session can access the administrator APIs permitted by that account's role, including wallet and release operations. Other administrators' settings are independent.

In Admin operations → Security, use **Require MFA for my admin access**. Changing either direction requires an authenticator code; factors are retained when the requirement is off. Changes are recorded in the administrator activity log. If the setting cannot be loaded, the app keeps the existing MFA challenge and the switch cannot be changed.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:169ed69c2a48788b2b90798f82e13f46b1680d2f53faec6b4d39f36a8e8340c5 -->

Apply `supabase/migrations/20261212000000_admin_mfa_preference.sql` after earlier migrations, then distribute the updated Windows admin app. Older admin apps will continue to ask for MFA. Test turning the setting off and on with a disposable administrator account and real Supabase Auth in a staging project, including enrollment and recovery, before rollout. An existing password-only session loses business API access when MFA is turned back on until it verifies a factor.

Supabase project `stpxbshwdiupigymakfy` records this migration as `20261212111016`. Check the hosted migration history before applying it again; the local filename uses a different version.

<!-- /coderabbit-ai-generated:v1 -->
