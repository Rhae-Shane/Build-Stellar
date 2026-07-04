"use server";

import { encryptPat } from "@/lib/pat-crypto";
import { createLogger } from "@/lib/logger";
import { getSupabaseAdminClient } from "@/lib/supabase/admin-client";
import { createSupabaseServerClient } from "@/lib/supabase/server-client";

const log = createLogger("verify-pat");

type VerifyPatResult =
    | { success: true; }
    | { success: false; error: string; };

export async function verifyAndSavePat(token: string): Promise<VerifyPatResult> {
    if (!token || !token.trim()) {
        return { success: false, error: "Token is required" };
    }

    try {
        const response = await fetch("https://api.github.com/user", {
            headers: {
                Authorization: `Bearer ${token}`,
                Accept: "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
            },
        });

        if (!response.ok) {
            log.warn("Invalid PAT provided", { status: response.status });
            return { success: false, error: "Invalid Personal Access Token" };
        }

        const githubUser = await response.json();

        const supabase = await createSupabaseServerClient();
        const {
            data: { user },
        } = await supabase.auth.getUser();

        if (!user) {
            log.error("User not authenticated during PAT verification");
            return { success: false, error: "You must be signed in" };
        }

        const userGithubId = user.user_metadata?.provider_id ?? user.user_metadata?.sub;
        if (String(githubUser.id) !== String(userGithubId)) {
            log.warn("PAT belongs to different GitHub account", { userId: user.id, patGithubId: githubUser.id });
            return {
                success: false,
                error: "This token does not belong to your GitHub account",
            };
        }

        const encryptedPat = encryptPat(token);
        const adminClient = getSupabaseAdminClient();

        const { error: tokenError } = await adminClient
            .from("user_tokens")
            .upsert({
                user_id: user.id,
                encrypted_pat: encryptedPat,
                created_at: new Date().toISOString(),
            }, { onConflict: "user_id" });

        if (tokenError) {
            log.error("Failed to store encrypted PAT", { userId: user.id, error: tokenError.message });
            return { success: false, error: "Failed to save token. Please try again." };
        }

        const { error: userError } = await adminClient
            .from("users")
            .update({ pat_verified: true, updated_at: new Date().toISOString() })
            .eq("id", user.id);

        if (userError) {
            log.error("Failed to update pat_verified flag", { userId: user.id, error: userError.message });
        }

        await supabase.auth.updateUser({
            data: {
                github_pat_verified: true,
            },
        });

        log.info("PAT verified and stored", { userId: user.id });
        return { success: true };
    } catch (e) {
        log.error("Unexpected error during PAT verification", { error: e instanceof Error ? e.message : String(e) });
        return { success: false, error: "Failed to verify token. Please try again." };
    }
}
