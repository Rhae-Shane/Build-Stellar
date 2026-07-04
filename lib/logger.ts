type LogLevel = "debug" | "info" | "warn" | "error";

const LOG_LEVELS: Record<LogLevel, number> = {
    debug: 0,
    info: 1,
    warn: 2,
    error: 3,
};

const CURRENT_LEVEL: LogLevel =
    process.env.NODE_ENV === "production" ? "info" : "debug";

function timestamp(): string {
    return new Date().toISOString();
}

function shouldLog(level: LogLevel): boolean {
    return LOG_LEVELS[level] >= LOG_LEVELS[CURRENT_LEVEL];
}

function formatMessage(level: LogLevel, context: string, message: string, meta?: Record<string, unknown>): string {
    const metaStr = meta ? ` ${JSON.stringify(meta)}` : "";
    return `${timestamp()} [${level.toUpperCase()}] [${context}] ${message}${metaStr}`;
}

function createLogger(context: string) {
    return {
        debug(message: string, meta?: Record<string, unknown>) {
            if (shouldLog("debug")) {
                console.debug(formatMessage("debug", context, message, meta));
            }
        },

        info(message: string, meta?: Record<string, unknown>) {
            if (shouldLog("info")) {
                console.log(formatMessage("info", context, message, meta));
            }
        },

        warn(message: string, meta?: Record<string, unknown>) {
            if (shouldLog("warn")) {
                console.warn(formatMessage("warn", context, message, meta));
            }
        },

        error(message: string, meta?: Record<string, unknown>) {
            if (shouldLog("error")) {
                console.error(formatMessage("error", context, message, meta));
            }
        },
    };
}

export { createLogger };
export type { LogLevel };
