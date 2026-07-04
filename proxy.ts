import { NextRequest, NextResponse } from "next/server"
import { createServerClient } from "@supabase/ssr"
import { createLogger } from "@/lib/logger"

const log = createLogger("proxy")
const publicRoutes = ["/", "/login"]

export async function proxy(request: NextRequest) {
    const { pathname } = request.nextUrl

    const isPublicRoute = publicRoutes.includes(pathname)
    const isAuthCallback = pathname.startsWith("/auth/callback")
    const isApiRoute = pathname.startsWith("/api/")

    if (isPublicRoute || isAuthCallback || isApiRoute) {
        return NextResponse.next()
    }

    const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL
    const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY

    if (!supabaseUrl || !supabaseAnonKey) {
        log.error("Missing Supabase env vars")
        return NextResponse.redirect(new URL("/login", request.url))
    }

    let response = NextResponse.next({
        request: { headers: request.headers },
    })

    const supabase = createServerClient(supabaseUrl, supabaseAnonKey, {
        cookies: {
            getAll() {
                return request.cookies.getAll()
            },
            setAll(cookiesToSet) {
                cookiesToSet.forEach(({ name, value, options }) => {
                    request.cookies.set(name, value)
                    response.cookies.set(name, value, options)
                })
            },
        },
    })

    const {
        data: { user },
    } = await supabase.auth.getUser()

    if (!user) {
        log.warn("Unauthenticated access, redirecting to /login", { pathname })
        return NextResponse.redirect(new URL("/login", request.url))
    }

    log.debug("Authenticated request", { userId: user.id, pathname })
    return response
}

export const config = {
    matcher: ["/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)"],
}