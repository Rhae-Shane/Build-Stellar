import { createSupabaseServerClient } from "@/lib/supabase/server-client";
import { getSupabaseAdminClient } from "@/lib/supabase/admin-client";
import { createLogger } from "@/lib/logger";
import { NextResponse } from "next/server";

const log = createLogger("auth/callback");

export async function GET(request: Request) {
    const { searchParams, origin } = new URL(request.url);
    const code = searchParams.get("code");
    const next = searchParams.get("next") ?? "/pat-verification";

    const authError = searchParams.get("error");
    if (authError) {
        const description = searchParams.get("error_description") ?? "Unknown error";
        log.error("Supabase auth error", { error: authError, description });
        return NextResponse.redirect(new URL(`/login?error=${authError}`, origin));
    }

    if (!code) {
        log.error("No code parameter received");
        return NextResponse.redirect(new URL("/login?error=auth_failed", origin));
    }

    const supabase = await createSupabaseServerClient();
    const { data, error } = await supabase.auth.exchangeCodeForSession(code);

    if (error) {
        log.error("Session exchange failed", { error: error.message });
        return NextResponse.redirect(new URL("/login?error=auth_failed", origin));
    }

    const user = data.session?.user;
    if (user) {
        log.info("User authenticated", { userId: user.id, username: user.user_metadata?.user_name });

        try {
            const adminClient = getSupabaseAdminClient();
            const { error: profileError } = await adminClient
                .from("users")
                .update({
                    username: user.user_metadata?.user_name ?? user.user_metadata?.preferred_username ?? "user",
                    avatar_url: user.user_metadata?.avatar_url ?? null,
                    updated_at: new Date().toISOString(),
                })
                .eq("id", user.id);

            if (profileError) {
                log.error("Failed to sync user profile", { userId: user.id, error: profileError.message });
            } else {
                log.info("User profile synced", { userId: user.id });
            }
        } catch (e) {
            log.warn("Profile sync skipped", { error: e instanceof Error ? e.message : String(e) });
        }
    }

    return NextResponse.redirect(new URL(next, origin));
}
