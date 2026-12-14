import Foundation

/// Relógio monotônico em nanossegundos, base de todos os carimbos `t_*` do log (D-18).
public enum MonotonicClock {
    public static func nowNs() -> UInt64 {
        #if canImport(Darwin)
        return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        #else
        // No Linux, `CLOCK_MONOTONIC` também não conta o tempo suspenso, como o `CLOCK_UPTIME_RAW`.
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return UInt64(time.tv_sec) * 1_000_000_000 + UInt64(time.tv_nsec)
        #endif
    }
}
